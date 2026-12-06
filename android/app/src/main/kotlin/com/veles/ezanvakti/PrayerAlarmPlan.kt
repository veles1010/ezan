package com.veles.ezanvakti

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale

internal data class PrayerAlarmSetting(val reminder: Boolean, val atTime: Boolean, val minutes: Long)

internal data class PrayerAlarm(
    val id: Int,
    val target: Instant,
    val title: String,
    val body: String,
)

internal object PrayerAlarmPlan {
    const val DAYS = 7
    val slugs = listOf("imsak", "gunes", "ogle", "ikindi", "aksam", "yatsi")
    private val names = listOf("İmsak", "Güneş", "Öğle", "İkindi", "Akşam", "Yatsı")
    private val clock = DateTimeFormatter.ofPattern("HH:mm", Locale.ROOT)

    fun build(
        now: Instant,
        place: PrayerPlace,
        days: List<VerifiedPrayerDay>,
        settings: List<PrayerAlarmSetting?>,
        fridayMinutes: Long,
    ): List<PrayerAlarm> {
        val today = now.atZone(VerifiedPrayerDay.zone).toLocalDate()
        return buildList {
            for (day in days.filter { it.place == place && !it.date.isBefore(today) &&
                it.date.isBefore(today.plusDays(DAYS.toLong())) }.distinctBy { it.date }) {
                day.times.forEachIndexed { index, time ->
                    val setting = settings[index] ?: return@forEachIndexed
                    val at = day.date.atTime(time).atZone(VerifiedPrayerDay.zone).toInstant()
                    val name = names[index]
                    val formatted = time.format(clock)
                    if (setting.reminder && setting.minutes in 2..1439) {
                        add(PrayerAlarm(id(day.date, index * 2), at.minusSeconds(setting.minutes * 60),
                            "$name vakti yaklaşıyor",
                            "${place.displayName} için $formatted vaktine ${setting.minutes} dakika kaldı."))
                    }
                    if (setting.atTime) add(PrayerAlarm(id(day.date, index * 2 + 1), at,
                        "$name vakti", "${place.displayName} · $formatted"))
                }
                if (day.date.dayOfWeek == DayOfWeek.FRIDAY && fridayMinutes in listOf(15L, 30L, 60L)) {
                    val noon = day.date.atTime(day.times[2]).atZone(VerifiedPrayerDay.zone).toInstant()
                    add(PrayerAlarm(id(day.date, 12), noon.minusSeconds(fridayMinutes * 60),
                        "🕌 Cuma Namazı", "Cuma namazına $fridayMinutes dakika kaldı."))
                }
            }
        }.filter { it.target.isAfter(now) }.sortedWith(compareBy(PrayerAlarm::target, PrayerAlarm::id))
    }

    private fun id(date: LocalDate, slot: Int): Int {
        require(date.year in 1970..9999)
        return 10_000_000 + date.toEpochDay().toInt() * 16 + slot
    }

    fun legacyOccurrenceId(
        target: LocalDateTime,
        title: String,
        settings: List<PrayerAlarmSetting?>,
        fridayMinutes: Long,
    ): Int? {
        if (title == "🕌 Cuma Namazı" && fridayMinutes in setOf(15L, 30L, 60L)) {
            return id(target.plusMinutes(fridayMinutes).toLocalDate(), 12)
        }
        for ((index, name) in names.withIndex()) {
            val setting = settings[index] ?: continue
            if (title == "$name vakti" && setting.atTime) return id(target.toLocalDate(), index * 2 + 1)
            if (title == "$name vakti yaklaşıyor" && setting.reminder) {
                return id(target.plusMinutes(setting.minutes).toLocalDate(), index * 2)
            }
        }
        return null
    }
}
