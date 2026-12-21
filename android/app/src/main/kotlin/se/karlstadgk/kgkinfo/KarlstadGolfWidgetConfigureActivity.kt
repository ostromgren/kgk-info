package se.karlstadgk.kgkinfo

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.ViewGroup
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.SeekBar
import android.widget.TextView
import android.widget.Toast

class KarlstadGolfWidgetConfigureActivity : Activity() {
    private var appWidgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    override fun onCreate(savedInstanceState: Bundle?) {
        val darkTheme = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK ==
            Configuration.UI_MODE_NIGHT_YES
        setTheme(
            if (darkTheme) R.style.WidgetConfigureDarkTheme else R.style.WidgetConfigureTheme,
        )
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        setContentView(R.layout.karlstad_golf_widget_configure)
        applyAppTheme(darkTheme)
        window?.let {
            val density = resources.displayMetrics.density
            val width = (resources.displayMetrics.widthPixels * 0.94f)
                .toInt()
                .coerceAtMost((520 * density).toInt())
            it.setLayout(width, ViewGroup.LayoutParams.WRAP_CONTENT)
        }

        appWidgetId = intent.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        )
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }

        val preferences = getSharedPreferences(
            WIDGET_SETTINGS_PREFERENCES,
            MODE_PRIVATE,
        )
        val valueLabel = findViewById<TextView>(R.id.widget_transparency_value)
        val seekBar = findViewById<SeekBar>(R.id.widget_transparency_seekbar)
        val iconStyleGroup = findViewById<RadioGroup>(R.id.widget_icon_style_group)
        seekBar.progress = preferences.getInt(
            "transparency_$appWidgetId",
            DEFAULT_WIDGET_TRANSPARENCY,
        )
            .coerceIn(0, seekBar.max)
        iconStyleGroup.check(
            if (preferences.getString("icon_style_$appWidgetId", DEFAULT_WIDGET_ICON_STYLE) ==
                WIDGET_ICON_STYLE_EMOJI
            ) {
                R.id.widget_icon_style_emoji
            } else {
                R.id.widget_icon_style_app
            },
        )
        updateLabel(valueLabel, seekBar.progress)
        seekBar.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(seekBar: SeekBar, progress: Int, fromUser: Boolean) {
                updateLabel(valueLabel, progress)
            }

            override fun onStartTrackingTouch(seekBar: SeekBar) = Unit

            override fun onStopTrackingTouch(seekBar: SeekBar) = Unit
        })

        findViewById<Button>(R.id.widget_cancel).setOnClickListener { finish() }
        findViewById<Button>(R.id.widget_save).setOnClickListener {
            val saved = preferences.edit()
                .putInt("transparency_$appWidgetId", seekBar.progress)
                .putString(
                    "icon_style_$appWidgetId",
                    if (iconStyleGroup.checkedRadioButtonId == R.id.widget_icon_style_emoji) {
                        WIDGET_ICON_STYLE_EMOJI
                    } else {
                        WIDGET_ICON_STYLE_APP
                    },
                )
                .commit()
            if (!saved) {
                Toast.makeText(this, R.string.widget_save_error, Toast.LENGTH_LONG).show()
                return@setOnClickListener
            }
            KarlstadGolfWidgetProvider.updateWidget(
                this,
                AppWidgetManager.getInstance(this),
                appWidgetId,
            )
            val result = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
            setResult(RESULT_OK, result)
            finish()
        }
    }

    private fun updateLabel(label: TextView, progress: Int) {
        label.text = getString(R.string.widget_transparency_value, progress)
    }

    private fun applyAppTheme(darkTheme: Boolean) {
        val primary = if (darkTheme) Color.rgb(159, 217, 188) else Color.rgb(0, 69, 66)
        val surface = if (darkTheme) Color.rgb(17, 24, 39) else Color.rgb(248, 250, 252)
        val onSurface = if (darkTheme) Color.WHITE else Color.rgb(31, 41, 55)
        val secondary = if (darkTheme) Color.rgb(203, 213, 225) else Color.rgb(100, 116, 139)
        val density = resources.displayMetrics.density

        findViewById<LinearLayout>(R.id.widget_settings_root).background =
            GradientDrawable().apply {
                setColor(surface)
                cornerRadius = 24 * density
                setStroke(
                    density.toInt().coerceAtLeast(1),
                    if (darkTheme) Color.rgb(55, 65, 81) else Color.rgb(226, 232, 240),
                )
            }
        findViewById<TextView>(R.id.widget_settings_title).setTextColor(onSurface)
        findViewById<TextView>(R.id.widget_settings_description).setTextColor(secondary)
        findViewById<TextView>(R.id.widget_transparency_label).setTextColor(onSurface)
        findViewById<TextView>(R.id.widget_transparency_value).setTextColor(secondary)
        findViewById<ImageView>(R.id.widget_settings_icon).apply {
            imageTintList = ColorStateList.valueOf(primary)
            background = GradientDrawable().apply {
                setColor((primary and 0x00FFFFFF) or 0x22000000)
                cornerRadius = 16 * density
            }
        }
        findViewById<SeekBar>(R.id.widget_transparency_seekbar).apply {
            progressTintList = ColorStateList.valueOf(primary)
            thumbTintList = ColorStateList.valueOf(primary)
        }
        val iconStyleGroup = findViewById<RadioGroup>(R.id.widget_icon_style_group)
        for (index in 0 until iconStyleGroup.childCount) {
            (iconStyleGroup.getChildAt(index) as? RadioButton)?.apply {
                buttonTintList = ColorStateList.valueOf(primary)
                setTextColor(onSurface)
            }
        }
        findViewById<TextView>(R.id.widget_icon_style_label).setTextColor(onSurface)
        findViewById<Button>(R.id.widget_cancel).setTextColor(primary)
        findViewById<Button>(R.id.widget_save).apply {
            backgroundTintList = ColorStateList.valueOf(primary)
            setTextColor(if (darkTheme) Color.rgb(0, 69, 66) else Color.WHITE)
        }
    }
}
