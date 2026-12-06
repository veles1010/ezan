package com.veles.ezanvakti

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver
import io.flutter.plugins.sharedpreferences.ListEncoder
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDateTime

internal object AndroidPrayerAlarms {
    private const val channel = "prayer_reminders"
    private const val legacyQueue = "scheduled_notifications"
    private const val tag = "AndroidPrayerAlarms"
    private const val graceMillis = 120_000L
    private fun state(context: Context) = context.getSharedPreferences("android_prayer_alarms", Context.MODE_PRIVATE)
    private fun flutter(context: Context) = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
    private fun alarms(context: Context) = context.getSystemService(AlarmManager::class.java)
    private fun notifications(context: Context) = context.getSystemService(NotificationManager::class.java)
    fun cache(context: Context) = VerifiedPrayerDayCache(
        { key -> state(context).getString(key, null) ?: flutter(context).getString("flutter.$key", null) },
        { key, value -> state(context).edit().putString(key, value).commit() },
    )

    fun place(context: Context): PrayerPlace? =
        verifier(context, Instant.now()).city?.let(PrayerPlace::parse)

    private fun verifier(context: Context, now: Instant) =
        LegacyPrayerAlarmVerifier(flutter(context).all, now, ListEncoder()::decode)

    private fun settings(verifier: LegacyPrayerAlarmVerifier) = PrayerAlarmPlan.slugs.map { slug ->
        verifier.setting(slug)?.let { PrayerAlarmSetting(it.reminder, it.atTime, it.minutes) }
    }

    private fun fridayMinutes(verifier: LegacyPrayerAlarmVerifier) =
        (verifier.preference("friday_reminder_minutes_before") as? Number)?.toLong() ?: 0L

    @Synchronized
    fun saveCoordinates(context: Context, place: PrayerPlace, latitude: Double, longitude: Double): Boolean {
        if (place(context) != place || latitude !in 35.0..43.0 || longitude !in 25.0..46.0) return false
        if (coordinates(context, place) != null) return true
        return state(context).edit().putString("coordinates:${place.displayName}", "$latitude,$longitude").commit()
    }

    fun coordinates(context: Context, place: PrayerPlace): String? =
        runCatching { state(context).getString("coordinates:${place.displayName}", null) }
            .getOrNull().takeIf { PrayerCoordinates.parse(it) != null }

    fun storedCoordinatesForSelectedPlace(context: Context, requested: String?): String? {
        val selected = PrayerCoordinateMigration.matchingSelectedPlace(flutter(context).all, requested) ?: return null
        return coordinates(context, selected)
    }

    @Synchronized
    fun coordinatesForRefresh(context: Context, place: PrayerPlace): PrayerCoordinates? {
        if (PrayerCoordinateMigration.selectedPlace(flutter(context).all) != place) return null
        val stored = coordinates(context, place)
        val coordinates = PrayerCoordinateMigration.resolve(place, stored) {
            runCatching {
                context.assets.open(PrayerCoordinateMigration.asset).bufferedReader().use { it.readLines() }
            }.getOrDefault(emptyList())
        } ?: return null
        if (stored == null) {
            if (!saveCoordinates(context, place, coordinates.latitude, coordinates.longitude)) return null
            Log.i(tag, "Prayer coordinates migrated from registered place catalog")
        }
        return coordinates
    }

    private fun desired(context: Context, place: PrayerPlace, now: Instant): List<PrayerAlarm> {
        val verifier = verifier(context, now)
        val today = now.atZone(VerifiedPrayerDay.zone).toLocalDate()
        val cache = cache(context)
        val days = (0 until PrayerAlarmPlan.DAYS).mapNotNull { cache.get(place, today.plusDays(it.toLong())) }
        return PrayerAlarmPlan.build(now, place, days, settings(verifier), fridayMinutes(verifier))
    }

