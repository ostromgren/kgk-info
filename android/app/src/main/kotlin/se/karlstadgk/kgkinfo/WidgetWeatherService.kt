package se.karlstadgk.kgkinfo

import android.content.Context
import android.util.Log
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

internal class RetryableHttpException(val statusCode: Int) :
    IOException("MET Norway responded with HTTP $statusCode.")

internal fun isRetryableHttpStatus(statusCode: Int): Boolean =
    statusCode == 408 || statusCode == 429 || statusCode in 500..504

internal fun <T> executeWithRetry(
    maxAttempts: Int = 3,
    backoffMillis: LongArray = longArrayOf(300L, 700L),
    deadlineMillis: Long = Long.MAX_VALUE,
    clock: () -> Long = System::currentTimeMillis,
    sleep: (Long) -> Unit = Thread::sleep,
    onRetry: (attempt: Int, error: Exception, delayMillis: Long) -> Unit = { _, _, _ -> },
    action: () -> T,
): T {
    var lastError: Exception? = null
    for (attempt in 1..maxAttempts.coerceAtLeast(1)) {
        try {
            return action()
        } catch (error: Exception) {
            val retryable = error is IOException
            if (!retryable || attempt >= maxAttempts || Thread.currentThread().isInterrupted) {
                throw error
            }
            val delay = backoffMillis.getOrElse(attempt - 1) {
                backoffMillis.lastOrNull() ?: 0L
            }
            if (clock() + delay >= deadlineMillis) {
                throw error
            }
            lastError = error
            onRetry(attempt, error, delay)
            if (delay > 0L) {
                try {
                    sleep(delay)
                } catch (interrupted: InterruptedException) {
                    Thread.currentThread().interrupt()
                    throw interrupted
                }
            }
        }
    }
    throw checkNotNull(lastError)
}

internal class WidgetWeatherService(context: Context) {
    private val preferences = context.getSharedPreferences(
        WIDGET_DATA_PREFERENCES,
        Context.MODE_PRIVATE,
    )

    fun todayDate(): String = SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply {
        timeZone = TimeZone.getDefault()
    }.format(Date())

    fun downloadForecast(coordinates: WeatherCoordinates): List<WeatherSample> =
        WidgetWeatherParser.parseSamples(downloadJson("forecast", forecastUrl(coordinates)))

    fun downloadSunset(localDate: String, coordinates: WeatherCoordinates): String? {
        val offsetMinutes = TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 60_000
        val sign = if (offsetMinutes >= 0) "+" else "-"
        val absoluteMinutes = kotlin.math.abs(offsetMinutes)
        val offset = String.format(
            Locale.ROOT,
            "%s%02d:%02d",
            sign,
            absoluteMinutes / 60,
            absoluteMinutes % 60,
        )
        val encodedOffset = URLEncoder.encode(offset, StandardCharsets.UTF_8.name())
        val lat = "%.4f".format(Locale.ROOT, coordinates.latitude)
        val lon = "%.4f".format(Locale.ROOT, coordinates.longitude)
        val url =
            "https://api.met.no/weatherapi/sunrise/3.0/sun" +
                "?lat=$lat&lon=$lon" +
                "&date=$localDate&offset=$encodedOffset"
        val response = JSONObject(downloadJson("sunrise", url))
        val time = response.optJSONObject("properties")
            ?.optJSONObject("sunset")
            ?.opt("time") as? String
        return time?.substringAfter('T')?.take(5)?.takeIf(String::isNotBlank)
    }

    private fun forecastUrl(coordinates: WeatherCoordinates): String {
        val lat = "%.4f".format(Locale.ROOT, coordinates.latitude)
        val lon = "%.4f".format(Locale.ROOT, coordinates.longitude)
        return "https://api.met.no/weatherapi/locationforecast/2.0/complete" +
            "?lat=$lat&lon=$lon"
    }

