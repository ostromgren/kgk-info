package se.karlstadgk.kgkinfo

import java.io.IOException
import java.util.Calendar
import java.util.TimeZone
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WidgetWeatherParserTest {
    @Test
    fun syncsClubInformationAtSevenAndNineOnly() {
        assertTrue(shouldSyncGolfAtHour(7))
        assertTrue(shouldSyncGolfAtHour(9))
        assertFalse(shouldSyncGolfAtHour(0))
        assertFalse(shouldSyncGolfAtHour(6))
        assertFalse(shouldSyncGolfAtHour(8))
        assertFalse(shouldSyncGolfAtHour(10))
        assertFalse(shouldSyncGolfAtHour(23))
    }

    @Test
    fun averagesTemperaturesAndSelectsTheMostFrequentConditionPerInterval() {
        val periods = WidgetWeatherParser.summarize(
            listOf(
                sample(6, 4.0, "clearsky_day"),
                sample(7, 4.0, "rain"),
                sample(8, 2.0, "clearsky_day"),
                sample(9, 2.0, "rain"),
                sample(10, 1.5, "snow"),
                sample(18, -3.0, "clearsky_night"),
                sample(22, 8.0, "heavyrain"),
                sample(6, 30.0, "heavyrain", dayOfMonth = 19),
            ),
            nowMillis = time(6),
        )

        assertEquals(
            listOf("06–10", "10–14", "14–18", "18–22"),
            periods.map { it.label },
        )
        assertEquals(3, periods[0].averageTemperatureC)
        assertEquals(WeatherCondition.RAIN, periods[0].condition)
        assertEquals(2, periods[1].averageTemperatureC)
        assertEquals(WeatherCondition.SNOW, periods[1].condition)
        assertNull(periods[2].averageTemperatureC)
        assertEquals(WeatherCondition.UNKNOWN, periods[2].condition)
        assertEquals(-3, periods[3].averageTemperatureC)
        assertEquals(WeatherCondition.CLEAR_NIGHT, periods[3].condition)
        assertNull(periods[3].averageWindSpeedMps)
    }

    @Test
    fun averagesWindAndGustPerInterval() {
        val periods = WidgetWeatherParser.summarize(
            listOf(
                sample(6, 4.0, "clearsky_day", windSpeed = 2.0, windGust = 5.0),
                sample(7, 5.0, "clearsky_day", windSpeed = 3.0, windGust = 8.0),
            ),
            nowMillis = time(6),
        )

        assertEquals(2.5, periods[0].averageWindSpeedMps)
        assertEquals(6.5, periods[0].averageWindGustMps)
    }

    @Test
    fun parsesWindGustsFromMetInstantDetails() {
        val samples = WidgetWeatherParser.parseSamples(
            """{"properties":{"timeseries":[{"time":"2026-12-20T06:00:00Z","data":{"instant":{"details":{"air_temperature":4.0,"wind_speed":2.5,"wind_speed_of_gust":7.4}},"next_1_hours":{"summary":{"symbol_code":"rain"},"details":{"precipitation_amount":1.2}}}}]}}""",
        )

        assertEquals(1, samples.size)
        assertEquals(2.5, samples.single().windSpeedMps)
        assertEquals(7.4, samples.single().windGustMps)
        assertEquals(1.2, samples.single().precipitationMm)
    }

    @Test
    fun sumsPrecipitationPerIntervalAndRoundTripsEncoding() {
        val samples = listOf(
            sample(6, 4.0, "rain", precipitationMm = 0.4),
            sample(7, 5.0, "rain", precipitationMm = 0.85),
            sample(10, 6.0, "clearsky_day"),
        )
        val decoded = WidgetWeatherParser.decodeSamples(WidgetWeatherParser.encodeSamples(samples))
        assertEquals(samples, decoded)

        val periods = WidgetWeatherParser.summarize(decoded, nowMillis = time(6))
        assertEquals(1.3, periods[0].totalPrecipitationMm)
        assertNull(periods[1].totalPrecipitationMm)

        val legacyDecoded = WidgetWeatherParser.decodeSamples(
            """[{"time":${time(6)},"temperature":4.0,"symbol":"rain"}]""",
        )
        assertNull(legacyDecoded.single().precipitationMm)
    }

    @Test
    fun mapsWeatherSymbolsToWidgetConditions() {
        assertEquals(WeatherCondition.CLEAR_DAY, WidgetWeatherParser.conditionForCode("clearsky_day"))
        assertEquals(
            WeatherCondition.PARTLY_CLOUDY,
            WidgetWeatherParser.conditionForCode("partlycloudy_night"),
        )
        assertEquals(WeatherCondition.FOG, WidgetWeatherParser.conditionForCode("fog"))
        assertEquals(WeatherCondition.THUNDER, WidgetWeatherParser.conditionForCode("snowandthunder"))
        assertEquals(WeatherCondition.UNKNOWN, WidgetWeatherParser.conditionForCode(null))
    }

    @Test
    fun recognizesAllMetWeatherSymbolFamiliesAcrossDayPhases() {
        val symbols = listOf(
            "clearsky",
            "fair",
            "partlycloudy",
            "cloudy",
            "fog",
            "lightrainshowers",
            "rainshowers",
            "heavyrainshowers",
            "lightrainshowersandthunder",
            "rainshowersandthunder",
            "heavyrainshowersandthunder",
            "lightsleetshowers",
            "sleetshowers",
            "heavysleetshowers",
            "lightsnowshowers",
            "snowshowers",
            "heavysnowshowers",
            "lightrain",
            "rain",
            "heavyrain",
            "lightrainandthunder",
            "rainandthunder",
            "heavyrainandthunder",
            "lightsleet",
            "sleet",
            "heavysleet",
            "lightsnow",
            "snow",
            "heavysnow",
            "snowandthunder",
            "snowshowersandthunder",
            "sleetshowersandthunder",
        )

        symbols.forEach { symbol ->
            listOf("day", "night", "polartwilight").forEach { dayPhase ->
                val code = "${symbol}_$dayPhase"
                assertNotEquals(
                    code,
                    WeatherCondition.UNKNOWN,
                    WidgetWeatherParser.conditionForCode(code),
                )
            }
        }
    }

    @Test
    fun mergesFreshForecastSamplesWithoutDroppingEarlierHours() {
        val earlierForecast = listOf(
            sample(6, 4.0, "clearsky_day"),
            sample(7, 5.0, "clearsky_day"),
        )
        val refreshedForecast = listOf(
            sample(7, 1.0, "rain"),
            sample(8, 3.0, "rain"),
            sample(6, 30.0, "heavyrain", dayOfMonth = 19),
        )

        val merged = WidgetWeatherParser.mergeSamples(
            earlierForecast,
            refreshedForecast,
            localDate = "2026-12-20",
        )

        assertEquals(
            listOf(
                sample(6, 4.0, "clearsky_day"),
                sample(7, 1.0, "rain"),
                sample(8, 3.0, "rain"),
            ),
            merged,
        )
        assertEquals(
            3,
            WidgetWeatherParser.summarize(merged, time(6))[0].averageTemperatureC,
        )
    }

    @Test
    fun showsCurrentAndUpcomingIntervalsWithOvernightWindows() {
        val periods = WidgetWeatherParser.summarize(
            listOf(
                sample(14, 14.0, "snow"),
                sample(17, 17.0, "rain"),
                sample(18, 18.0, "clearsky_night"),
                sample(22, 22.0, "rain"),
                sample(0, 24.0, "rain", dayOfMonth = 21),
                sample(3, 26.0, "snow", dayOfMonth = 21),
            ),
            nowMillis = time(15),
        )

        assertEquals(
            listOf("14–18", "18–22", "22–02", "02–06"),
            periods.map { it.label },
        )
        assertEquals(listOf(16, 18, 23, 26), periods.map { it.averageTemperatureC })
    }

    @Test
    fun retainsUpcomingSamplesAcrossMidnight() {
        val previous = listOf(
            sample(17, 4.0, "clearsky_day"),
            sample(18, 5.0, "clearsky_day"),
            sample(23, 6.0, "rain"),
            sample(1, 7.0, "rain", dayOfMonth = 21),
        )
        val downloaded = listOf(sample(3, 9.0, "snow", dayOfMonth = 21))

        val merged = WidgetWeatherParser.mergeSamplesForUpcomingWindows(
            previousSamples = previous,
            downloadedSamples = downloaded,
            nowMillis = time(21),
        )

        assertEquals(previous.drop(1) + downloaded, merged)
        val periods = WidgetWeatherParser.summarize(merged, time(21))
        assertEquals(
            listOf("18–22", "22–02", "02–06", "06–10"),
            periods.map { it.label },
        )
        assertEquals(listOf(5, 7, 9, null), periods.map { it.averageTemperatureC })
    }

    @Test
    fun retriesTransientWeatherFailuresWithBackoff() {
        var attempts = 0
        val delays = mutableListOf<Long>()
        val result = executeWithRetry(
            maxAttempts = 3,
            backoffMillis = longArrayOf(300L, 700L),
            clock = { 1_000L },
            sleep = { delays += it },
        ) {
            attempts += 1
            if (attempts < 3) throw IOException("temporary failure")
            "ok"
        }

        assertEquals("ok", result)
        assertEquals(3, attempts)
        assertEquals(listOf(300L, 700L), delays)
    }

    @Test
    fun doesNotRetryNonRetryableErrorsOrBeyondDeadline() {
        var nonRetryableAttempts = 0
        try {
            executeWithRetry(maxAttempts = 3, sleep = {}) {
                nonRetryableAttempts += 1
                throw IllegalStateException("HTTP 404")
            }
        } catch (_: IllegalStateException) {
            // Expected.
        }
        assertEquals(1, nonRetryableAttempts)

        var budgetAttempts = 0
        try {
            executeWithRetry(
                maxAttempts = 3,
                backoffMillis = longArrayOf(500L, 700L),
                deadlineMillis = 1_200L,
                clock = { 1_000L },
                sleep = {},
            ) {
                budgetAttempts += 1
                throw RetryableHttpException(503)
            }
        } catch (_: RetryableHttpException) {
            // Expected.
        }
        assertEquals(1, budgetAttempts)
        assertTrue(isRetryableHttpStatus(429))
        assertTrue(isRetryableHttpStatus(503))
        assertFalse(isRetryableHttpStatus(404))
        assertFalse(isRetryableHttpStatus(400))
    }

    @Test
    fun treatsNearbyCoordinatesAsMatchingLocation() {
        val club = WeatherCoordinates(59.4145, 13.4471)
        assertTrue(WeatherLocation.isNearby("59.4146,13.4472", club))
        assertFalse(WeatherLocation.isNearby("59.4300,13.4471", club))
        assertFalse(WeatherLocation.isNearby(null, club))
        assertFalse(WeatherLocation.isNearby("invalid", club))
    }

    private fun sample(
        hour: Int,
        temperature: Double,
        symbolCode: String?,
        dayOfMonth: Int = 20,
        windSpeed: Double? = null,
        windGust: Double? = null,
        precipitationMm: Double? = null,
    ) = WeatherSample(
        timeMillis = Calendar.getInstance(deviceTimeZone).apply {
            clear()
            set(2026, Calendar.DECEMBER, dayOfMonth, hour, 0, 0)
        }.timeInMillis,
        airTemperatureC = temperature,
        symbolCode = symbolCode,
        windSpeedMps = windSpeed,
        windGustMps = windGust,
        precipitationMm = precipitationMm,
    )

    private fun time(hour: Int, dayOfMonth: Int = 20): Long =
        Calendar.getInstance(deviceTimeZone).apply {
            clear()
            set(2026, Calendar.DECEMBER, dayOfMonth, hour, 0, 0)
        }.timeInMillis

    private companion object {
        val deviceTimeZone: TimeZone = TimeZone.getDefault()
    }
}
