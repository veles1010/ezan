package com.veles.ezanvakti

import java.io.File

fun main() {
    val catalog = File(PrayerCoordinateMigration.catalogPath).readLines()
    val aksu = PrayerPlace("Antalya", "Aksu")
    val antalya = PrayerPlace("Antalya", null)
    val istanbul = PrayerPlace("İstanbul", null)
    fun resolve(place: PrayerPlace, stored: String? = null) =
        PrayerCoordinateMigration.resolve(place, stored) { catalog }
    fun selected(vararg values: Pair<String, Any>) =
        PrayerCoordinateMigration.selectedPlace(values.associate { "flutter.${it.first}" to it.second })
    check(selected("selected_province" to "Antalya", "selected_district" to "Aksu") == aksu)
    check(selected("selected_city" to "Antalya / Aksu") == aksu)
    check(selected("selected_city" to "İstanbul", "selected_province" to "İstanbul") == istanbul)
    check(selected("selected_city" to "Antalya", "selected_province" to "Antalya", "selected_district" to "Aksu") == null)
    check(selected("selected_district" to "Aksu", "selected_city" to "Antalya") == null)
    check(selected("selected_province" to "Antalya / Aksu") == null)
    check(selected("selected_province" to 123) == null)
    check(selected() == null)
    check(resolve(aksu) == PrayerCoordinates(36.9539, 30.8478))
    check(resolve(antalya) == PrayerCoordinates(36.8841, 30.7056))
    check(resolve(istanbul) == PrayerCoordinates(41.0082, 28.9784))
    check(resolve(PrayerPlace("Ankara", null)) == PrayerCoordinates(39.9208, 32.8541))
    check(resolve(PrayerPlace("Isparta", "Aksu")) == PrayerCoordinates(37.79889, 31.07111))
    check(resolve(PrayerPlace("Antalya", "Bilinmeyen")) == null)
    check(resolve(aksu, "36.96,30.85") == PrayerCoordinates(36.96, 30.85))
    check(resolve(aksu, "NaN,30.85") == resolve(aksu))
    check(resolve(aksu, "malformed") == resolve(aksu))
    val first = checkNotNull(resolve(aksu))
    check(resolve(aksu, "${first.latitude},${first.longitude}") == first)
    check(PrayerCoordinateMigration.resolve(aksu, null) { catalog + "Antalya / Aksu\t37.0\t30.0\tgeonames" } == null)
    check(PrayerCoordinateMigration.asset == "flutter_assets/${PrayerCoordinateMigration.catalogPath}")
    check(catalog.size == 887)
    check(catalog.drop(1).count { it.endsWith("\tlegacy") } == 7)
    check(resolve(PrayerPlace("istanbul", null)) == resolve(istanbul))
    check(resolve(PrayerPlace("Ankara", "Çankaya")) == null)
    check(resolve(PrayerPlace("Konya", "Selçuklu")) == PrayerCoordinates(37.8842, 32.49222))
    check(PrayerCoordinateMigration.resolve(aksu, null) { listOf("# invalid", "Antalya / Aksu\t36.9\t30.8\tlegacy") } == null)
    check(PrayerCoordinateMigration.resolve(aksu, null) { listOf(catalog.first(), "Antalya / Aksu\tNaN\t30.8\tlegacy") } == null)
    check(PrayerCoordinateMigration.resolve(aksu, null) { listOf(catalog.first(), "Antalya / Aksu\t36.9\t30.8\tother") } == null)
    val selection = mapOf("flutter.selected_city" to aksu.displayName)
    check(PrayerCoordinateMigration.matchingSelectedPlace(selection, "antalya / aksu") == aksu)
    check(PrayerCoordinateMigration.matchingSelectedPlace(selection, "Isparta / Aksu") == null)
    check(PrayerCoordinateMigration.matchingSelectedPlace(selection, "Antalya") == null)
    check(PrayerCoordinateMigration.resolve(aksu, "36.96,30.85") { error("stored place must not read the catalog") } == PrayerCoordinates(36.96, 30.85))
    val keys = HashSet<String>()
    var readCount = 0
    for (row in catalog.drop(1)) {
        val (name, latitude, longitude) = row.split('\t')
        check(keys.add(name))
        val place = checkNotNull(PrayerPlace.parse(name))
        check(resolve(place) == PrayerCoordinates(latitude.toDouble(), longitude.toDouble()))
        readCount++
    }
    check(readCount == 886)
    println("PrayerCoordinateMigration: 33/33; catalog rows resolved: $readCount")
}
