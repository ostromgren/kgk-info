package se.karlstadgk.kgkinfo

import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.roundToInt

internal data class WeatherSample(
    val timeMillis: Long,
    val airTemperatureC: Double,
    val symbolCode: String?,
    val windSpeedMps: Double? = null,
    val windGustMps: Double? = null,
    val precipitationMm: Double? = null,
)

internal data class WeatherPeriod(
    val label: String,
    val averageTemperatureC: Int?,
    val condition: WeatherCondition,
    val averageWindSpeedMps: Double? = null,
    val averageWindGustMps: Double? = null,
    val totalPrecipitationMm: Double? = null,
)

internal enum class WeatherCondition(
    val icon: String,
    val severity: Int,
    val appIcon: Int,
) {
    UNKNOWN("–", 0, R.drawable.ic_weather_unknown),
    CLEAR_DAY("☀️", 1, R.drawable.ic_weather_clear),
    CLEAR_NIGHT("🌙", 1, R.drawable.ic_weather_clear_night),
    PARTLY_CLOUDY("🌤️", 2, R.drawable.ic_weather_partly_cloudy),
    CLOUDY("☁️", 3, R.drawable.ic_weather_cloudy),
    FOG("🌫️", 4, R.drawable.ic_weather_fog),
    RAIN("🌧️", 5, R.drawable.ic_weather_rain),
    SLEET("🌨️", 6, R.drawable.ic_weather_sleet),
    SNOW("❄️", 7, R.drawable.ic_weather_snow),
    THUNDER("⛈️", 8, R.drawable.ic_weather_thunder),
}

internal object WidgetWeatherParser {
    val intervalLabels = listOf("06–10", "10–14", "14–18", "18–22", "22–02", "02–06")

    fun parseForecast(
        responseBody: String,
        nowMillis: Long = System.currentTimeMillis(),
    ): List<WeatherPeriod> = summarize(parseSamples(responseBody), nowMillis)

    fun parseSamples(responseBody: String): List<WeatherSample> {
        val timeseries = JSONObject(responseBody)
            .getJSONObject("properties")
            .getJSONArray("timeseries")
        val samples = buildList {
            for (index in 0 until timeseries.length()) {
                val entry = timeseries.getJSONObject(index)
                val data = entry.getJSONObject("data")
                val details = data.optJSONObject("instant")?.optJSONObject("details")
                val temperature = details?.opt("air_temperature") as? Number ?: continue
                val symbolCode = symbolCode(data)
                val windSpeed = details.opt("wind_speed") as? Number
                val windGust = details.opt("wind_speed_of_gust") as? Number
                val precipitation = data.optJSONObject("next_1_hours")
                    ?.optJSONObject("details")
                    ?.opt("precipitation_amount") as? Number
                add(
                    WeatherSample(
                        timeMillis = parseTimestamp(entry.getString("time")),
                        airTemperatureC = temperature.toDouble(),
                        symbolCode = symbolCode,
                        windSpeedMps = windSpeed?.toDouble(),
                        windGustMps = windGust?.toDouble(),
                        precipitationMm = precipitation?.toDouble(),
                    ),
                )
            }
        }
        return samples
    }

    fun samplesForDate(samples: List<WeatherSample>, localDate: String): List<WeatherSample> {
        val dateFormatter = SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply {
            timeZone = TimeZone.getDefault()
        }
        return samples.filter { sample ->
            dateFormatter.format(Date(sample.timeMillis)) == localDate
        }
    }

    fun mergeSamples(
        previousSamples: List<WeatherSample>,
        downloadedSamples: List<WeatherSample>,
        localDate: String,
    ): List<WeatherSample> = samplesForDate(previousSamples + downloadedSamples, localDate)
        .associateBy(WeatherSample::timeMillis)
        .values
        .sortedBy(WeatherSample::timeMillis)

