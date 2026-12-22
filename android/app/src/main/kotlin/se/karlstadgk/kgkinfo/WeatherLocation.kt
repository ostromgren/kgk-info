package se.karlstadgk.kgkinfo

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.os.Build
import android.util.Log
import com.google.android.gms.location.CurrentLocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import com.google.android.gms.tasks.Tasks
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.round
import kotlin.math.sin
import kotlin.math.sqrt

internal data class WeatherCoordinates(val latitude: Double, val longitude: Double) {
    val cacheKey: String
        get() = String.format(Locale.ROOT, "%.4f,%.4f", latitude, longitude)
}

internal const val ACTION_LOCATION_UPDATE = "se.karlstadgk.kgkinfo.LOCATION_UPDATE"

internal object WeatherLocation {
    fun parseCacheKey(cacheKey: String?): WeatherCoordinates? {
        val parts = cacheKey?.split(',') ?: return null
        if (parts.size != 2) return null
        val latitude = parts[0].toDoubleOrNull() ?: return null
        val longitude = parts[1].toDoubleOrNull() ?: return null
        return WeatherCoordinates(latitude, longitude)
    }

    fun distanceMeters(first: WeatherCoordinates, second: WeatherCoordinates): Double {
        val earthRadiusMeters = 6_371_000.0
        val latDelta = Math.toRadians(second.latitude - first.latitude)
        val lonDelta = Math.toRadians(second.longitude - first.longitude)
        val firstLat = Math.toRadians(first.latitude)
        val secondLat = Math.toRadians(second.latitude)
        val a = sin(latDelta / 2) * sin(latDelta / 2) +
            cos(firstLat) * cos(secondLat) * sin(lonDelta / 2) * sin(lonDelta / 2)
        val c = 2 * atan2(sqrt(a), sqrt(1 - a))
        return earthRadiusMeters * c
    }

    fun isNearby(
        cachedKey: String?,
        target: WeatherCoordinates,
        maxMeters: Double = LOCATION_CHANGE_METERS.toDouble(),
    ): Boolean {
        val cached = parseCacheKey(cachedKey) ?: return false
        return distanceMeters(cached, target) < maxMeters
    }