    private fun downloadJson(cacheKey: String, url: String): String {
        val now = System.currentTimeMillis()
        val cachedUrl = preferences.getString("${cacheKey}_url", null)
        val cachedBody = preferences.getString("${cacheKey}_body", null)
            .takeIf { cachedUrl == url }
        val cachedExpiry = preferences.getLong("${cacheKey}_expires", 0L)
        if (cachedBody != null && now < cachedExpiry) return cachedBody

        val deadline = now + MAX_DOWNLOAD_BUDGET_MILLIS
        return executeWithRetry(
            maxAttempts = MAX_ATTEMPTS,
            backoffMillis = RETRY_BACKOFF_MILLIS,
            deadlineMillis = deadline,
            onRetry = { attempt, error, delayMillis ->
                Log.w(
                    TAG,
                    "MET Norway $cacheKey request failed (attempt $attempt); retrying in ${delayMillis}ms.",
                    error,
                )
            },
        ) {
            val connection = URL(url).openConnection() as HttpURLConnection
            try {
                connection.connectTimeout = CONNECT_TIMEOUT_MILLIS
                connection.readTimeout = READ_TIMEOUT_MILLIS
                connection.requestMethod = "GET"
                connection.setRequestProperty("User-Agent", USER_AGENT)
                connection.setRequestProperty("Accept", "application/json")
                if (cachedBody != null) {
                    preferences.getString("${cacheKey}_last_modified", null)?.let {
                        connection.setRequestProperty("If-Modified-Since", it)
                    }
                    preferences.getString("${cacheKey}_etag", null)?.let {
                        connection.setRequestProperty("If-None-Match", it)
                    }
                }

                val responseCode = connection.responseCode
                if (responseCode == HttpURLConnection.HTTP_NOT_MODIFIED) {
                    if (cachedBody == null) {
                        throw IllegalStateException("MET Norway returned 304 without a cached response.")
                    }
                    saveCacheHeaders(cacheKey, url, cachedBody, connection, System.currentTimeMillis())
                    return@executeWithRetry cachedBody
                }
                if (responseCode != HttpURLConnection.HTTP_OK && responseCode != HTTP_NON_AUTHORITATIVE) {
                    if (isRetryableHttpStatus(responseCode)) {
                        throw RetryableHttpException(responseCode)
                    }
                    throw IllegalStateException("MET Norway responded with HTTP $responseCode.")
                }
                if (responseCode == HTTP_NON_AUTHORITATIVE) {
                    Log.w(TAG, "MET Norway marked its response as deprecated.")
                }
                val body = connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                saveCacheHeaders(cacheKey, url, body, connection, System.currentTimeMillis())
                body
            } finally {
                connection.disconnect()
            }
        }
    }

    private fun saveCacheHeaders(
        cacheKey: String,
        url: String,
        body: String,
        connection: HttpURLConnection,
        now: Long,
    ) {
        val expiry = connection.getHeaderFieldDate("Expires", now + MIN_CACHE_MILLIS)
            .coerceAtLeast(now + MIN_CACHE_MILLIS)
        val editor = preferences.edit()
            .putString("${cacheKey}_url", url)
            .putString("${cacheKey}_body", body)
            .putLong("${cacheKey}_expires", expiry)
        val lastModified = connection.getHeaderField("Last-Modified")
        val etag = connection.getHeaderField("ETag")
        if (lastModified == null) {
            editor.remove("${cacheKey}_last_modified")
        } else {
            editor.putString("${cacheKey}_last_modified", lastModified)
        }
        if (etag == null) {
            editor.remove("${cacheKey}_etag")
        } else {
            editor.putString("${cacheKey}_etag", etag)
        }
        if (!editor.commit()) {
            throw IllegalStateException("Could not cache the MET Norway response.")
        }
    }

    private companion object {
        private const val TAG = "KarlstadGolfWeather"
        private const val USER_AGENT =
            "KGKInfo/1.0 github.com/ostromgren/kgk-info"
        private const val CONNECT_TIMEOUT_MILLIS = 4_000
        private const val READ_TIMEOUT_MILLIS = 5_000
        private const val MAX_DOWNLOAD_BUDGET_MILLIS = 8_500L
        private const val MAX_ATTEMPTS = 3
        private val RETRY_BACKOFF_MILLIS = longArrayOf(300L, 700L)
        private const val MIN_CACHE_MILLIS = 60 * 60 * 1000L
        private const val HTTP_NON_AUTHORITATIVE = 203
    }
}