    fun mergeSamplesForDate(
        previousSamples: List<WeatherSample>,
        downloadedSamples: List<WeatherSample>,
        previousDate: String?,
        localDate: String,
    ): List<WeatherSample> = mergeSamples(
        previousSamples = previousSamples.takeIf { previousDate == localDate }.orEmpty(),
        downloadedSamples = downloadedSamples,
        localDate = localDate,
    )

    fun mergeSamplesForUpcomingWindows(
        previousSamples: List<WeatherSample>,
        downloadedSamples: List<WeatherSample>,
        nowMillis: Long,
    ): List<WeatherSample> {
        val windows = forecastWindows(nowMillis)
        val start = windows.first().startsAtMillis
        val end = windows.last().endsAtMillis
        return (previousSamples + downloadedSamples)
            .filter { it.timeMillis >= start && it.timeMillis < end }
            .associateBy(WeatherSample::timeMillis)
            .values
            .sortedBy(WeatherSample::timeMillis)
    }

    fun encodeSamples(samples: List<WeatherSample>): String = JSONArray().apply {
        samples.forEach { sample ->
            put(
                JSONObject()
                    .put("time", sample.timeMillis)
                    .put("temperature", sample.airTemperatureC)
                    .put("symbol", sample.symbolCode ?: JSONObject.NULL)
                    .put("windSpeed", sample.windSpeedMps ?: JSONObject.NULL)
                    .put("windGust", sample.windGustMps ?: JSONObject.NULL)
                    .put("precipitation", sample.precipitationMm ?: JSONObject.NULL),
            )
        }
    }.toString()

    fun decodeSamples(encoded: String): List<WeatherSample> {
        val samples = JSONArray(encoded)
        return buildList {
            for (index in 0 until samples.length()) {
                val sample = samples.getJSONObject(index)
                add(
                    WeatherSample(
                        timeMillis = sample.getLong("time"),
                        airTemperatureC = sample.getDouble("temperature"),
                        symbolCode = if (sample.isNull("symbol")) {
                            null
                        } else {
                            sample.getString("symbol")
                        },
                        windSpeedMps = (sample.opt("windSpeed") as? Number)?.toDouble(),
                        windGustMps = (sample.opt("windGust") as? Number)?.toDouble(),
                        precipitationMm = (sample.opt("precipitation") as? Number)?.toDouble(),
                    ),
                )
            }
        }
    }

    fun summarize(samples: List<WeatherSample>, nowMillis: Long): List<WeatherPeriod> =
        forecastWindows(nowMillis).map { window ->
            val periodSamples = samples.filter { sample ->
                sample.timeMillis >= window.startsAtMillis &&
                    sample.timeMillis < window.endsAtMillis
            }
            val average = periodSamples
                .map(WeatherSample::airTemperatureC)
                .average()
                .takeIf(Double::isFinite)
                ?.roundToInt()
            val condition = periodSamples
                .map { conditionForCode(it.symbolCode) }
                .groupingBy { it }
                .eachCount()
                .entries
                .maxWithOrNull(
                    compareBy<Map.Entry<WeatherCondition, Int>> { it.value }
                        .thenBy { it.key.severity },
                )
                ?.key ?: WeatherCondition.UNKNOWN
            val averageWindSpeed = periodSamples.mapNotNull(WeatherSample::windSpeedMps)
                .average()
                .takeIf(Double::isFinite)
                ?.let { (it * 10).roundToInt() / 10.0 }
            val averageWindGust = periodSamples.mapNotNull(WeatherSample::windGustMps)
                .average()
                .takeIf(Double::isFinite)
                ?.let { (it * 10).roundToInt() / 10.0 }
            val totalPrecipitation = periodSamples.mapNotNull(WeatherSample::precipitationMm)
                .takeIf(List<Double>::isNotEmpty)
                ?.sum()
                ?.let { (it * 10).roundToInt() / 10.0 }
            WeatherPeriod(
                label = window.label,
                averageTemperatureC = average,
                condition = condition,
                averageWindSpeedMps = averageWindSpeed,
                averageWindGustMps = averageWindGust,
                totalPrecipitationMm = totalPrecipitation,
            )
        }

