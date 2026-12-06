package com.veles.ezanvakti

import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.util.TimeZone
import java.time.LocalTime

fun main() {
    val place = PrayerPlace("Antalya", "Aksu")
    val day = LocalDate.of(2026, 12, 31)
    val start = Instant.parse("2026-12-30T21:00:00Z")
    val times = listOf(6, 8, 13, 15, 17, 19).map { LocalTime.of(it, 0) }
    val days = (0L..7L).map { VerifiedPrayerDay(place, day.plusDays(it), times) }
    val all = List(6) { PrayerAlarmSetting(true, true, 66) }
    fun plan(now: Instant = start, records: List<VerifiedPrayerDay> = days,
        settings: List<PrayerAlarmSetting> = all) = PrayerAlarmPlan.build(now, place, records, settings, 30)
    val full = plan()
    check(full.size == 85 && full.map { it.id }.toSet().size == 85)
    check(full == plan(records = days.reversed() + days.first()))
    check(full.count { it.title.contains("Cuma") } == 1)
    check(full.first().target == Instant.parse("2026-12-31T01:54:00Z"))
    check(plan(start.plusSeconds(5 * 3600)).size < full.size)
    check(plan(records = emptyList()).isEmpty())
    check(plan(records = listOf(days.first().copy(place = place.copy(district = "Alanya")))).isEmpty())
    check(plan(settings = List(6) { PrayerAlarmSetting(false, true, 10) }).size == 43)
    check(plan(start.plusSeconds(86400), days).first().id != full.first().id)
    check(plan(settings = List(6) { PrayerAlarmSetting(true, false, 1439) })
        .any { it.target == Instant.parse("2026-12-31T03:01:00Z") && it.title.startsWith("İmsak") })
    val first = full.first()
    val shifted = LocalDateTime.ofInstant(first.target.plusSeconds(60), VerifiedPrayerDay.zone)
    check(PrayerAlarmPlan.legacyOccurrenceId(shifted, first.title, all, 30) == first.id)
    check(PrayerAlarmPlan.legacyOccurrenceId(shifted, first.title, List(6) {
        PrayerAlarmSetting(false, false, 66)
    }, 30) == null)
    val offline = days.take(7)
    check(plan(start.plusSeconds(86400), offline).size == 73)
    check(plan(start.plusSeconds(3 * 86400), offline).size == 48)
    check(plan(start.plusSeconds(7 * 86400), offline).isEmpty())
    check(plan(start.plusSeconds(30 * 86400), offline).isEmpty())
    val originalZone = TimeZone.getDefault()
    try {
        for (zone in listOf("Europe/Istanbul", "UTC", "Europe/Berlin", "America/New_York", "Asia/Tokyo")) {
            TimeZone.setDefault(TimeZone.getTimeZone(zone))
            check(plan() == full)
        }
    } finally {
        TimeZone.setDefault(originalZone)
    }
    println("PrayerAlarmPlan: 21/21")
}
