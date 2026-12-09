package io.github.trvnce.cartelera

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /** Canal de los avisos de entradas (ver TicketReminder.kt). */
    private var tickets: MethodChannel? = null

    /** Entrada cuyo aviso abrió la app, hasta que Dart la pida. */
    private var pendingTicket: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Solo al abrir de verdad: al recrear la actividad no se vuelve a abrir la entrada.
        if (savedInstanceState == null) pendingTicket = ticketOf(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val id = ticketOf(intent) ?: return
        val channel = tickets
        if (channel == null) pendingTicket = id else channel.invokeMethod("open", id)
    }

    private fun ticketOf(intent: Intent?): String? =
        if (intent?.action == TicketReminder.ACTION_OPEN) intent.getStringExtra(TicketReminder.EXTRA_TICKET) else null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        tickets = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cartelera/tickets").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "sync" -> {
                        TicketReminder.sync(applicationContext, call.argument<String>("tickets") ?: "[]")
                        result.success(null)
                    }
                    "initial" -> {
                        result.success(pendingTicket)
                        pendingTicket = null
                    }
                    else -> result.notImplemented()
                }
            }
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

        // Texto de una entrada en imagen (ver TicketOcr.kt y lib/data/ticket_ocr.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cartelera/ticket_ocr").setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            if (call.method != "text" || path == null) {
                result.notImplemented()
            } else {
                TicketOcr.text(applicationContext, path) { text -> runOnUiThread { result.success(text) } }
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
