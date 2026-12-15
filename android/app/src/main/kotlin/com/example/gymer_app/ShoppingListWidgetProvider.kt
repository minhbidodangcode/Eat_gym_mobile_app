package com.example.gymer_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class ShoppingListWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }

    companion object {
        const val PREFS_NAME = "EatGymWidgetPrefs"
        const val KEY_ITEMS_TEXT = "shopping_items_text"
        const val KEY_ITEMS_COUNT = "shopping_items_count"

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val itemsText = prefs.getString(
                KEY_ITEMS_TEXT,
                "Mở EatGym → Kế hoạch → Giỏ hàng để đồng bộ danh sách mua sắm."
            ) ?: ""
            val count = prefs.getInt(KEY_ITEMS_COUNT, 0)

            val views = RemoteViews(context.packageName, R.layout.shopping_list_widget)
            views.setTextViewText(R.id.widget_items_text, itemsText)
            views.setTextViewText(R.id.widget_count, "$count món")

            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
