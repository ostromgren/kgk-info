package se.karlstadgk.kgkinfo

import android.Manifest
import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var locationPermissionResult: MethodChannel.Result? = null
    private var waitingForBackgroundSettings = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WEATHER_LOCATION_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "weatherLocationStatus" -> {
                    val savedLocation = WeatherLocation.saved(this)
                    result.success(
                        mapOf(
                            "foregroundGranted" to WeatherLocation.hasForegroundPermission(this),
                            "fineGranted" to WeatherLocation.hasFineLocationPermission(this),
                            "backgroundGranted" to WeatherLocation.hasBackgroundPermission(this),
                            "hasSavedLocation" to (savedLocation != null),
                            "latitude" to savedLocation?.latitude,
                            "longitude" to savedLocation?.longitude,
                        ),
                    )
                }
                "enableWeatherLocation" -> enableWeatherLocation(result)
                "loadWeatherForecastHistory" -> {
                    val history = getSharedPreferences(WEATHER_HISTORY_PREFERENCES, MODE_PRIVATE)
                        .getString(WEATHER_HISTORY_KEY, null)
                    result.success(history)
                }
                "saveWeatherForecastHistory" -> {
                    val history = call.argument<String>("history")
                    if (history == null) {
                        result.error("INVALID_WEATHER_HISTORY", "Weather history is missing.", null)
                    } else if (
                        !getSharedPreferences(WEATHER_HISTORY_PREFERENCES, MODE_PRIVATE)
                            .edit()
                            .putString(WEATHER_HISTORY_KEY, history)
                            .commit()
                    ) {
                        result.error("WEATHER_HISTORY_SAVE_FAILED", "Could not save weather history.", null)
                    } else {
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            FOREGROUND_LOCATION_REQUEST -> {
                if (WeatherLocation.hasForegroundPermission(this)) {
                    requestBackgroundPermission()
                } else {
                    finishLocationRequest(false)
                }
            }
            BACKGROUND_LOCATION_REQUEST -> {
                if (WeatherLocation.hasBackgroundPermission(this)) {
                    requestCurrentLocation()
                } else {
                    requestCurrentLocation()
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        if (waitingForBackgroundSettings) {
            waitingForBackgroundSettings = false
            if (WeatherLocation.hasBackgroundPermission(this)) {
                requestCurrentLocation()
            } else {
                requestCurrentLocation()
            }
        }
    }

    private fun enableWeatherLocation(result: MethodChannel.Result) {
        if (locationPermissionResult != null) {
            result.error("LOCATION_REQUEST_IN_PROGRESS", "A location request is already in progress.", null)
            return
        }
        locationPermissionResult = result
        if (WeatherLocation.hasForegroundPermission(this) &&
            WeatherLocation.hasFineLocationPermission(this)
        ) {
            requestBackgroundPermission()
        } else {
            requestPermissions(
                arrayOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION,
                ),
                FOREGROUND_LOCATION_REQUEST,
            )
        }
    }

    private fun requestBackgroundPermission() {
        if (WeatherLocation.hasBackgroundPermission(this)) {
            requestCurrentLocation()
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            requestCurrentLocation()
        } else if (Build.VERSION.SDK_INT == Build.VERSION_CODES.Q) {
            requestPermissions(
                arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION),
                BACKGROUND_LOCATION_REQUEST,
            )
        } else {
            showBackgroundPermissionExplanation()
        }
    }

    private fun showBackgroundPermissionExplanation() {
        val allowAllTheTimeLabel = packageManager.backgroundPermissionOptionLabel
        AlertDialog.Builder(this)
            .setTitle("Tillåt platsåtkomst i bakgrunden")
            .setMessage(
                "Widgeten använder den platsnoggrannhet du väljer (exakt eller ungefärlig) " +
                    "för att uppdatera vädret när KGK Info är stängt. Välj ”$allowAllTheTimeLabel” " +
                    "i appens platsinställningar. Du kan fortsätta använda appen utan att ge åtkomst.",
            )
            .setNegativeButton("Inte nu") { _, _ -> requestCurrentLocation() }
            .setPositiveButton("Öppna inställningar") { _, _ ->
                waitingForBackgroundSettings = true
                try {
                    startActivity(
                        Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null),
                        ),
                    )
                } catch (error: ActivityNotFoundException) {
                    waitingForBackgroundSettings = false
                    Log.e(TAG, "Could not open app location settings.", error)
                    finishLocationRequest(false)
                }
            }
            .setOnCancelListener { requestCurrentLocation() }
            .show()
    }

    private fun requestCurrentLocation() {
        WeatherLocation.requestCurrentLocation(this) { coordinates, error ->
            if (error != null) Log.w(TAG, "Could not obtain a fresh phone location.", error)
            if (coordinates != null) {
                KarlstadGolfWidgetProvider.ensureBackgroundLocationUpdates(this)
                WeatherLocation.requestWidgetRefresh(this)
            }
            finishLocationRequest(coordinates != null)
        }
    }

    private fun finishLocationRequest(enabled: Boolean) {
        val result = locationPermissionResult ?: return
        locationPermissionResult = null
        result.success(enabled)
    }

    private companion object {
        const val TAG = "KGKInfoLocation"
        const val WEATHER_LOCATION_CHANNEL = "se.karlstadgk.kgkinfo/weather_location"
        const val FOREGROUND_LOCATION_REQUEST = 721
        const val BACKGROUND_LOCATION_REQUEST = 722
        const val WEATHER_HISTORY_PREFERENCES = "kgk_info_weather_history"
        const val WEATHER_HISTORY_KEY = "daily_forecasts"
    }
}
