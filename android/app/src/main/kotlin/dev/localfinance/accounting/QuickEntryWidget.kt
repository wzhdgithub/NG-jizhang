package dev.localfinance.accounting

import android.app.PendingIntent
import android.content.Context
import android.content.Intent

internal fun entryIntent(context: Context, action: String) =
    Intent(context, MainActivity::class.java).setAction(action)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)

internal fun entryPendingIntent(context: Context, action: String, id: Int): PendingIntent =
    PendingIntent.getActivity(context, id, entryIntent(context, action),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

class QuickEntryWidget : LedgerWidgetProvider("quick")
