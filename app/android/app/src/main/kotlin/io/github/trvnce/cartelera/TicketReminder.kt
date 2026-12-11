package io.github.trvnce.cartelera

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import org.json.JSONArray
import org.json.JSONObject

/**
 * Avisos de las entradas guardadas (lib/data/ticket_reminder.dart).
 *
 * Una hora antes del pase llega un aviso normal; desde media hora antes y hasta que acaba la
 * película, el aviso queda fijo y, en Android 16, se pide como «actualización en vivo» (se ve
 * en la barra de estado y en la pantalla de bloqueo). Al tocarlo se abre la entrada, para
 * enseñarla en la puerta. Las alarmas son inexactas: no hace falta ningún permiso especial y
 * unos minutos de retraso no importan.
 */
object TicketReminder {
    const val EXTRA_TICKET = "cartelera.ticket_id"
    const val ACTION_OPEN = "io.github.trvnce.cartelera.OPEN_TICKET"
    private const val ACTION_ALARM = "io.github.trvnce.cartelera.TICKET_ALARM"
    /** A la hora del pase: el aviso deja la cuenta atrás. */
    private const val ACTION_START = "io.github.trvnce.cartelera.TICKET_START"
    /** Cuando acaba la película: se quita el aviso fijo. */
    const val ACTION_END = "io.github.trvnce.cartelera.TICKET_END"
    private const val PREFS = "ticket_reminders"
    private const val KEY = "tickets"
    private const val CHANNEL_ID = "tickets"
    private const val HOUR = 60 * 60 * 1000L
    private const val HALF = 30 * 60 * 1000L

