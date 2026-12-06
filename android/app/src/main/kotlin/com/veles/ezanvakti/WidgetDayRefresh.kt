package com.veles.ezanvakti

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import java.time.Instant
import java.time.ZoneId

class WidgetDayRefresh : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, PrayerTimesWidgetProvider::class.java))
        if (ids.isNotEmpty()) PrayerTimesWidgetProvider().onUpdate(context, manager, ids)
    }

    companion object {
        private val zone = ZoneId.of("Europe/Istanbul")
        private const val action = "com.veles.ezanvakti.WIDGET_DAY_REFRESH"

        private fun pending(context: Context, flags: Int): PendingIntent? =
            PendingIntent.getBroadcast(
                context, 0, Intent(context, WidgetDayRefresh::class.java).setAction(action),
                flags or PendingIntent.FLAG_IMMUTABLE
            )

        fun schedule(context: Context, now: Instant) {
            val end = now.atZone(zone).toLocalDate().plusDays(1).atStartOfDay(zone)
            val alarm = pending(context, PendingIntent.FLAG_UPDATE_CURRENT) ?: return
            context.getSystemService(AlarmManager::class.java)
                .set(AlarmManager.RTC, end.toInstant().toEpochMilli(), alarm)
        }

        fun cancel(context: Context) {
            val alarm = pending(context, PendingIntent.FLAG_NO_CREATE) ?: return
            context.getSystemService(AlarmManager::class.java).cancel(alarm)
            alarm.cancel()
        }
    }
}
