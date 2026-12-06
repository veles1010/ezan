package com.veles.ezanvakti

import java.time.LocalDate
import java.time.LocalTime

fun main() {
    val place = PrayerPlace("Antalya", "Aksu")
    val days = listOf(LocalDate.of(2026, 12, 31), LocalDate.of(2027, 1, 1))
    val storage = mutableMapOf<String, String>()
    val cache = VerifiedPrayerDayCache(storage::get) { key, value -> storage.put(key, value); true }
    fun response(day: LocalDate) = """{"data":{"date":{"gregorian":{"date":"${day.format(VerifiedPrayerDay.dateFormat)}"}},"meta":{"timezone":"Europe/Istanbul","method":{"id":13}},"timings":{"Fajr":"06:22","Sunrise":"07:45","Dhuhr":"12:50","Asr":"15:20","Maghrib":"17:47","Isha":"19:09"}}}"""

    var passed = 0
    fun verify(condition: Boolean) { check(condition); passed++ }
    verify(PrayerPlace.parse(place.displayName) == place)
    verify(PrayerPlace.parse("Antalya / ") == null)
    verify(cache.put(place, days[0], response(days[0])))
    verify(cache.put(place, days[1], response(days[1])))
    verify(cache.get(place, days[1])?.times?.first() == LocalTime.of(6, 22))
    verify(cache.get(place, days[0])?.date == days[0])
    verify(cache.get(place.copy(district = "Alanya"), days[0]) == null)
    verify(cache.get(place, days[1].plusDays(1)) == null)
    val good = response(days[1])
    for (bad in listOf("{", response(days[0]), good.replace("Isha", "Unknown"),
        good.replace("06:22", "25:22"), good.replace("Europe/Istanbul", "UTC"), good.replace("13", "2"))) {
        verify(!cache.put(place, days[1], bad))
        verify(cache.get(place, days[1])?.times?.size == 6)
    }
    fun row(day: LocalDate) = org.json.JSONObject(response(day)).getJSONObject("data")
    val next = days[1].plusDays(1)
    val partial = """{"data":[${row(next)},{"date":{"gregorian":{"date":"01-01-2027"}}}]}"""
    verify(cache.importCalendar(place, setOf(days[1], next), partial) == setOf(next))
    verify(cache.get(place, days[1])?.times?.size == 6)
    val duplicate = """{"data":[${row(next)},${row(next)}]}"""
    verify(cache.importCalendar(place, setOf(next), duplicate).isEmpty())
    println("VerifiedPrayerDay: $passed/$passed")
}
