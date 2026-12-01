package dev.localfinance.accounting

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.PersistableBundle
import java.util.Calendar

internal fun reminderMoment(anchor: Calendar, minute: Int, monthOffset: Int, day: Int): Calendar =
    (anchor.clone() as Calendar).apply {
        set(Calendar.DAY_OF_MONTH, 1)
        add(Calendar.MONTH, monthOffset)
        set(Calendar.DAY_OF_MONTH, day.coerceAtMost(getActualMaximum(Calendar.DAY_OF_MONTH)))
        set(Calendar.HOUR_OF_DAY, minute / 60)
        set(Calendar.MINUTE, minute % 60)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }

internal fun nextDailyReminder(anchor: Calendar, minute: Int): Calendar {
    val tomorrow = (anchor.clone() as Calendar).apply { add(Calendar.DAY_OF_MONTH, 1) }
    return reminderMoment(tomorrow, minute, 0, tomorrow.get(Calendar.DAY_OF_MONTH))
}

internal object LocalReminders {
    private const val JOB = 62202
    private const val CREDIT = "credit_due"
    private const val DAILY = "daily_ledger"
    private const val CREDIT_MINUTE = 9 * 60
    private val lock = Any()
    private fun prefs(context: Context) = context.getSharedPreferences("ledger_reminders", Context.MODE_PRIVATE)
    fun daily(context: Context): Int = prefs(context).getInt("daily", -1)

    fun setDaily(context: Context, minute: Int) = synchronized(lock) {
        require(minute in -1..1439)
        check(prefs(context).edit().putInt("daily", minute).commit())
        schedule(context)
    }

    fun setCreditDays(context: Context, days: List<Int>) = synchronized(lock) {
        require(days.size <= 31 && days.all { it in 1..31 })
        val ready = days.map(Int::toString).toSet()
        val preferences = prefs(context)
        if (ready != preferences.getStringSet("credit", emptySet())) {
            check(preferences.edit().putStringSet("credit", ready).commit())
        }
        schedule(context)
    }



    private fun candidates(context: Context, now: Calendar): List<Pair<String, Calendar>> = buildList {
        val day = now.get(Calendar.DAY_OF_MONTH)
        val dailyMinute = daily(context)
        if (dailyMinute >= 0) {
            val today = reminderMoment(now, dailyMinute, 0, day)
            add(DAILY to today)
            add(DAILY to nextDailyReminder(now, dailyMinute))
        }
        for (payment in prefs(context).getStringSet("credit", emptySet()).orEmpty().mapNotNull(String::toIntOrNull)) {
            add(CREDIT to reminderMoment(now, CREDIT_MINUTE, 0, payment))
            add(CREDIT to reminderMoment(now, CREDIT_MINUTE, 1, payment))
        }
    }

    private fun dateKey(date: Calendar): String =
        "${date.get(Calendar.YEAR)}-${date.get(Calendar.MONTH) + 1}-${date.get(Calendar.DAY_OF_MONTH)}"

    private fun sameDay(first: Calendar, second: Calendar) = dateKey(first) == dateKey(second)

    fun notificationsAllowed(context: Context): Boolean =
        (Build.VERSION.SDK_INT < 33 ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
            context.getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    fun schedule(context: Context) = synchronized(lock) {
        val jobs = context.getSystemService(JobScheduler::class.java)
        val now = Calendar.getInstance()
        val saved = prefs(context)
        val next = if (notificationsAllowed(context)) candidates(context, now)
            .filter { (kind, date) ->
                if (sameDay(date, now)) !saved.contains("sent:$kind:${dateKey(date)}") else date.after(now)
            }.minOfOrNull { it.second.timeInMillis } else null
        if (next == null) {
            jobs.cancel(JOB)
            return@synchronized
        }
        if (jobs.getPendingJob(JOB)?.extras?.getLong("target") == next) return@synchronized
        val launch = JobInfo.Builder(JOB, ComponentName(context, ReminderJobService::class.java))
            .setPersisted(true)
            .setMinimumLatency((next - now.timeInMillis).coerceAtLeast(1500L))
            .setExtras(PersistableBundle().apply { putLong("target", next) })
            .build()
        check(jobs.schedule(launch) == JobScheduler.RESULT_SUCCESS)
    }

    fun deliver(context: Context) = synchronized(lock) {
        if (!notificationsAllowed(context)) return
        val now = Calendar.getInstance()
        val today = dateKey(now)
        val preferences = prefs(context)
        val edit = preferences.edit()
        for (key in preferences.all.keys) {
            if (key.startsWith("sent:") && !key.endsWith(":$today")) edit.remove(key)
        }
        for ((kind, _) in candidates(context, now).filter { (_, target) ->
            sameDay(target, now) && !target.after(now)
        }.distinctBy { it.first }) {
            val key = "sent:$kind:$today"
            if (preferences.contains(key)) continue
            // A muted channel must not cause a background retry loop that day.
            notify(context, kind)
            edit.putBoolean(key, true)
        }
        check(edit.commit())
    }

    private fun notify(context: Context, kind: String) {
        val credit = kind == CREDIT
        val id = if (credit) 62203 else 62202
        val channelTitle = context.getString(if (credit) R.string.credit_channel else R.string.daily_channel)
        val noticeText = context.getString(if (credit) R.string.credit_notification else R.string.daily_notification)
        val manager = context.getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(kind, channelTitle, NotificationManager.IMPORTANCE_DEFAULT))
            Notification.Builder(context, kind)
        } else Notification.Builder(context)
        val action = if (credit) AndroidFeatures.assetsAction else AndroidFeatures.quickAction
        manager.notify(id, builder.setSmallIcon(android.R.drawable.ic_menu_agenda)
            .setContentTitle(channelTitle)
            .setContentText(noticeText)
            .setContentIntent(entryPendingIntent(context, action, id))
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
            .build())
    }
}

class ReminderJobService : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        val result = runCatching { LocalReminders.deliver(this) }
        if (result.isFailure) {
            android.os.Handler(mainLooper).post { jobFinished(params, true) }
            return true
        }
        android.os.Handler(mainLooper).post {
            runCatching { LocalReminders.schedule(this) }
        }
        return false
    }

    override fun onStopJob(params: JobParameters): Boolean = true
}

class ReminderClockReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action in setOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED)) {
            runCatching { LocalReminders.schedule(context) }
        }
    }
}
