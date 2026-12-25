package io.github.trvnce.cartelera

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.CalendarContract
import android.provider.OpenableColumns
import android.provider.Settings
import java.io.File
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import android.graphics.Color
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity (y no FlutterActivity) para poder llamar a enableEdgeToEdge(), que
// es lo que pide Play para Android 15 (SDK 35): la app se dibuja de borde a borde también en
// versiones anteriores, igual en todas. Barras transparentes: la app ya deja sitio a la barra de
// estado y a la de navegación y elige el color de sus iconos (lib/ui/theme.dart).
class MainActivity : FlutterFragmentActivity() {
    /** Canal de los avisos de entradas (ver TicketReminder.kt). */
    private var tickets: MethodChannel? = null

    /** Entrada cuyo aviso abrió la app, hasta que Dart la pida. */
    private var pendingTicket: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)
        // Solo al abrir de verdad: al recrear la actividad no se vuelve a abrir la entrada.
        if (savedInstanceState == null) {
            pendingTicket = ticketOf(intent)
            incoming(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        incoming(intent)
        val id = ticketOf(intent) ?: return
        val channel = tickets
        if (channel == null) pendingTicket = id else channel.invokeMethod("open", id)
    }

    /** Archivo que llegó con «Compartir» o «Abrir con», hasta que Dart lo pida. */
    private var pendingFile: Map<String, String>? = null

    /**
     * Una entrada compartida desde otra app (PDF o imagen) o un pase de Wallet abierto con
     * Cartelera: se copia a la caché y se le pasa a Dart, que sigue como si se hubiera
     * elegido el archivo (lib/ui/tickets/ticket_add.dart).
     */
    private fun incoming(intent: Intent?) {
        if (intent == null) return
        val uri: Uri = when (intent.action) {
            Intent.ACTION_SEND -> sharedStream(intent)
            Intent.ACTION_VIEW -> intent.data
            else -> null
        } ?: return
        val type = intent.type ?: contentResolver.getType(uri)
        Thread {
            val file = try {
                var name: String? = null
                if (uri.scheme == "content") {
                    contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                        if (c.moveToFirst() && !c.isNull(0)) name = c.getString(0)
                    }
                }
                var safe = (name ?: uri.lastPathSegment ?: "entrada").substringAfterLast('/').ifEmpty { "entrada" }
                // Sin extensión en el nombre: la que diga el tipo del archivo.
                if (!safe.contains('.')) {
                    safe += when {
                        type == "application/pdf" -> ".pdf"
                        type == "application/vnd.apple.pkpass" -> ".pkpass"
                        type == "image/png" -> ".png"
                        type == "image/webp" -> ".webp"
                        type?.startsWith("image/") == true -> ".jpg"
                        else -> ""
                    }
                }
                val dir = File(cacheDir, "incoming").apply { mkdirs() }
                val out = File(dir, "entrada-" + System.currentTimeMillis())
                contentResolver.openInputStream(uri)?.use { input -> out.outputStream().use { input.copyTo(it) } }
                if (out.length() > 0) mapOf("path" to out.absolutePath, "name" to safe) else null
            } catch (e: Exception) {
                null
            }
            runOnUiThread {
                val channel = tickets
                if (file == null) return@runOnUiThread
                if (channel == null || !dartReady) pendingFile = file else channel.invokeMethod("incoming", file)
            }
        }.start()
    }

    @Suppress("DEPRECATION")
    private fun sharedStream(intent: Intent): Uri? = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)

    /** Dart ya ha pedido lo pendiente: desde entonces se le avisa directamente. */
    private var dartReady = false

    private fun ticketOf(intent: Intent?): String? =
        if (intent?.action == TicketReminder.ACTION_OPEN) intent?.getStringExtra(TicketReminder.EXTRA_TICKET) else null

    /** Los ajustes de notificaciones de la app en Android (para volver a permitirlas). */
    private fun openNotificationSettings() {
        val i = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        }
        try {
            startActivity(i)
        } catch (_: ActivityNotFoundException) {
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        tickets = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cartelera/tickets").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "sync" -> {
                        TicketReminder.sync(applicationContext, call.argument<String>("tickets") ?: "[]")
                        result.success(null)
                    }
                    "notificationSettings" -> {
                        openNotificationSettings()
                        result.success(null)
                    }
                    "initial" -> {
                        result.success(pendingTicket)
                        pendingTicket = null
                    }
                    "initialFile" -> {
                        dartReady = true
                        result.success(pendingFile)
                        pendingFile = null
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // Añadir el pase de una entrada al calendario (lib/data/ticket_calendar.dart): se abre
        // «nuevo evento» del calendario ya relleno y la persona lo guarda. Sin permisos.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cartelera/calendar").setMethodCallHandler { call, result ->
            if (call.method != "add") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val insert = Intent(Intent.ACTION_INSERT).apply {
                data = CalendarContract.Events.CONTENT_URI
                putExtra(CalendarContract.Events.TITLE, call.argument<String>("title") ?: "")
                putExtra(CalendarContract.Events.EVENT_LOCATION, call.argument<String>("location") ?: "")
                putExtra(CalendarContract.Events.DESCRIPTION, call.argument<String>("notes") ?: "")
                call.argument<Number>("start")?.let { putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, it.toLong()) }
                call.argument<Number>("end")?.let { putExtra(CalendarContract.EXTRA_EVENT_END_TIME, it.toLong()) }
                putExtra(CalendarContract.Events.AVAILABILITY, CalendarContract.Events.AVAILABILITY_BUSY)
            }
            result.success(
                try {
                    startActivity(insert)
                    true
                } catch (_: ActivityNotFoundException) {
                    false
                }
            )
        }

        // Servicio en primer plano durante la actualización (ver RefreshService).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cartelera/refresh_service").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> result.success(RefreshService.start(applicationContext))
                "progress" -> {
                    RefreshService.progress(applicationContext, call.argument<Int>("done") ?: 0, call.argument<Int>("total") ?: 0)
                    result.success(null)
                }
                "stop" -> {
                    RefreshService.stop(applicationContext)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Letterboxd parcheada (puente de Bardo): ContentProvider.call en otro hilo, porque el
        // puente espera a la API de Letterboxd. Sin la app, «ok» = false y se sigue por la web.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cartelera/letterboxd").setMethodCallHandler { call, result ->
            if (call.method != "call") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val method = call.argument<String>("method") ?: ""
            val arg = call.argument<String>("arg")
            val extras = call.argument<Map<String, String>>("extras")
            Thread {
                val out = try {
                    val bundle = extras?.let { m -> Bundle().apply { m.forEach { (k, v) -> putString(k, v) } } }
                    val r = contentResolver.call(Uri.parse("content://app.bardo.letterboxd.bridge"), method, arg, bundle)
                    if (r == null) mapOf("ok" to false, "error" to "sin respuesta")
                    else mapOf("ok" to r.getBoolean("ok"), "json" to r.getString("json"), "error" to r.getString("error"))
                } catch (e: Exception) {
                    mapOf("ok" to false, "error" to (e.message ?: e.javaClass.simpleName))
                }
                runOnUiThread { result.success(out) }
            }.start()
        }

        // Texto y códigos de una entrada en imagen (ver TicketOcr.kt y lib/data/ticket_ocr.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cartelera/ticket_ocr").setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            if (call.method != "scan" || path == null) {
                result.notImplemented()
            } else {
                TicketOcr.scan(applicationContext, path) { read, problem ->
                    runOnUiThread { if (read != null) result.success(read) else result.error("scan", problem, null) }
                }
            }
        }

        // Actualizaciones desde GitHub Releases (ver Updater.kt y lib/data/updater.dart).
        val updater = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cartelera/updater")
        Updater.onStatus = { ok, message ->
            runOnUiThread { updater.invokeMethod("installStatus", mapOf("ok" to ok, "message" to message)) }
        }
        updater.setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> result.success(Updater.info(applicationContext))
                "canInstall" -> result.success(Updater.canInstall(applicationContext))
                "openInstallSettings" -> {
                    Updater.openInstallSettings(this)
                    result.success(null)
                }
                "install" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("args", "Falta la ruta del APK", null)
                    } else {
                        // Copiar el APK a la sesión lleva un momento: fuera del hilo principal.
                        Thread {
                            try {
                                Updater.install(applicationContext, path)
                                runOnUiThread { result.success(null) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("install", e.message, null) }
                            }
                        }.start()
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