    private fun stored(ctx: Context): List<JSONObject> = try {
        val a = JSONArray(ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, "[]"))
        List(a.length()) { a.getJSONObject(it) }
    } catch (e: Exception) {
        emptyList()
    }

    /** Un número por entrada, estable, para sus alarmas y su notificación. */
    private fun code(id: String): Int = (id.hashCode() and 0x0fffffff) or 0x10000000

    private fun alarmIntent(ctx: Context, id: String, slot: Int, action: String = ACTION_ALARM): PendingIntent =
        PendingIntent.getBroadcast(
            ctx, code(id) * 2 + slot,
            Intent(ctx, TicketAlarmReceiver::class.java).setAction(action).putExtra(EXTRA_TICKET, id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    /** Las cuatro alarmas de una entrada: una hora antes, media hora antes, la hora del pase y el final. */
    private fun alarms(ctx: Context, id: String): List<PendingIntent> = listOf(
        alarmIntent(ctx, id, 0),
        alarmIntent(ctx, id, 1),
        alarmIntent(ctx, id, 0, ACTION_START),
        alarmIntent(ctx, id, 0, ACTION_END),
    )

    private fun setAlarm(am: AlarmManager, at: Long, pi: PendingIntent) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, at, pi)
            }
        } catch (e: Exception) {
            // Sin alarma no hay aviso; la entrada sigue en la app.
        }
    }

    /** Sustituye las entradas con aviso por las de [json] y reprograma todo. */
    fun sync(ctx: Context, json: String) {
        val am = ctx.getSystemService(AlarmManager::class.java)
        val nm = ctx.getSystemService(NotificationManager::class.java)
        val fresh = try {
            val a = JSONArray(json)
            List(a.length()) { a.getJSONObject(it) }
        } catch (e: Exception) {
            return
        }
        val keep = fresh.map { it.getString("id") }.toSet()
        for (old in stored(ctx)) {
            val id = old.optString("id")
            if (id in keep) continue
            alarms(ctx, id).forEach { am?.cancel(it) }
            nm?.cancel(code(id))
        }
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, JSONArray(fresh).toString()).apply()
        schedule(ctx)
    }

    /** Programa las alarmas pendientes y enseña ya el aviso de los pases que están al caer. */
    fun schedule(ctx: Context) {
        val am = ctx.getSystemService(AlarmManager::class.java) ?: return
        val nm = ctx.getSystemService(NotificationManager::class.java)
        val now = System.currentTimeMillis()
        for (t in stored(ctx)) {
            val id = t.optString("id")
            if (id.isEmpty()) continue
            val start = t.optLong("start")
            val end = t.optLong("end")
            val pis = alarms(ctx, id)
            if (end <= now) {
                // La película ya ha acabado: fuera el aviso (aunque se quedara puesto).
                pis.forEach { am.cancel(it) }
                nm?.cancel(code(id))
                continue
            }
            listOf(start - HOUR, start - HALF, start, end).forEachIndexed { i, at ->
                if (at > now) setAlarm(am, at, pis[i]) else am.cancel(pis[i])
            }
            if (now >= start - HOUR) show(ctx, t, now, alert = false)
        }
    }

    /** Ha acabado la película de la entrada [id]: se quita su aviso. */
    fun onEnd(ctx: Context, id: String) {
        ctx.getSystemService(NotificationManager::class.java)?.cancel(code(id))
    }

    /** Ha saltado una alarma de la entrada [id]. */
    fun onAlarm(ctx: Context, id: String) {
        val t = stored(ctx).firstOrNull { it.optString("id") == id } ?: return
        show(ctx, t, System.currentTimeMillis(), alert = true)
    }

    private fun ensureChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = ctx.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CHANNEL_ID) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Tus entradas", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "Aviso antes de un pase para el que tienes entrada"
                }
            )
        }
    }

    private fun show(ctx: Context, t: JSONObject, now: Long, alert: Boolean) {
        val id = t.optString("id")
        val start = t.optLong("start")
        val end = t.optLong("end")
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
        if (now >= end) {
            nm.cancel(code(id))
            return
        }
        // Desde media hora antes queda fijo; antes es un aviso normal.
        val fixed = now >= start - HALF - 60_000L
        ensureChannel(ctx)
        val open = PendingIntent.getActivity(
            ctx, code(id),
            Intent(ctx, MainActivity::class.java)
                .setAction(ACTION_OPEN)
                .putExtra(EXTRA_TICKET, id)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val details = listOf(t.optString("time"), t.optString("place"), t.optString("seats"))
            .filter { it.isNotEmpty() }
            .joinToString(" · ")
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(ctx, CHANNEL_ID) else Notification.Builder(ctx)
        b.setSmallIcon(R.drawable.ic_stat_cartelera)
            .setContentTitle(t.optString("title"))
            .setContentText(details)
            .setSubText("Toca para enseñar la entrada")
            .setStyle(Notification.BigTextStyle().bigText(details))
            .setContentIntent(open)
            .setCategory(Notification.CATEGORY_EVENT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setAutoCancel(false)
            .setOngoing(fixed)
            // El aviso fijo sustituye al de una hora antes sin volver a sonar.
            .setOnlyAlertOnce(!alert || fixed)
            .setShowWhen(true)
            .setWhen(start)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && now < start) {
            // Cuenta atrás hasta el pase.
            b.setUsesChronometer(true).setChronometerCountDown(true)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) b.setTimeoutAfter(end - now)
        if (fixed) {
            // Android 16: se pide como «actualización en vivo» (permiso POST_PROMOTED_NOTIFICATIONS
            // en el manifiesto). En versiones anteriores el dato se ignora y queda un aviso fijo.
            b.addExtras(Bundle().apply { putBoolean("android.requestPromotedOngoing", true) })
        }
        try {
            nm.notify(code(id), b.build())
        } catch (e: Exception) {
            // Sin permiso de notificaciones no se enseña nada.
        }
    }
}

/** Alarmas de los avisos de entradas y, tras reiniciar el móvil, su reprogramación. */
class TicketAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            TicketReminder.schedule(context)
        } else {
            val id = intent.getStringExtra(TicketReminder.EXTRA_TICKET) ?: return
            if (intent.action == TicketReminder.ACTION_END) {
                TicketReminder.onEnd(context, id)
            } else {
                TicketReminder.onAlarm(context, id)
            }
        }
    }
}
