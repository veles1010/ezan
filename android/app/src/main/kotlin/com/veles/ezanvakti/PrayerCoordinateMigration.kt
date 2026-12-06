package com.veles.ezanvakti

internal data class PrayerCoordinates(val latitude: Double, val longitude: Double) {
    companion object {
        fun parse(value: String?): PrayerCoordinates? {
            val parts = value?.split(',') ?: return null
            if (parts.size != 2) return null
            val latitude = parts[0].toDoubleOrNull() ?: return null
            val longitude = parts[1].toDoubleOrNull() ?: return null
            return if (latitude in 35.0..43.0 && longitude in 25.0..46.0) {
                PrayerCoordinates(latitude, longitude)
            } else null
        }
    }
}

internal object PrayerCoordinateMigration {
    const val catalogPath = "assets/locations/prayer-coordinate-catalog.tsv"
    const val asset = "flutter_assets/$catalogPath"
    private const val header = "# prayer-coordinate-catalog v1"

    private val nameSuffix = Regex(" (province|district|ili|ilcesi|belediyesi|mahallesi)")

    private fun normalizedName(value: String): String = value.lowercase()
        .replace("\u0307", "").replace('ç', 'c').replace('ğ', 'g')
        .replace('ı', 'i').replace('ö', 'o').replace('ş', 's').replace('ü', 'u')
        .replace(nameSuffix, "").trim()

    private fun key(place: PrayerPlace): Pair<String, String?> =
        normalizedName(place.province) to place.district?.let(::normalizedName)

    fun matchingSelectedPlace(preferences: Map<String, *>, requested: String?): PrayerPlace? {
        val selected = selectedPlace(preferences) ?: return null
        val parsed = requested?.let(PrayerPlace::parse) ?: return null
        return selected.takeIf { key(it) == key(parsed) }
    }

    fun selectedPlace(preferences: Map<String, *>): PrayerPlace? {
        val city = preferences["flutter.selected_city"]
        val province = preferences["flutter.selected_province"]
        val district = preferences["flutter.selected_district"]
        if (city != null && city !is String || province != null && province !is String ||
            district != null && district !is String) return null
        if (province == null) return if (district == null) (city as? String)?.let(PrayerPlace::parse) else null
        val provinceName = province as String
        if ('/' in provinceName || (district is String && '/' in district)) return null
        val composite = if (district == null) provinceName else "$provinceName / $district"
        if (city != null && city != composite) return null
        return PrayerPlace.parse(composite)
    }

    fun resolve(place: PrayerPlace, stored: String?, catalog: () -> List<String>): PrayerCoordinates? {
        PrayerCoordinates.parse(stored)?.let { return it }
        val lines = catalog()
        if (lines.firstOrNull() != header) return null
        val target = key(place)
        val record = lines.asSequence().drop(1).map { it.split('\t') }
            .filter { PrayerPlace.parse(it.first())?.let(::key) == target }.take(2).toList().singleOrNull()
            ?: return null
        if (record.size != 4 || record[3] !in listOf("legacy", "geonames")) return null
        return PrayerCoordinates.parse("${record[1]},${record[2]}")
    }
}