    fun hasForegroundPermission(context: Context): Boolean =
        hasFineLocationPermission(context) ||
            context.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    fun hasFineLocationPermission(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    fun hasBackgroundPermission(context: Context): Boolean =
        hasForegroundPermission(context) &&
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                context.checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) ==
                PackageManager.PERMISSION_GRANTED)

    fun saved(context: Context): WeatherCoordinates? {
        val preferences = context.getSharedPreferences(
            WIDGET_DATA_PREFERENCES,
            Context.MODE_PRIVATE,
        )
        val latitude = preferences.getString("weather_latitude", null)?.toDoubleOrNull()
            ?: return null
        val longitude = preferences.getString("weather_longitude", null)?.toDoubleOrNull()
            ?: return null
        return WeatherCoordinates(latitude, longitude)
    }

    @SuppressLint("MissingPermission")
    fun refresh(context: Context): WeatherCoordinates? {
        if (!hasForegroundPermission(context) || !hasBackgroundPermission(context)) return null
        val client = LocationServices.getFusedLocationProviderClient(context)
        val cancellation = CancellationTokenSource()
        val request = CurrentLocationRequest.Builder()
            .setPriority(locationPriority(context))
            .setMaxUpdateAgeMillis(MAX_LOCATION_AGE_MILLIS)
            .setDurationMillis(LOCATION_REQUEST_DURATION_MILLIS)
            .build()
        val location = try {
            Tasks.await(
                client.getCurrentLocation(request, cancellation.token),
                LOCATION_TIMEOUT_SECONDS,
                TimeUnit.SECONDS,
            )
        } catch (error: Exception) {
            cancellation.cancel()
            throw error
        } ?: return saved(context)
        return save(context, roundedCoordinates(location), onlyIfMoved = true)
    }

    @SuppressLint("MissingPermission")
    fun startBackgroundUpdates(context: Context) {
        if (!hasBackgroundPermission(context)) return
        val request = LocationRequest.Builder(
            Priority.PRIORITY_BALANCED_POWER_ACCURACY,
            LOCATION_UPDATE_INTERVAL_MILLIS,
        )
            .setMinUpdateDistanceMeters(LOCATION_CHANGE_METERS)
            .build()
        LocationServices.getFusedLocationProviderClient(context)
            .requestLocationUpdates(request, locationUpdatePendingIntent(context))
            .addOnFailureListener { error ->
                Log.e(TAG, "Could not register background location updates.", error)
            }
    }

    fun stopBackgroundUpdates(context: Context) {
        val pendingIntent = locationUpdatePendingIntent(context)
        LocationServices.getFusedLocationProviderClient(context)
            .removeLocationUpdates(pendingIntent)
            .addOnSuccessListener { pendingIntent.cancel() }
            .addOnFailureListener { error ->
                Log.e(TAG, "Could not unregister background location updates.", error)
            }
    }

    fun saveIfMoved(context: Context, location: Location): WeatherCoordinates? {
        val coordinates = roundedCoordinates(location)
        val previous = saved(context)
        if (previous != null) {
            val distanceMeters = FloatArray(1)
            Location.distanceBetween(
                previous.latitude,
                previous.longitude,
                coordinates.latitude,
                coordinates.longitude,
                distanceMeters,
            )
            if (distanceMeters[0] < LOCATION_CHANGE_METERS) return null
        }
        return save(context, coordinates)
    }

    @SuppressLint("MissingPermission")
    fun requestCurrentLocation(
        context: Context,
        callback: (WeatherCoordinates?, Exception?) -> Unit,
    ) {
        if (!hasForegroundPermission(context)) {
            callback(null, SecurityException("Location permission has not been granted."))
            return
        }
        val client = LocationServices.getFusedLocationProviderClient(context)
        client.getCurrentLocation(
            locationPriority(context),
            CancellationTokenSource().token,
        ).addOnSuccessListener { location ->
            try {
                val coordinates = location?.let { save(context, it) } ?: saved(context)
                callback(coordinates, null)
            } catch (error: Exception) {
                callback(null, error)
            }
        }.addOnFailureListener { error ->
            callback(saved(context), error)
        }
    }

    private fun save(context: Context, location: Location): WeatherCoordinates =
        save(context, roundedCoordinates(location))

    private fun roundedCoordinates(location: Location) = WeatherCoordinates(
        latitude = round(location.latitude * COORDINATE_PRECISION) / COORDINATE_PRECISION,
        longitude = round(location.longitude * COORDINATE_PRECISION) / COORDINATE_PRECISION,
    )

    private fun save(
        context: Context,
        coordinates: WeatherCoordinates,
        onlyIfMoved: Boolean = false,
    ): WeatherCoordinates {
        val oldCoordinates = saved(context)
        val preferences = context.getSharedPreferences(
            WIDGET_DATA_PREFERENCES,
            Context.MODE_PRIVATE,
        )
        val movedSignificantly = oldCoordinates == null ||
            distanceMeters(oldCoordinates, coordinates) >= LOCATION_CHANGE_METERS
        if (onlyIfMoved && !movedSignificantly) {
            preferences.edit()
                .putLong("weather_location_updated_at", System.currentTimeMillis())
                .apply()
            return checkNotNull(oldCoordinates)
        }
        val editor = preferences.edit()
            .putString("weather_latitude", "%.4f".format(Locale.ROOT, coordinates.latitude))
            .putString("weather_longitude", "%.4f".format(Locale.ROOT, coordinates.longitude))
            .putLong("weather_location_updated_at", System.currentTimeMillis())
        if (oldCoordinates != null && movedSignificantly) {
            editor.remove("sunset_date")
                .remove("sunset_time")
                .remove("sunset_location")
        }
        if (!editor.commit()) throw IllegalStateException("Could not save phone location.")
        return coordinates
    }

    private fun locationPriority(context: Context): Int =
        if (hasFineLocationPermission(context)) {
            Priority.PRIORITY_HIGH_ACCURACY
        } else {
            Priority.PRIORITY_BALANCED_POWER_ACCURACY
        }

    private fun locationUpdatePendingIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            LOCATION_UPDATE_REQUEST_CODE,
            Intent(context, WeatherLocationReceiver::class.java)
                .setAction(ACTION_LOCATION_UPDATE),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
        )

    fun requestWidgetRefresh(context: Context) {
        context.sendBroadcast(
            Intent(context, KarlstadGolfWidgetProvider::class.java)
                .setAction(ACTION_DAILY_REFRESH),
        )
    }

    private const val LOCATION_TIMEOUT_SECONDS = 5L
    private const val MAX_LOCATION_AGE_MILLIS = 15 * 60 * 1000L
    private const val LOCATION_REQUEST_DURATION_MILLIS = 4_000L
    private const val LOCATION_UPDATE_INTERVAL_MILLIS = 15 * 60 * 1000L
    private const val LOCATION_CHANGE_METERS = 1_000f
    private const val LOCATION_UPDATE_REQUEST_CODE = 723
    private const val COORDINATE_PRECISION = 10_000.0
    private const val TAG = "KGKInfoLocation"
}
