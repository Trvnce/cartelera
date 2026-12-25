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
 * enseñarla en la puerta.
 *
 * Sin el permiso de alarmas exactas (Android 14 lo niega de entrada), cada aviso se programa
 * dos veces: con `setWindow`, que llega como mucho diez minutos tarde pero no despierta al
 * móvil dormido del todo, y con `setAndAllowWhileIdle`, que sí lo despierta pero desde
 * Android 12 puede retrasarse hasta una hora. Suena la primera que llegue y la otra se ignora.
 */
object TicketReminder {
    const val EXTRA_TICKET = "cartelera.ticket_id"
    const val ACTION_OPEN = "io.github.trvnce.cartelera.OPEN_TICKET"
    private const val ACTION_ALARM = "io.github.trvnce.cartelera.TICKET_ALARM"
    /** A la hora del pase: el aviso deja la cuenta atrás. */
    private const val ACTION_START = "io.github.trvnce.cartelera.TICKET_START"
    /** Cuando acaba la película: se quita el aviso fijo. */
    const val ACTION_END = "io.github.trvnce.cartelera.TICKET_END"
    /** La misma alarma, programada con ventana (ver arriba). */
    private const val ACTION_WINDOW = "io.github.trvnce.cartelera.TICKET_WINDOW"
    /** El aviso se ha descartado deslizándolo. */
    const val ACTION_DISMISS = "io.github.trvnce.cartelera.TICKET_DISMISS"
    private const val PREFS = "ticket_reminders"
    private const val KEY = "tickets"
    private const val CHANNEL_ID = "tickets"
    private const val HOUR = 60 * 60 * 1000L
    private const val HALF = 30 * 60 * 1000L
    private const val WINDOW = 10 * 60 * 1000L

    // Etapas de un aviso, en orden: una hora antes, media hora antes, ya ha empezado.
    private const val STAGE_HOUR = 1
    private const val STAGE_HALF = 2
    private const val STAGE_START = 3

    private fun stageAt(now: Long, start: Long): Int = when {
        now >= start -> STAGE_START
        now >= start - HALF - 60_000L -> STAGE_HALF
        else -> STAGE_HOUR
    }

    /** Hasta qué etapa se ha avisado («shown») o descartado («dismissed») cada entrada. Va con
     *  la hora del pase: si se corrige en la app, la cuenta empieza de nuevo. */
    private fun stage(ctx: Context, what: String, t: JSONObject): Int =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt("$what:${t.optString("id")}@${t.optLong("start")}", 0)

