package com.example.gymer_app

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.media.AudioManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val widgetChannel = "com.example.gymer_app/widget"
    private val audioChannel = "com.example.gymer_app/audio"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, audioChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "setSpeechBeepMuted") {
                    val mute = call.argument<Boolean>("mute") ?: false
                    try {
                        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val dir = if (mute) AudioManager.ADJUST_MUTE else AudioManager.ADJUST_UNMUTE
                        am.adjustStreamVolume(AudioManager.STREAM_NOTIFICATION, dir, 0)
                        am.adjustStreamVolume(AudioManager.STREAM_SYSTEM, dir, 0)
                    } catch (_: Exception) {}
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, widgetChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "updateShoppingWidget") {
                    val items = call.argument<List<String>>("items") ?: emptyList()
                    val prefs = getSharedPreferences(
                        ShoppingListWidgetProvider.PREFS_NAME,
                        Context.MODE_PRIVATE
                    )
                    val displayText = if (items.isEmpty()) {
                        "✅ Tủ lạnh đã đủ nguyên liệu cho lịch ăn!"
                    } else {
                        items.joinToString("\n") { "• $it" }
                    }
                    prefs.edit()
                        .putString(ShoppingListWidgetProvider.KEY_ITEMS_TEXT, displayText)
                        .putInt(ShoppingListWidgetProvider.KEY_ITEMS_COUNT, items.size)
                        .apply()

                    val appWidgetManager = AppWidgetManager.getInstance(this)
                    val component = ComponentName(this, ShoppingListWidgetProvider::class.java)
                    val ids = appWidgetManager.getAppWidgetIds(component)
                    for (id in ids) {
                        ShoppingListWidgetProvider.updateAppWidget(this, appWidgetManager, id)
                    }
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
    }
}
