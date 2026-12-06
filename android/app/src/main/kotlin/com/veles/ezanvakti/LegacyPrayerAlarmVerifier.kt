package com.veles.ezanvakti

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.ZoneId
import org.json.JSONArray
import org.json.JSONObject

/**
 * Checks existing plugin records only. Alarm creation and delivery stay with
 * flutter_local_notifications, using the original ID and scheduling metadata.
 */
internal class LegacyPrayerAlarmVerifier(
    private val preferences: Map<String, *>,
    now: Instant,
    private val decodeLegacyList: (String) -> List<String>,
) {
    private val today = now.atZone(zone).toLocalDate()
    val city = selectedCity()
    private val schedules = listOf(today, today.plusDays(1)).associateWith(::readDay)

    fun matches(record: JSONObject, whenLocal: LocalDateTime): Boolean {
        val place = city ?: return false
        val id = record.getInt("id")
        val title = record.optString("title")
        val body = record.optString("body")
        if (record.optString("channelId") != "prayer_reminders" ||
            repeatingFields.any { record.has(it) && !record.isNull(it) }
        ) return false

        for ((day, times) in schedules) {
            if (times == null) continue
            if (id in 200000..299999) {
                val minutes = preference("friday_reminder_minutes_before") as? Number
                val offset = minutes?.toLong()
                if (offset in setOf(15L, 30L, 60L) && day.dayOfWeek == DayOfWeek.FRIDAY &&
                    title == "🕌 Cuma Namazı" && body == "Cuma namazına $offset dakika kaldı." &&
                    day.atTime(times[2]).minusMinutes(offset!!) == whenLocal
                ) return true
                continue
            }
            prayers.forEachIndexed { index, prayer ->
                val setting = setting(prayer.slug) ?: return@forEachIndexed
                val time = times[index]
                val formatted = time.format(clockFormat)
                val atTimeId = id == 300001 + index * 2
                val reminderId = id == 300000 + index * 2 || id in 100000..199999
                if (atTimeId && setting.atTime && day.atTime(time) == whenLocal &&
                    title == "${prayer.name} vakti" && body == "$place · $formatted"
                ) return true
                if (reminderId && setting.reminder &&
                    day.atTime(time).minusMinutes(setting.minutes) == whenLocal &&
                    title == "${prayer.name} vakti yaklaşıyor" &&
                    body == "$place için $formatted vaktine ${setting.minutes} dakika kaldı."
                ) return true
            }
        }
        return false
    }

    private fun selectedCity(): String? {
        val province = preference("selected_province") as? String
        val district = preference("selected_district") as? String
        val legacy = (preference("selected_city") as? String)?.takeIf { it.isNotBlank() }
        if (province.isNullOrBlank()) return legacy
        val place = if (district.isNullOrBlank()) province else "$province / $district"
        // Fail closed for a partially written location selection.
        return place.takeIf { legacy == null || legacy == place }
    }

    private fun readDay(day: LocalDate): List<LocalTime>? = runCatching {
        val place = city ?: return null
        val stamp = day.format(dayFormat)
        val cached = preference("prayer.aladhan.v1.Europe-Istanbul.13.$place.$stamp") as? String
            ?: return null
        val data = JSONObject(cached).getJSONObject("data")
        val metadata = data.getJSONObject("meta")
        if (data.getJSONObject("date").getJSONObject("gregorian").getString("date") != stamp ||
            metadata.getString("timezone") != zone.id ||
            metadata.getJSONObject("method").opt("id")?.toString() != "13"
        ) return null
        val times = data.getJSONObject("timings")
        prayers.map { prayer ->
            val value = times.getString(prayer.key)
            if (!clockPattern.matches(value)) return null
            val (hour, minute) = value.split(':').map(String::toInt)
            LocalTime.of(hour, minute)
        }
    }.getOrNull()

    fun setting(slug: String): Setting? {
        val key = "notification_$slug"
        val encoded = preference("${key}_setting")
        if (encoded != null) {
            if (encoded !is String || !encoded.startsWith(listPrefix)) return null
            val list = runCatching {
                val raw = encoded.removePrefix(listPrefix)
                if (raw.startsWith("!")) {
                    val values = JSONArray(raw.substring(1))
                    List(values.length(), values::getString)
                } else {
                    decodeLegacyList(raw)
                }
            }.getOrNull() ?: return null
            if (list.size != 3 || list.take(2).any { it != "true" && it != "false" }) return null
            return Setting(list[0] == "true", list[1] == "true", normalizedOffset(list[2].toLongOrNull()))
        }
        return Setting(
            preference("${key}_enabled") as? Boolean ?: true,
            false,
            normalizedOffset((preference("${key}_minutes_before") as? Number)?.toLong()),
        )
    }

    fun preference(key: String): Any? = preferences["flutter.$key"]

    private fun normalizedOffset(value: Long?): Long =
        value?.takeIf { it in 2..1439 } ?: 10

    private data class Prayer(val name: String, val key: String, val slug: String)
    data class Setting(val reminder: Boolean, val atTime: Boolean, val minutes: Long)

    companion object {
        internal val zone = ZoneId.of("Europe/Istanbul")
        private const val verifiedPayload = "verified_istanbul_prayer_v3"

        internal fun isPrayerAlarm(id: Int) = id in 100000..299999 || id in 300000..300011

        internal fun reconcile(
            queue: JSONArray,
            now: Instant,
            verifier: LegacyPrayerAlarmVerifier,
            exactAllowed: Boolean,
        ): JSONArray {
            val retained = JSONArray()
            val ids = mutableSetOf<Int>()
            val occurrences = mutableSetOf<Triple<LocalDateTime, String, String>>()
            val records = (0 until queue.length()).map(queue::getJSONObject)
                .sortedByDescending { it.optString("payload") == verifiedPayload }
            for (original in records) {
                val id = original.getInt("id")
                if (!isPrayerAlarm(id)) {
                    retained.put(original)
                    continue
                }
                if (original.optString("timeZoneName") != zone.id) continue
                val target = runCatching {
                    LocalDateTime.parse(original.getString("scheduledDateTime"))
                }.getOrNull() ?: continue
                if (!target.atZone(zone).toInstant().isAfter(now)) continue
                if (original.optString("payload") != verifiedPayload && !verifier.matches(original, target)) continue
                val occurrence = Triple(target, original.optString("title"), original.optString("body"))
                if (id in ids || !occurrences.add(occurrence)) continue
                ids.add(id)

                val item = JSONObject(original.toString()).put("payload", verifiedPayload)
                if (!exactAllowed) item.put("scheduleMode", "inexactAllowWhileIdle")
                retained.put(item)
            }
            return retained
        }

        private const val listPrefix = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu"
        private val clockPattern = Regex("""\d{1,2}:\d{2}""")
        private val clockFormat = DateTimeFormatter.ofPattern("HH:mm", java.util.Locale.ROOT)
        private val dayFormat = DateTimeFormatter.ofPattern("dd-MM-uuuu", java.util.Locale.ROOT)
        private val repeatingFields = listOf(
            "repeatInterval", "repeatIntervalMilliseconds", "scheduledNotificationRepeatFrequency",
            "matchDateTimeComponents",
        )
        private val prayers = listOf(
            Prayer("İmsak", "Fajr", "imsak"),
            Prayer("Güneş", "Sunrise", "gunes"),
            Prayer("Öğle", "Dhuhr", "ogle"),
            Prayer("İkindi", "Asr", "ikindi"),
            Prayer("Akşam", "Maghrib", "aksam"),
            Prayer("Yatsı", "Isha", "yatsi"),
        )
    }
}
