package com.veles.ezanvakti

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.net.URL
import java.time.LocalDate
import java.time.YearMonth
import java.util.concurrent.Executors
import java.util.concurrent.Future
import javax.net.ssl.HttpsURLConnection

class PrayerRefreshJob : JobService() {
    private val handler = Handler(Looper.getMainLooper())
    private val running = mutableMapOf<Int, Pair<JobParameters, Future<*>>>()

    override fun onStartJob(params: JobParameters): Boolean {
        val task = executor.submit {
            val retry = runCatching { refresh() }.onFailure {
                Log.w(TAG, "Prayer horizon refresh could not complete", it)
            }.getOrDefault(true)
            handler.post {
                if (running[params.jobId]?.first === params) {
                    running.remove(params.jobId)
                    val applied = runCatching { AndroidPrayerAlarms.reconcile(this) }.isSuccess
                    jobFinished(params, retry || !applied)
                }
            }
        }
        running[params.jobId] = params to task
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        if (running[params.jobId]?.first === params) {
            running.remove(params.jobId)?.second?.cancel(true)
        }
        return true
    }

    private fun refresh(): Boolean {
        val place = AndroidPrayerAlarms.place(this) ?: return false
        val coordinates = AndroidPrayerAlarms.coordinatesForRefresh(this, place) ?: return false
        val lat = coordinates.latitude.toString()
        val lon = coordinates.longitude.toString()
        val cache = AndroidPrayerAlarms.cache(this)
        val today = LocalDate.now(VerifiedPrayerDay.zone)
        val days = (0L until PrayerAlarmPlan.DAYS.toLong()).map(today::plusDays)
        val missing = days.filter { cache.get(place, it) == null }
        val fullFutureDays = days.drop(1).takeWhile { cache.get(place, it) != null }.size
        if (missing.isNotEmpty() && (fullFutureDays <= 2 || missing.first() == today)) {
            for ((month, dates) in missing.groupBy(YearMonth::from)) {
                if (Thread.currentThread().isInterrupted || AndroidPrayerAlarms.place(this) != place) return false
                val response = request("/calendar/${month.year}/${month.monthValue}", lat, lon)
                if (Thread.currentThread().isInterrupted || AndroidPrayerAlarms.place(this) != place) return false
                if (response != null) cache.importCalendar(place, dates.toSet(), response)
                for (date in dates.filter { cache.get(place, it) == null }) {
                    if (Thread.currentThread().isInterrupted || AndroidPrayerAlarms.place(this) != place) return false
                    val fallback = request("/timings/${date.format(VerifiedPrayerDay.dateFormat)}", lat, lon)
                    if (Thread.currentThread().isInterrupted || AndroidPrayerAlarms.place(this) != place) return false
                    if (fallback == null || !cache.put(place, date, fallback)) break
                }
            }
        }
        val remaining = days.count { cache.get(place, it) != null }
        Log.i(TAG, "Prayer horizon refreshed: available=$remaining/${PrayerAlarmPlan.DAYS}")
        return remaining < 3
    }

    private fun request(path: String, latitude: String, longitude: String): String? = runCatching {
        val url = URL("https://api.aladhan.com/v1$path?latitude=$latitude&longitude=$longitude&method=13&timezonestring=Europe%2FIstanbul")
        val connection = url.openConnection() as HttpsURLConnection
        try {
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 8000
            connection.readTimeout = 8000
            if (connection.responseCode != 200) return null
            connection.inputStream.bufferedReader().use { reader ->
                val buffer = CharArray(4096)
                val body = StringBuilder()
                while (body.length <= 512 * 1024) {
                    val count = reader.read(buffer)
                    if (count < 0) return body.toString()
                    body.append(buffer, 0, count)
                }
                null
            }
        } finally {
            connection.disconnect()
        }
    }.getOrNull()

    companion object {
        private const val TAG = "PrayerRefreshJob"
        private const val PERIODIC = 49_001
        private const val INITIAL = 49_002
        private val executor = Executors.newSingleThreadExecutor()

        fun ensure(context: Context, initial: Boolean = false) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            val component = ComponentName(context, PrayerRefreshJob::class.java)
            fun builder(id: Int) = JobInfo.Builder(id, component)
                .setPersisted(true)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setBackoffCriteria(30 * 60_000L, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
            if (scheduler.getPendingJob(PERIODIC) == null) {
                scheduler.schedule(builder(PERIODIC).setPeriodic(12 * 3600_000L, 2 * 3600_000L).build())
            }
            if (initial && scheduler.getPendingJob(INITIAL) == null) {
                scheduler.schedule(builder(INITIAL).build())
            }
        }
    }
}