    @Synchronized
    fun reconcile(context: Context): Map<String, Boolean> {
        val now = Instant.now()
        val place = place(context)
        val canNotify = notifications(context).areNotificationsEnabled()
        val exact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms(context).canScheduleExactAlarms()
        val plan = if (place != null && canNotify) desired(context, place, now) else emptyList()
        val reserved = retainLegacy(context, now, plan, canNotify, place)
        val candidates = plan.filterNot { it.id in reserved }
        val prefs = state(context)
        val ids = prefs.getStringSet("ids", emptySet()).orEmpty().map(String::toInt).toSet()
        val newIds = candidates.map(PrayerAlarm::id).toSet()
        // Keep both sets durably until cancellation and scheduling complete.
        val journal = prefs.edit().putStringSet("ids", (ids + newIds).map(Int::toString).toSet())
        for ((key, value) in prefs.all) {
            if (key.startsWith("posted:") && value is Long && value < now.minusSeconds(8 * 86400).toEpochMilli()) {
                journal.remove(key)
            }
        }
        check(journal.commit())
        (ids - newIds).forEach { id ->
            pending(context, id, false)?.let { alarms(context).cancel(it); it.cancel() }
        }
        candidates.forEach { event ->
            val operation = checkNotNull(pending(context, event.id, true, event.target.toEpochMilli()))
            if (exact) {
                alarms(context).setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, event.target.toEpochMilli(), operation)
            } else {
                alarms(context).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, event.target.toEpochMilli(), operation)
            }
        }
        check(prefs.edit().putStringSet("ids", newIds.map(Int::toString).toSet()).commit())
        if (place != null) Log.i(tag, "Prayer plan reconciled: native=${newIds.size}, legacy=${reserved.size}, exact=$exact")
        return mapOf("scheduledAny" to (candidates.isNotEmpty() || reserved.isNotEmpty()),
            "exactAlarmPermissionRequired" to (!exact && plan.isNotEmpty()))
    }

    private fun signature(event: PrayerAlarm): Triple<Instant, String, String> =
        Triple(event.target, event.title, event.body)

    private fun retainLegacy(context: Context, now: Instant, plan: List<PrayerAlarm>,
        canNotify: Boolean, place: PrayerPlace?): Set<Int> {
        val prefs = context.getSharedPreferences(legacyQueue, Context.MODE_PRIVATE)
        val queue = JSONArray(prefs.getString(legacyQueue, "[]"))
        val kept = JSONArray()
        val candidates = plan.associateBy(::signature)
        val reservations = mutableSetOf<Int>()
        val verifier = verifier(context, now)
        val prayerSettings = settings(verifier)
        val friday = fridayMinutes(verifier)
        val nativeCache = cache(context)
        for (index in 0 until queue.length()) {
            val entry = queue.getJSONObject(index)
            val id = entry.getInt("id")
            if (!LegacyPrayerAlarmVerifier.isPrayerAlarm(id)) {
                kept.put(entry)
                continue
            }
            val local = runCatching { LocalDateTime.parse(entry.getString("scheduledDateTime")) }.getOrNull()
            val target = local?.atZone(VerifiedPrayerDay.zone)?.toInstant()
            val body = entry.optString("body")
            val title = entry.optString("title")
            val signature = target?.let { Triple(it, title, body) }
            val knownDay = place != null && local != null &&
                nativeCache.get(place, local.toLocalDate()) != null &&
                nativeCache.get(place, local.toLocalDate().plusDays(1)) != null
            val samePlace = place != null && (body.startsWith("${place.displayName} · ") ||
                body.startsWith("${place.displayName} için "))
            val indexOfPrayer = prayerNames.indexOfFirst { title == "$it vakti" || title == "$it vakti yaklaşıyor" }
            val setting = PrayerAlarmPlan.slugs.getOrNull(indexOfPrayer)?.let(verifier::setting)
            val preferenceMatches = setting != null && if (title.endsWith("yaklaşıyor")) {
                setting.reminder && body.endsWith("vaktine ${setting.minutes} dakika kaldı.")
            } else {
                setting.atTime
            }
            val uncertain = !knownDay && samePlace && preferenceMatches &&
                entry.optString("payload") == "verified_istanbul_prayer_v3"
            val candidate = signature?.let { candidates[it] }
            val occurrence = candidate?.id ?: local?.let {
                PrayerAlarmPlan.legacyOccurrenceId(it, title, prayerSettings, friday)
            }
            if (canNotify && local != null && target != null && target.isAfter(now) &&
                entry.optString("timeZoneName") == VerifiedPrayerDay.zone.id &&
                (candidate != null || verifier.matches(entry, local) || uncertain) &&
                occurrence != null && reservations.add(occurrence)) {
                kept.put(entry)
                continue
            }
            val operation = PendingIntent.getBroadcast(context, id,
                Intent(context, ScheduledNotificationReceiver::class.java),
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)
            operation?.let { alarms(context).cancel(it); it.cancel() }
        }
        if (kept.toString() != queue.toString()) check(prefs.edit().putString(legacyQueue, kept.toString()).commit())
        return reservations
    }

    private fun pending(context: Context, id: Int, create: Boolean, target: Long = 0): PendingIntent? =
        PendingIntent.getBroadcast(context, id,
            Intent(context, AndroidPrayerAlarmReceiver::class.java).putExtra("id", id).putExtra("target", target),
            PendingIntent.FLAG_IMMUTABLE or if (create) PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_NO_CREATE)

    private val prayerNames = listOf("İmsak", "Güneş", "Öğle", "İkindi", "Akşam", "Yatsı")

    @Synchronized
    fun deliver(context: Context, id: Int, target: Long) {
        val now = Instant.now()
        val delta = now.toEpochMilli() - target
        if (delta !in 0L..graceMillis || !notifications(context).areNotificationsEnabled()) return
        val place = place(context) ?: return
        // Reconstruct the event using its pre-vade state, even at midnight.
        val event = desired(context, place, Instant.ofEpochMilli(target - 1))
            .firstOrNull { it.id == id && it.target.toEpochMilli() == target } ?: return
        val prefs = state(context)
        if (prefs.getLong("posted:$id", 0) == target) return
        if (!prefs.edit().putLong("posted:$id", target).commit()) return
        val manager = notifications(context)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel(channel, "Namaz Hatırlatmaları",
                NotificationManager.IMPORTANCE_HIGH).apply { description = "Namaz vakitlerinden önce uyarı gönderir." })
            Notification.Builder(context, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_SOUND or Notification.DEFAULT_VIBRATE)
        }
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        manager.notify(id, builder.setSmallIcon(R.mipmap.ic_launcher).setContentTitle(event.title)
            .setContentText(event.body).setAutoCancel(true).setContentIntent(open).build())
    }
}

class AndroidPrayerAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        AndroidPrayerAlarms.deliver(context, intent.getIntExtra("id", 0), intent.getLongExtra("target", 0))
    }
}
