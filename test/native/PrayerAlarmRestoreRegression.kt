package com.veles.ezanvakti

import java.time.Instant
import org.json.JSONArray
import org.json.JSONObject

/** Run with the cached Kotlin and org.json classpath on the JVM. */
fun main() {
    val now = Instant.parse("2026-12-04T15:55:00Z")
    val prefix = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu!"
    val key = "flutter.prayer.aladhan.v1.Europe-Istanbul.13.İstanbul.04-12-2026"
    val payload = """{"data":{"date":{"gregorian":{"date":"04-12-2026"}},
        "meta":{"timezone":"Europe/Istanbul","method":{"id":13}},
        "timings":{"Fajr":"06:34","Sunrise":"08:05","Dhuhr":"12:59",
        "Asr":"15:22","Maghrib":"17:43","Isha":"19:09"}}}"""
    val prefs = mapOf(
        "flutter.selected_city" to "İstanbul",
        "flutter.selected_province" to "İstanbul",
        key to payload,
    )
    fun preference(reminder: Boolean, atTime: Boolean) =
        prefs + ("flutter.notification_yatsi_setting" to (prefix + """["$reminder","$atTime","10"]"""))

    fun alarm(atTime: Boolean = false) = JSONObject()
        .put("id", if (atTime) 300011 else 300010)
        .put("channelId", "prayer_reminders")
        .put("scheduleMode", "exactAllowWhileIdle")
        .put("timeZoneName", "Europe/Istanbul")
        .put("scheduledDateTime", if (atTime) "2026-12-04T19:09:00" else "2026-12-04T18:59:00")
        .put("title", if (atTime) "Yatsı vakti" else "Yatsı vakti yaklaşıyor")
        .put("body", if (atTime) "İstanbul · 19:09" else "İstanbul için 19:09 vaktine 10 dakika kaldı.")

    fun reconcile(
        records: JSONArray,
        preferences: Map<String, *> = prefs,
        exactAllowed: Boolean = true,
    ) = LegacyPrayerAlarmVerifier.reconcile(
        records, now, LegacyPrayerAlarmVerifier(preferences, now) { error("Unexpected serialization") },
        exactAllowed,
    )

    var passed = 0
    fun scenario(name: String, assertion: () -> Boolean) {
        check(assertion()) { name }
        println("PASS $name")
        passed++
    }

    val reminder = alarm()
    val pair = JSONArray().put(reminder).put(alarm(atTime = true))
    val verified = "verified_istanbul_prayer_v3"
    scenario("legacy future record is promoted for plugin restore") {
        reconcile(pair).getJSONObject(0).optString("payload") == verified
    }
    scenario("verified future record remains usable when cache is unavailable") {
        val marked = alarm().put("payload", verified)
        reconcile(JSONArray().put(marked), emptyMap<String, Any>()).getJSONObject(0)
            .getString("scheduledDateTime") == "2026-12-04T18:59:00"
    }
    scenario("past record is rejected even with the marker") {
        reconcile(JSONArray().put(alarm().put("payload", verified)
            .put("scheduledDateTime", "2026-12-04T18:55:00"))).length() == 0
    }
    scenario("wrong cache date is rejected") {
        reconcile(pair, prefs + (key to payload.replace("04-12-2026", "03-12-2026"))).length() == 0
    }
    scenario("other district cache is not accepted") {
        reconcile(pair, prefs + ("flutter.selected_district" to "Kadıköy")).length() == 0
    }
    scenario("wrong city in queue body is not accepted") {
        reconcile(JSONArray().put(alarm().put("body", "Aksu için 19:09 vaktine 10 dakika kaldı."))).length() == 0
    }
    scenario("wrong calculation method is rejected") {
        reconcile(pair, prefs + (key to payload.replace(":13", ":14"))).length() == 0
    }
    scenario("wrong cache or alarm timezone is rejected") {
        reconcile(pair, prefs + (key to payload.replace("Europe/Istanbul", "UTC"))).length() == 0 &&
            reconcile(JSONArray().put(alarm().put("timeZoneName", "UTC"))).length() == 0
    }
    scenario("at-time only") {
        reconcile(pair, preference(false, true)).getJSONObject(0).getInt("id") == 300011 &&
            reconcile(pair, preference(false, true)).length() == 1
    }
    scenario("reminder only") { reconcile(pair, preference(true, false)).length() == 1 }
    scenario("both types on") { reconcile(pair, preference(true, true)).length() == 2 }
    scenario("both types off") { reconcile(pair, preference(false, false)).length() == 0 }
    scenario("preferences and input queue are never modified") {
        val settings = preference(true, true)
        val snapshot = pair.toString()
        reconcile(pair, settings)
        pair.toString() == snapshot && settings["flutter.notification_yatsi_setting"] ==
            prefix + """["true","true","10"]"""
    }
    scenario("second receiver pass has only one record per identity") {
        val duplicate = alarm().put("id", 100010)
        val first = reconcile(JSONArray().put(reminder).put(reminder).put(duplicate))
        val second = reconcile(first)
        first.length() == 1 && second.length() == 1 && second.getJSONObject(0).getInt("id") == 300010
    }
    scenario("without exact access the plugin uses its inexact mode") {
        reconcile(pair, exactAllowed = false).getJSONObject(0)
            .getString("scheduleMode") == "inexactAllowWhileIdle"
    }
    scenario("missing or invalid verified cache is not replaced with sample data") {
        reconcile(pair, prefs - key).length() == 0 &&
            reconcile(pair, prefs + (key to payload.replace("19:09", "99:09"))).length() == 0
    }
    scenario("an already queued next-day alarm needs its own cache entry") {
        val tomorrow = alarm().put("scheduledDateTime", "2026-12-05T18:59:00")
        val nextPrefs = prefs + (
            key.replace("04-12-2026", "05-12-2026") to payload.replace("04-12-2026", "05-12-2026")
        )
        reconcile(JSONArray().put(tomorrow), prefs).length() == 0 &&
            reconcile(JSONArray().put(tomorrow), nextPrefs).length() == 1 &&
            reconcile(JSONArray(), nextPrefs).length() == 0
    }
    scenario("unrelated plugin records keep their identity and contents") {
        val unrelated = JSONObject().put("id", 900001).put("title", "Test")
        reconcile(JSONArray().put(unrelated)).getJSONObject(0).toString() == unrelated.toString()
    }
    println("$passed scenarios passed")
}
