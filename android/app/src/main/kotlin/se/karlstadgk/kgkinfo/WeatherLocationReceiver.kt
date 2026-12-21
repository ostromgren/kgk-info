package se.karlstadgk.kgkinfo

import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.location.Location
import com.google.android.gms.location.LocationResult

class WeatherLocationReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_LOCATION_UPDATE) return
        val location: Location = LocationResult.extractResult(intent)?.lastLocation ?: return
        val coordinates = WeatherLocation.saveIfMoved(context, location) ?: return
        val manager = AppWidgetManager.getInstance(context)
        val component = ComponentName(context, KarlstadGolfWidgetProvider::class.java)
        val widgetIds = manager.getAppWidgetIds(component)
        if (widgetIds.isEmpty()) return

        KarlstadGolfWidgetProvider.refreshWeatherForLocation(
            context,
            manager,
            widgetIds,
            coordinates,
            goAsync(),
        )
    }
}
