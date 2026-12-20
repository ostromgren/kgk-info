package se.karlstadgk.kgkinfo

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.app.AlarmManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import android.widget.RemoteViews
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

internal const val WIDGET_SETTINGS_PREFERENCES = "karlstad_golf_widget_preferences"
internal const val DEFAULT_WIDGET_TRANSPARENCY = 20
internal const val MAX_WIDGET_TRANSPARENCY = 80

class KarlstadGolfWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        manager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        if (appWidgetIds.isNotEmpty()) {
            scheduleDailyRefresh(context)
            refreshWidgets(context, manager, appWidgetIds, goAsync())
        }
    }

    override fun onEnabled(context: Context) {
        scheduleDailyRefresh(context)
    }

    override fun onDisabled(context: Context) {
        cancelDailyRefresh(context)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle,
    ) {
        updateWidget(context, manager, appWidgetId)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        val preferences = context.getSharedPreferences(
            WIDGET_SETTINGS_PREFERENCES,
            Context.MODE_PRIVATE,
        )
        preferences.edit().apply {
            appWidgetIds.forEach { remove("transparency_$it") }
        }.apply()
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_DAILY_REFRESH -> {
                val manager = AppWidgetManager.getInstance(context)
                val component = ComponentName(context, KarlstadGolfWidgetProvider::class.java)
                val widgetIds = manager.getAppWidgetIds(component)
                if (widgetIds.isNotEmpty()) {
                    refreshWidgets(context, manager, widgetIds, goAsync())
                    scheduleDailyRefresh(context)
                }
            }
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            -> scheduleDailyRefresh(context)
        }
    }

    companion object {
        private const val TAG = "KarlstadGolfWidget"
        private const val PREFS = "karlstad_golf_widget"
        private const val ACTION_DAILY_REFRESH = "se.karlstadgk.kgkinfo.DAILY_REFRESH"
        private const val HOMEPAGE = "https://karlstadgk.se/"
        private val refreshHours = listOf(6, 10)
        private val executor = Executors.newSingleThreadExecutor()

        private data class GolfData(
            val today18: String,
            val today9: String,
            val weeklyShopHours: List<String>,
        )

        private fun scheduleDailyRefresh(context: Context) {
            val component = ComponentName(context, KarlstadGolfWidgetProvider::class.java)
            if (AppWidgetManager.getInstance(context).getAppWidgetIds(component).isEmpty()) return

            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            refreshHours.forEach { hour ->
                val nextRefresh = Calendar.getInstance().apply {
                    set(Calendar.HOUR_OF_DAY, hour)
                    set(Calendar.MINUTE, 0)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                    if (timeInMillis <= System.currentTimeMillis()) {
                        add(Calendar.DAY_OF_YEAR, 1)
                    }
                }
                val operation = dailyRefreshPendingIntent(
                    context,
                    hour,
                    PendingIntent.FLAG_UPDATE_CURRENT,
                ) ?: return@forEach
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        nextRefresh.timeInMillis,
                        operation,
                    )
                } else {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, nextRefresh.timeInMillis, operation)
                }
            }
        }

        private fun cancelDailyRefresh(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            refreshHours.forEach { hour ->
                val operation = dailyRefreshPendingIntent(context, hour, PendingIntent.FLAG_NO_CREATE)
                if (operation != null) {
                    alarmManager.cancel(operation)
                    operation.cancel()
                }
            }
        }

        private fun dailyRefreshPendingIntent(
            context: Context,
            hour: Int,
            flags: Int,
        ): PendingIntent? {
            val intent = Intent(context, KarlstadGolfWidgetProvider::class.java)
                .setAction(ACTION_DAILY_REFRESH)
                .putExtra("refresh_hour", hour)
            return PendingIntent.getBroadcast(
                context,
                hour,
                intent,
                flags or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun refreshWidgets(
            context: Context,
            manager: AppWidgetManager,
            appWidgetIds: IntArray,
            pendingResult: BroadcastReceiver.PendingResult,
        ) {
            appWidgetIds.forEach { updateWidget(context, manager, it) }
            executor.execute {
                try {
                    val data = downloadData()
                    saveData(context, data)
                    appWidgetIds.forEach { updateWidget(context, manager, it) }
                } catch (error: Exception) {
                    Log.e(TAG, "Could not refresh club information.", error)
                    val saved = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                        .edit()
                        .putString("update_error", "Kunde inte uppdatera")
                        .commit()
                    if (!saved) Log.e(TAG, "Could not save widget refresh error.")
                    appWidgetIds.forEach { updateWidget(context, manager, it) }
                } finally {
                    pendingResult.finish()
                }
            }
        }

        private fun downloadData(): GolfData {
            val connection = URL(HOMEPAGE).openConnection() as HttpURLConnection
            try {
                connection.connectTimeout = 12_000
                connection.readTimeout = 12_000
                connection.requestMethod = "GET"
                connection.setRequestProperty("User-Agent", "KarlstadGKWidget/1.0")
                val responseCode = connection.responseCode
                if (responseCode != HttpURLConnection.HTTP_OK) {
                    throw IllegalStateException("Karlstad GK responded with HTTP $responseCode.")
                }
                val html = connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                return parseHomepage(html)
            } finally {
                connection.disconnect()
            }
        }

        private fun parseHomepage(html: String): GolfData {
            val items = Regex(
                "<li\\b[^>]*>(.*?)</li>",
                setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL),
            )
                .findAll(html)
                .map { plainText(it.groupValues[1]) }
                .toList()
            val text = plainText(html)
            val allLoopsClosed = allLoopsClosed(items)
            return GolfData(
                today18 = if (allLoopsClosed) "Vinterstängt" else courseValue(items, 18),
                today9 = if (allLoopsClosed) "Vinterstängt" else courseValue(items, 9),
                weeklyShopHours = shopSchedule(text),
            )
        }

        private fun courseValue(items: List<String>, holes: Int): String {
            val holePattern = if (holes == 18) "18" else "9"
            val pattern = Regex(
                "^(?:dagens\\s*)?(?:$holePattern(?:\\s*[-–]?\\s*h[åa]l(?:s)?(?:slinga|bana)?)?|$holePattern\\s*hål)\\s*[:\\-–]?\\s*(.+)$",
                RegexOption.IGNORE_CASE,
            )
            return items.firstNotNullOfOrNull { item ->
                pattern.find(item.trim())?.groupValues?.get(1)?.trim()?.takeIf(String::isNotEmpty)
            } ?: "Ej publicerat"
        }

        private fun allLoopsClosed(items: List<String>): Boolean {
            val loops = listOf("gul slinga", "blå slinga", "röd slinga", "solslingan")
            val statuses = mutableMapOf<String, Boolean>()
            items.forEach { item ->
                val normalized = item.lowercase(Locale.ROOT).replace(Regex("\\s+"), " ")
                loops.filter(normalized::startsWith).forEach { loop ->
                    statuses[loop] = normalized.contains("stängd") || normalized.contains("stängt")
                }
            }
            return statuses.size == loops.size && statuses.values.all { it }
        }

        private fun shopSchedule(text: String): List<String> {
            val scheduleText = Regex(
                "öppettider\\s+shop\\s*&\\s*reception\\s*:?\\s*(.{0,200})",
                RegexOption.IGNORE_CASE,
            ).find(text)?.groupValues?.get(1) ?: return List(7) { "Ej publicerat" }
            val schedule = mutableMapOf<Int, String>()
            val groups = Regex(
                "((?:mån|tis|ons|tors|tor|fre|lör|sön)(?:\\s*(?:,|&|och)\\s*(?:mån|tis|ons|tors|tor|fre|lör|sön))*)\\s*(\\d{1,2}:\\d{2}\\s*[-–]\\s*\\d{1,2}:\\d{2})",
                RegexOption.IGNORE_CASE,
            )
            val dayPattern = Regex("\\b(mån|tis|ons|tors|tor|fre|lör|sön)\\b", RegexOption.IGNORE_CASE)
            groups.findAll(scheduleText).forEach { match ->
                val range = match.groupValues[2].replace(Regex("\\s+"), "").replace('-', '–')
                dayPattern.findAll(match.groupValues[1]).forEach { day ->
                    val weekday = when (day.groupValues[1].lowercase(Locale.ROOT)) {
                        "mån" -> Calendar.MONDAY
                        "tis" -> Calendar.TUESDAY
                        "ons" -> Calendar.WEDNESDAY
                        "tor", "tors" -> Calendar.THURSDAY
                        "fre" -> Calendar.FRIDAY
                        "lör" -> Calendar.SATURDAY
                        "sön" -> Calendar.SUNDAY
                        else -> null
                    }
                    weekday?.let { schedule[it] = range }
                }
            }
            return listOf(
                Calendar.MONDAY,
                Calendar.TUESDAY,
                Calendar.WEDNESDAY,
                Calendar.THURSDAY,
                Calendar.FRIDAY,
                Calendar.SATURDAY,
                Calendar.SUNDAY,
            ).map { weekday -> schedule[weekday] ?: "Stängt" }
        }

        private fun plainText(html: String): String {
            val withoutScripts = html
                .replace(Regex("<script\\b[^>]*>.*?</script>", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)), " ")
                .replace(Regex("<style\\b[^>]*>.*?</style>", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)), " ")
            val text = withoutScripts.replace(Regex("<[^>]+>"), " ")
            return text
                .replace("&amp;", "&")
                .replace("&nbsp;", " ")
                .replace("&#160;", " ")
                .replace("&ndash;", "–")
                .replace("&mdash;", "—")
                .replace("&#8211;", "–")
                .replace("&#8212;", "—")
                .replace(Regex("&#(\\d+);")) { match ->
                    match.groupValues[1].toIntOrNull()?.let { it.toChar().toString() } ?: match.value
                }
                .replace(Regex("\\s+"), " ")
                .trim()
        }

        private fun saveData(context: Context, data: GolfData) {
            val editor = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("today_18", data.today18)
                .putString("today_9", data.today9)
                .remove("update_error")
            data.weeklyShopHours.forEachIndexed { index, hours ->
                editor.putString("shop_hours_$index", hours)
            }
            val saved = editor.commit()
            if (!saved) throw IllegalStateException("Could not save widget data.")
        }

        fun updateWidget(context: Context, manager: AppWidgetManager, appWidgetId: Int) {
            val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val widgetPreferences = context.getSharedPreferences(
                WIDGET_SETTINGS_PREFERENCES,
                Context.MODE_PRIVATE,
            )
            val views = RemoteViews(context.packageName, R.layout.karlstad_golf_widget)
            val transparency = widgetPreferences
                .getInt("transparency_$appWidgetId", DEFAULT_WIDGET_TRANSPARENCY)
                .coerceIn(0, MAX_WIDGET_TRANSPARENCY)
            views.setFloat(
                R.id.widget_background,
                "setAlpha",
                (100 - transparency) / 100f,
            )
            val updateError = preferences.getString("update_error", null)
            views.setTextViewText(
                R.id.widget_date,
                SimpleDateFormat("EEE d/M", Locale("sv", "SE")).format(Date()),
            )
            views.setTextViewText(
                R.id.widget_today_18,
                preferences.getString("today_18", null)
                    ?: if (updateError == null) "Hämtar banstatus…" else "Kunde inte hämta",
            )
            views.setTextViewText(
                R.id.widget_today_9,
                preferences.getString("today_9", null)
                    ?: if (updateError == null) "Hämtar banstatus…" else "Kunde inte hämta",
            )
            val todayIndex = (Calendar.getInstance().get(Calendar.DAY_OF_WEEK) + 5) % 7
            val waitingShopHours = if (updateError == null) "…" else "–"
            views.setTextViewText(
                R.id.widget_shop_hours,
                preferences.getString("shop_hours_$todayIndex", null) ?: waitingShopHours,
            )
            val openApp = PendingIntent.getActivity(
                context,
                appWidgetId,
                Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_content, openApp)
            manager.updateAppWidget(appWidgetId, views)
        }
    }
}
