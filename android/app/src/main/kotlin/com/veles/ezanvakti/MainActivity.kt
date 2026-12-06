package com.veles.ezanvakti

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ezan_vakti/android_prayer_alarms")
            .setMethodCallHandler { call, result ->
                if (call.method == "storedPrayerCoordinates") {
                    val city = call.argument<Any>("city") as? String
                    result.success(AndroidPrayerAlarms.storedCoordinatesForSelectedPlace(this, city))
                    return@setMethodCallHandler
                }
                if (call.method != "reconcile") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val place = AndroidPrayerAlarms.place(this)
                    val city = call.argument<String>("city")
                    val latitude = call.argument<Double>("latitude")
                    val longitude = call.argument<Double>("longitude")
                    val needsCoordinates = place != null && AndroidPrayerAlarms.coordinates(this, place) == null
                    if (place != null && city == place.displayName && latitude != null && longitude != null) {
                        AndroidPrayerAlarms.saveCoordinates(this, place, latitude, longitude)
                    }
                    val plan = AndroidPrayerAlarms.reconcile(this)
                    val missing = needsCoordinates && place != null && AndroidPrayerAlarms.coordinates(this, place) == null
                    PrayerRefreshJob.ensure(this, initial = !missing && (needsCoordinates || call.argument<Boolean>("refresh") == true))
                    result.success(plan + ("needsCoordinates" to missing))
                } catch (error: Exception) {
                    result.error("prayer_alarm_reconcile", error.javaClass.simpleName, null)
                }
            }
    }
}
