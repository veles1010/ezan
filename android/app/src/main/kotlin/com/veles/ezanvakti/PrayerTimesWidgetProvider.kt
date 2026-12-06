package com.veles.ezanvakti

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import java.time.Instant
import java.time.ZoneId
import org.json.JSONObject

class PrayerTimesWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val now = Instant.now()
        val state = resolveWidgetState(widgetData, now)
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.prayer_times_widget).apply {
                setTextViewText(R.id.widget_city_name, state.cityName)
                setTextViewText(
                    R.id.widget_next_prayer_line,
                    "${state.nextPrayerName} ${state.nextPrayerTime}"
                )
            }

            appWidgetManager.updateAppWidget(widgetId, views)
        }
        WidgetDayRefresh.schedule(context, now)
    }

    private fun resolveWidgetState(widgetData: SharedPreferences, now: Instant): WidgetState {
        val today = now.atZone(PRAYER_ZONE).toLocalDate()
        val payload = try {
            JSONObject(widgetData.getString(PRAYER_SCHEDULE_KEY, null) ?: "")
        } catch (_: org.json.JSONException) {
            return WidgetState(DEFAULT_CITY_NAME, "--", "--:--")
        }
        val city = payload.optString("city", DEFAULT_CITY_NAME)
            .takeUnless { it.isBlank() || it == "null" } ?: DEFAULT_CITY_NAME
        val entries = payload.optJSONArray("entries")
        if (payload.optString("zone") != PRAYER_ZONE.id || entries == null) {
            return WidgetState(city, "--", "--:--")
        }

        val hasToday = (0 until entries.length()).any { entries.optJSONObject(it)?.optString("day") == today.toString() }
        val next = (0 until entries.length()).mapNotNull { index ->
            val entry = entries.optJSONObject(index) ?: return@mapNotNull null
            val name = entry.optString("name")
            val time = entry.optString("time")
            val instant = Instant.ofEpochMilli(entry.optLong("epoch", 0L))
            val local = instant.atZone(PRAYER_ZONE)
            if (name.isBlank() ||
                !instant.isAfter(now) ||
                (local.toLocalDate() != today && !(hasToday && local.toLocalDate() == today.plusDays(1))) ||
                entry.optString("day") != local.toLocalDate().toString() ||
                time != local.toLocalTime().withSecond(0).withNano(0).toString()
            ) return@mapNotNull null
            PrayerEntry(name, time, instant)
        }.minByOrNull { it.instant }
        return if (next == null) WidgetState(city, "--", "--:--")
            else WidgetState(city, next.name, next.time)
    }

    override fun onDisabled(context: Context) {
        WidgetDayRefresh.cancel(context)
        super.onDisabled(context)
    }

    companion object {
        private val PRAYER_ZONE = ZoneId.of("Europe/Istanbul")
        private const val PRAYER_SCHEDULE_KEY = "widget_verified_prayer_schedule_v2"
        private const val DEFAULT_CITY_NAME = "Ezan Zamanı"
    }
}

private data class WidgetState(
    val cityName: String,
    val nextPrayerName: String,
    val nextPrayerTime: String
)

private data class PrayerEntry(val name: String, val time: String, val instant: Instant)