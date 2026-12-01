package dev.localfinance.accounting

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

internal fun entryIntent(context: Context, action: String) =
    Intent(context, MainActivity::class.java).setAction(action)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)

internal fun entryPendingIntent(context: Context, action: String, id: Int): PendingIntent =
    PendingIntent.getActivity(context, id, entryIntent(context, action),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

class QuickEntryWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.widget_quick_entry).apply {
                setOnClickPendingIntent(R.id.widget_record,
                    entryPendingIntent(context, AndroidFeatures.quickAction, 62901))
                setOnClickPendingIntent(R.id.widget_capture,
                    entryPendingIntent(context, AndroidFeatures.captureAction, 62902))
            }
            manager.updateAppWidget(id, views)
        }
    }
}
