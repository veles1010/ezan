package com.veles.ezanvakti

import org.json.JSONObject
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

internal data class PrayerPlace(val province: String, val district: String?) {
    val displayName: String get() = district?.let { "$province / $it" } ?: province

    companion object {
        fun parse(value: String): PrayerPlace? {
            val parts = value.split(" / ")
            if (parts.size !in 1..2 || parts.any { it.isBlank() || '/' in it }) return null
            return PrayerPlace(parts[0], parts.getOrNull(1))
        }
    }
}

internal data class VerifiedPrayerDay(
    val place: PrayerPlace,
    val date: LocalDate,
    val times: List<LocalTime>,
) {
    companion object {
        val zone: ZoneId = ZoneId.of("Europe/Istanbul")
        val dateFormat: DateTimeFormatter = DateTimeFormatter.ofPattern("dd-MM-uuuu", Locale.ROOT)
        private val fields = listOf("Fajr", "Sunrise", "Dhuhr", "Asr", "Maghrib", "Isha")
        private val clock = Regex("""\d{1,2}:\d{2}""")

        fun decode(place: PrayerPlace, expected: LocalDate, body: String): VerifiedPrayerDay? = runCatching {
            val data = JSONObject(body).getJSONObject("data")
            require(data.getJSONObject("date").getJSONObject("gregorian").getString("date") == expected.format(dateFormat))
            val meta = data.getJSONObject("meta")
            require(meta.getString("timezone") == zone.id && meta.getJSONObject("method").get("id").toString() == "13")
            val timings = data.getJSONObject("timings")
            val times = fields.map { field ->
                val time = timings.getString(field)
                require(clock.matches(time))
                LocalTime.of(time.substringBefore(':').toInt(), time.substringAfter(':').toInt())
            }
            VerifiedPrayerDay(place, expected, times)
        }.getOrNull()
    }
}

/** Stores a validated Aladhan method 13 response under its exact requested place and date. */
internal class VerifiedPrayerDayCache(
    private val read: (String) -> String?,
    private val write: (String, String) -> Boolean,
) {
    fun get(place: PrayerPlace, date: LocalDate): VerifiedPrayerDay? =
        read(key(place, date))?.let { VerifiedPrayerDay.decode(place, date, it) }

    fun put(place: PrayerPlace, date: LocalDate, response: String): Boolean =
        VerifiedPrayerDay.decode(place, date, response) != null && write(key(place, date), response)

    fun importCalendar(place: PrayerPlace, requested: Set<LocalDate>, body: String): Set<LocalDate> {
        val rows = runCatching { JSONObject(body).getJSONArray("data") }.getOrNull() ?: return emptySet()
        val candidates = mutableMapOf<LocalDate, String>()
        val repeated = mutableSetOf<LocalDate>()
        val expected = requested.associateBy { it.format(VerifiedPrayerDay.dateFormat) }
        for (index in 0 until rows.length()) {
            val row = rows.optJSONObject(index) ?: continue
            val stamp = row.optJSONObject("date")?.optJSONObject("gregorian")?.optString("date")
            val date = expected[stamp] ?: continue
            if (candidates.containsKey(date)) repeated.add(date)
            val timings = row.optJSONObject("timings")
            if (timings != null) {
                val keys = timings.keys()
                while (keys.hasNext()) {
                    val field = keys.next()
                    val value = timings.opt(field)
                    if (value is String && value.endsWith(" (+03)")) {
                        timings.put(field, value.removeSuffix(" (+03)"))
                    }
                }
            }
            candidates[date] = JSONObject().put("data", row).toString()
        }
        return candidates.filter { (date, data) -> date !in repeated && put(place, date, data) }.keys
    }

    private fun key(place: PrayerPlace, date: LocalDate): String =
        "prayer.aladhan.v1.Europe-Istanbul.13.${place.displayName}.${date.format(VerifiedPrayerDay.dateFormat)}"
}