    private fun setStage(ctx: Context, what: String, t: JSONObject, stage: Int) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putInt("$what:${t.optString("id")}@${t.optLong("start")}", stage).apply()
    }

    /** Olvida las etapas de las entradas que ya no llevan aviso. */
    private fun forgetStages(ctx: Context, keep: Collection<JSONObject>) {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val suffixes = keep.map { ":${it.optString("id")}@${it.optLong("start")}" }
        val old = p.all.keys.filter { k -> k != KEY && suffixes.none { k.endsWith(it) } }
        if (old.isEmpty()) return
        p.edit().apply { old.forEach { remove(it) } }.apply()
    }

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

    /** Las de una hora y media hora antes, otra vez, con ventana. */
    private fun windowAlarms(ctx: Context, id: String): List<PendingIntent> = listOf(
        alarmIntent(ctx, id, 0, ACTION_WINDOW),
        alarmIntent(ctx, id, 1, ACTION_WINDOW),
    )

    private fun setWindowAlarm(am: AlarmManager, at: Long, pi: PendingIntent) {
        try {
            am.setWindow(AlarmManager.RTC_WAKEUP, at, WINDOW, pi)
        } catch (e: Exception) {
            // Queda la otra alarma.
        }
    }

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
            (alarms(ctx, id) + windowAlarms(ctx, id)).forEach { am?.cancel(it) }
            nm?.cancel(code(id))
        }
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, JSONArray(fresh).toString()).apply()
        forgetStages(ctx, fresh)
        schedule(ctx, alert = false)
    }

    /**
     * Programa las alarmas pendientes y enseña ya el aviso de los pases que están al caer. Con
     * la app abierta va callado ([alert] = false); al encender el móvil suena si aún no lo hizo.
     */
    fun schedule(ctx: Context, alert: Boolean) {
        val am = ctx.getSystemService(AlarmManager::class.java) ?: return
        val nm = ctx.getSystemService(NotificationManager::class.java)
        val now = System.currentTimeMillis()
        for (t in stored(ctx)) {
            val id = t.optString("id")
            if (id.isEmpty()) continue
            val start = t.optLong("start")
            val end = t.optLong("end")
            val pis = alarms(ctx, id)
            val windows = windowAlarms(ctx, id)
            if (end <= now) {
                // La película ya ha acabado: fuera el aviso (aunque se quedara puesto).
                (pis + windows).forEach { am.cancel(it) }
                nm?.cancel(code(id))
                continue
            }
            listOf(start - HOUR, start - HALF, start, end).forEachIndexed { i, at ->
                if (at > now) setAlarm(am, at, pis[i]) else am.cancel(pis[i])
            }
            listOf(start - HOUR, start - HALF).forEachIndexed { i, at ->
                if (at > now) setWindowAlarm(am, at, windows[i]) else am.cancel(windows[i])
            }
            if (now >= start - HOUR && !dismissed(ctx, t, now)) {
                show(ctx, t, now, alert = alert && stage(ctx, "shown", t) < stageAt(now, start))
            }
        }
    }

    /** Ha acabado la película de la entrada [id]: se quita su aviso. */
    fun onEnd(ctx: Context, id: String) {
        ctx.getSystemService(NotificationManager::class.java)?.cancel(code(id))
    }

    /** Ha saltado una alarma de la entrada [id]. */
    fun onAlarm(ctx: Context, id: String) {
        val t = stored(ctx).firstOrNull { it.optString("id") == id } ?: return
        val now = System.currentTimeMillis()
        val current = stageAt(now, t.optLong("start"))
        // La otra alarma de esta etapa ya llegó, o se descartó el aviso: no se repite.
        if (stage(ctx, "shown", t) >= current || dismissed(ctx, t, now)) return
        show(ctx, t, now, alert = true)
    }

    /** Se ha deslizado el aviso de la entrada [id] para quitarlo. */
    fun onDismiss(ctx: Context, id: String) {
        val t = stored(ctx).firstOrNull { it.optString("id") == id } ?: return
        setStage(ctx, "dismissed", t, stageAt(System.currentTimeMillis(), t.optLong("start")))
    }

    /**
     * ¿Se quitó ya el aviso? El de una hora antes, si se quita, deja paso al de media hora;
     * quitado ese, no vuelve más.
     */
    private fun dismissed(ctx: Context, t: JSONObject, now: Long): Boolean {
        val d = stage(ctx, "dismissed", t)
        return d >= STAGE_HALF || d >= stageAt(now, t.optLong("start"))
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
            .setDeleteIntent(alarmIntent(ctx, id, 0, ACTION_DISMISS))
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
        if (alert) {
            setStage(ctx, "shown", t, stageAt(now, start))
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Con la app delante no hace falta que suene: en un grupo donde solo suena el
            // resumen (que no hay), el aviso llega callado.
            b.setGroup("tickets-$id").setGroupAlertBehavior(Notification.GROUP_ALERT_SUMMARY)
        }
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

/** Alarmas de los avisos de entradas y, tras reiniciar el móvil o actualizar la app, su reprogramación. */
class TicketAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            // Android borra las alarmas al apagar el móvil y al instalar una versión nueva.
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> TicketReminder.schedule(context, alert = true)
            else -> {
                val id = intent.getStringExtra(TicketReminder.EXTRA_TICKET) ?: return
                when (intent.action) {
                    TicketReminder.ACTION_END -> TicketReminder.onEnd(context, id)
                    TicketReminder.ACTION_DISMISS -> TicketReminder.onDismiss(context, id)
                    else -> TicketReminder.onAlarm(context, id)
                }
            }
        }
    }
}
