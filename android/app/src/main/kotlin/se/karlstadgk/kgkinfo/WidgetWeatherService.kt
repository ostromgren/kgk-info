package se.karlstadgk.kgkinfo

import android.content.Context
import android.util.Log
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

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

    fun downloadSunset(localDate: String, coordinates: WeatherCoordinates): String {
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
        val url =
            "https://api.met.no/weatherapi/sunrise/3.0/sun" +
                "?lat=${coordinates.latitude}&lon=${coordinates.longitude}" +
                "&date=$localDate&offset=$encodedOffset"
        val response = JSONObject(downloadJson("sunrise", url))
        val time = response.optJSONObject("properties")
            ?.optJSONObject("sunset")
            ?.opt("time") as? String
        return time?.substringAfter('T')?.take(5) ?: "–"
    }

    private fun forecastUrl(coordinates: WeatherCoordinates): String =
        "https://api.met.no/weatherapi/locationforecast/2.0/complete" +
            "?lat=${coordinates.latitude}&lon=${coordinates.longitude}"

    private fun downloadJson(cacheKey: String, url: String): String {
        val now = System.currentTimeMillis()
        val cachedUrl = preferences.getString("${cacheKey}_url", null)
        val cachedBody = preferences.getString("${cacheKey}_body", null)
            .takeIf { cachedUrl == url }
        val cachedExpiry = preferences.getLong("${cacheKey}_expires", 0L)
        if (cachedBody != null && now < cachedExpiry) return cachedBody

        val connection = URL(url).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = REQUEST_TIMEOUT_MILLIS
            connection.readTimeout = REQUEST_TIMEOUT_MILLIS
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
                saveCacheHeaders(cacheKey, url, cachedBody, connection, now)
                return cachedBody
            }
            if (responseCode != HttpURLConnection.HTTP_OK && responseCode != HTTP_NON_AUTHORITATIVE) {
                throw IllegalStateException("MET Norway responded with HTTP $responseCode.")
            }
            if (responseCode == HTTP_NON_AUTHORITATIVE) {
                Log.w(TAG, "MET Norway marked its response as deprecated.")
            }
            val body = connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            saveCacheHeaders(cacheKey, url, body, connection, now)
            return body
        } finally {
            connection.disconnect()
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
        private const val REQUEST_TIMEOUT_MILLIS = 8_000
        private const val MIN_CACHE_MILLIS = 60 * 60 * 1000L
        private const val HTTP_NON_AUTHORITATIVE = 203
    }
}