    private fun forecastWindows(nowMillis: Long): List<ForecastWindow> {
        val now = Calendar.getInstance().apply { timeInMillis = nowMillis }
        val hour = now.get(Calendar.HOUR_OF_DAY)
        var logicalStartHour = when {
            hour < 2 -> 22
            hour < 6 -> 2
            hour < 10 -> 6
            hour < 14 -> 10
            hour < 18 -> 14
            hour < 22 -> 18
            else -> 22
        }
        val start = now.clone() as Calendar
        start.set(Calendar.HOUR_OF_DAY, logicalStartHour)
        start.set(Calendar.MINUTE, 0)
        start.set(Calendar.SECOND, 0)
        start.set(Calendar.MILLISECOND, 0)
        if (hour < 2) start.add(Calendar.DAY_OF_YEAR, -1)

        val windows = mutableListOf<ForecastWindow>()
        var cursor = start
        repeat(4) {
            val next = cursor.clone() as Calendar
            advanceInterval(next)
            val endHour = (logicalStartHour + 4) % 24
            windows += ForecastWindow(
                startsAtMillis = cursor.timeInMillis,
                endsAtMillis = next.timeInMillis,
                label = "%02d–%02d".format(Locale.ROOT, logicalStartHour, endHour),
            )
            cursor = next
            logicalStartHour = endHour
        }
        return windows
    }

    private fun advanceInterval(calendar: Calendar) {
        val nextHour = calendar.get(Calendar.HOUR_OF_DAY) + 4
        if (nextHour >= 24) calendar.add(Calendar.DAY_OF_YEAR, 1)
        calendar.set(Calendar.HOUR_OF_DAY, nextHour % 24)
        calendar.set(Calendar.MINUTE, 0)
        calendar.set(Calendar.SECOND, 0)
        calendar.set(Calendar.MILLISECOND, 0)
    }

    private data class ForecastWindow(
        val startsAtMillis: Long,
        val endsAtMillis: Long,
        val label: String,
    )

    internal fun conditionForCode(symbolCode: String?): WeatherCondition {
        val code = symbolCode?.lowercase(Locale.ROOT) ?: return WeatherCondition.UNKNOWN
        return when {
            code == "unknown" -> WeatherCondition.UNKNOWN
            "thunder" in code -> WeatherCondition.THUNDER
            "snow" in code -> WeatherCondition.SNOW
            "sleet" in code -> WeatherCondition.SLEET
            "rain" in code -> WeatherCondition.RAIN
            "fog" in code -> WeatherCondition.FOG
            "partlycloudy" in code -> WeatherCondition.PARTLY_CLOUDY
            "cloudy" in code -> WeatherCondition.CLOUDY
            "clearsky" in code && "night" in code -> WeatherCondition.CLEAR_NIGHT
            "clearsky" in code -> WeatherCondition.CLEAR_DAY
            "fair" in code -> WeatherCondition.PARTLY_CLOUDY
            else -> WeatherCondition.UNKNOWN
        }
    }

    private fun symbolCode(data: JSONObject): String? {
        listOf("next_1_hours", "next_6_hours", "next_12_hours").forEach { period ->
            val value = data.optJSONObject(period)
                ?.optJSONObject("summary")
                ?.opt("symbol_code") as? String
            if (!value.isNullOrBlank()) return value
        }
        return null
    }

    private fun parseTimestamp(value: String): Long {
        val withoutFraction = value.replace(
            Regex("\\.\\d+(?=(Z|[+-]\\d{2}:?\\d{2})$)"),
            "",
        )
        val normalized = when {
            withoutFraction.endsWith("Z") -> withoutFraction.dropLast(1) + "+0000"
            else -> withoutFraction.replace(Regex("([+-]\\d{2}):(\\d{2})$"), "$1$2")
        }
        val formatter = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ssZ", Locale.US).apply {
            isLenient = false
            timeZone = TimeZone.getTimeZone("UTC")
        }
        return formatter.parse(normalized)?.time
            ?: throw IllegalArgumentException("Invalid forecast timestamp: $value")
    }
}
