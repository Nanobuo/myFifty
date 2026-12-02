package com.nanobuo.myfifty.notify

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.nanobuo.myfifty.MainActivity
import com.nanobuo.myfifty.R

object Notifications {
    const val CHANNEL_ACTIVITY = "activity"
    const val CHANNEL_REMINDERS = "reminders"
    private const val ID_ACTIVITY = 1001
    private const val ID_SETTLE = 1002
    private const val ID_RECURRING = 1003

    fun createChannels(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_ACTIVITY, "Attività dei coinquilini", NotificationManager.IMPORTANCE_DEFAULT)
                .apply { description = "Spese aggiunte, modificate o eliminate dagli altri membri della casa" }
        )
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_REMINDERS, "Promemoria", NotificationManager.IMPORTANCE_DEFAULT)
                .apply { description = "Saldo di fine mese e spese ricorrenti da aggiungere" }
        )
    }

    fun canNotify(context: Context): Boolean =
        Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    private fun openApp(context: Context): PendingIntent = PendingIntent.getActivity(
        context, 0,
        Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    /** Una sola notifica che riassume le novità (le ultime righe in vista espansa). */
    fun showActivity(context: Context, lines: List<String>) {
        if (lines.isEmpty() || !canNotify(context)) return
        val title = if (lines.size == 1) "Novità in casa" else "${lines.size} novità in casa"
        val style = NotificationCompat.InboxStyle().also { st -> lines.takeLast(6).forEach { st.addLine(it) } }
        if (lines.size > 6) style.setSummaryText("e altre ${lines.size - 6}")
        post(context, ID_ACTIVITY, NotificationCompat.Builder(context, CHANNEL_ACTIVITY)
            .setContentTitle(title)
            .setContentText(lines.last())
            .setStyle(style)
            .setNumber(lines.size))
    }

    fun showSettleReminder(context: Context, monthName: String, text: String) =
        post(context, ID_SETTLE, NotificationCompat.Builder(context, CHANNEL_REMINDERS)
            .setContentTitle("Saldo di $monthName")
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text)))

    fun showRecurringReminder(context: Context, text: String) =
        post(context, ID_RECURRING, NotificationCompat.Builder(context, CHANNEL_REMINDERS)
            .setContentTitle("Spese ricorrenti")
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text)))

    private fun post(context: Context, id: Int, b: NotificationCompat.Builder) {
        if (!canNotify(context)) return
        val n = b.setSmallIcon(R.drawable.ic_notification)
            .setColor(0xFF2F7A50.toInt())
            .setContentIntent(openApp(context))
            .setAutoCancel(true)
            .build()
        try { NotificationManagerCompat.from(context).notify(id, n) } catch (_: SecurityException) {}
    }
}
