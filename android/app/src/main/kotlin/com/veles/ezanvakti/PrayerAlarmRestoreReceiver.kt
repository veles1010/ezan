package com.veles.ezanvakti

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver
import com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver
import java.time.Instant
import io.flutter.plugins.sharedpreferences.ListEncoder
import org.json.JSONArray

/**
 * Filters the persisted queue before the pinned notification plugin restores it.
 * Keep the storage names, component and PendingIntent identity in sync with 17.2.4.
 */
class PrayerAlarmRestoreReceiver : ScheduledNotificationBootReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED) {
            restoreMultiDay(context)
            return
        }
        val prefs = context.getSharedPreferences(QUEUE, Context.MODE_PRIVATE)
        val raw = prefs.getString(QUEUE, null)
        if (raw == null) {
            super.onReceive(context, intent)
            restoreMultiDay(context)
            return
        }
        try {
            val queue = JSONArray(raw)
            val now = Instant.now()
            val flutterPreferences = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val verifier = LegacyPrayerAlarmVerifier(flutterPreferences.all, now, ListEncoder()::decode)
            val alarmManager = context.getSystemService(AlarmManager::class.java)
            val exactAllowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                alarmManager.canScheduleExactAlarms()
            val retained = LegacyPrayerAlarmVerifier.reconcile(queue, now, verifier, exactAllowed)
            val notificationsEnabled = context.getSystemService(NotificationManager::class.java)
                .areNotificationsEnabled()
            val retainedIds = (0 until retained.length()).map { retained.getJSONObject(it).getInt("id") }.toSet()
            val queuedIds = (0 until queue.length()).map { queue.getJSONObject(it).getInt("id") }.toSet()
            for (id in queuedIds) {
                if (LegacyPrayerAlarmVerifier.isPrayerAlarm(id) && (!notificationsEnabled || id !in retainedIds)) cancel(context, id)
            }
            if (retained.toString() != raw &&
                !prefs.edit().putString(QUEUE, retained.toString()).commit()) {
                Log.w(TAG, "Prayer alarm queue reconciliation could not be committed")
                return
            }
            if (notificationsEnabled) super.onReceive(context, intent)
        } catch (error: Exception) {
            Log.w(TAG, "Skipped restoring an unreadable scheduled alarm queue", error)
        } finally {
            restoreMultiDay(context)
        }
    }

    private fun restoreMultiDay(context: Context) {
        runCatching { AndroidPrayerAlarms.reconcile(context) }
            .onFailure { Log.w(TAG, "Could not reconcile the multi-day alarm plan", it) }
        PrayerRefreshJob.ensure(context, initial = true)
    }

    private fun cancel(context: Context, id: Int) {
        val pending = PendingIntent.getBroadcast(
            context, id, Intent(context, ScheduledNotificationReceiver::class.java),
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        ) ?: return
        context.getSystemService(AlarmManager::class.java).cancel(pending)
        pending.cancel()
    }

    companion object {
        private const val QUEUE = "scheduled_notifications"
        private const val TAG = "PrayerAlarmRestore"
    }
}
