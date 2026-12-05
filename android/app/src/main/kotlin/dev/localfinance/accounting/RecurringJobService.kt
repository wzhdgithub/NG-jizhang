package dev.localfinance.accounting

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

internal object RecurringJobs {
    const val channel = "dev.localfinance.accounting/recurring"
    var foregroundChannel: MethodChannel? = null
    private const val jobId = 62201

    fun schedule(context: Context, next: Long?) {
        val jobs = context.getSystemService(JobScheduler::class.java)
        if (next == null) {
            jobs.cancel(jobId)
            return
        }
        if (jobs.getPendingJob(jobId)?.extras?.getLong("next") == next) return
        val spec = JobInfo.Builder(jobId, ComponentName(context, RecurringJobService::class.java))
            .setMinimumLatency((next - System.currentTimeMillis()).coerceAtLeast(1000L))
            .setPersisted(true)
            .setExtras(PersistableBundle().apply { putLong("next", next) })
            .build()
        check(jobs.schedule(spec) == JobScheduler.RESULT_SUCCESS)
    }

    fun notifications(context: Context, count: Int) {
        if (count < 1 || (Build.VERSION.SDK_INT >= 33 &&
                context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)) return
        val manager = context.getSystemService(NotificationManager::class.java)
        val id = "recurring_entries"
        val zh = context.resources.configuration.locales[0].language == "zh"
        val title = if (zh) "周期账单已生成" else "Recurring entries posted"
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(id, title, NotificationManager.IMPORTANCE_DEFAULT))
        }
        if (!manager.areNotificationsEnabled()) return
        val action = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, id) else Notification.Builder(context)
        manager.notify(jobId, builder.setSmallIcon(android.R.drawable.ic_menu_agenda)
            .setContentTitle(title)
            .setContentText(if (zh) "已自动记录 ${count} 笔" else "$count entries recorded automatically")
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setAutoCancel(true).setContentIntent(action).build())
    }
}

class RecurringJobService : JobService() {
    private val handler = Handler(Looper.getMainLooper())
    private val tasks = Executors.newSingleThreadExecutor()
    private var engine: FlutterEngine? = null
    private var running: JobParameters? = null
    private val timeout = Runnable { running?.let { finish(it, true, null, 0) } }

    override fun onStartJob(params: JobParameters): Boolean {
        running = params
        tasks.execute {
            runCatching { AppStorage.recover(applicationContext) }
            handler.post { startWorker(params) }
        }
        return true
    }

    private fun startWorker(params: JobParameters) {
        if (running !== params) return
        try {
            val app = applicationContext
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(app)
            loader.ensureInitializationComplete(app, null)
            val worker = FlutterEngine(app)
            engine = worker
            val bridge = MethodChannel(worker.dartExecutor.binaryMessenger, RecurringJobs.channel)
            bridge.setMethodCallHandler { call, result ->
                if (call.method == "cloudNetwork" && running === params) {
                    result.success(cloudNetwork(app))
                } else if (call.method == "cloudProfile" && running === params) {
                    tasks.execute {
                        val profile = runCatching { SecurityVault(app).cloudProfile() }
                        handler.post {
                            profile.fold({ result.success(it) },
                                { result.error("security_unavailable", null, null) })
                        }
                    }
                } else if (call.method == "automaticBackup" && running === params) {
                    try {
                        val vault = SecurityVault(app)
                        result.success(mapOf("enabled" to vault.hasAutomatic, "password" to vault.automaticPassword()))
                    } catch (_: Exception) {
                        result.error("security_unavailable", null, null)
                    }
                } else if (call.method != "complete" || running !== params) {
                    result.notImplemented()
                } else {
                    val retry = call.argument<Boolean>("retry") == true
                    val next = call.argument<Number>("next")?.toLong()
                    val notices = call.argument<Number>("notices")?.toInt() ?: 0
                    val entered = call.argument<Number>("entered")?.toInt() ?: 0
                    val backedUp = call.argument<Boolean>("backedUp") == true
                    val synced = call.argument<Boolean>("synced") == true
                    result.success(null)
                    handler.post { finish(params, retry, next, notices, entered, backedUp, synced) }
                }
            }
            worker.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "recurringWorker"),
                listOf(noBackupFilesDir.absolutePath)
            )
            handler.postDelayed(timeout, 240_000)
        } catch (_: Exception) {
            finish(params, true, null, 0)
        }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        if (running === params) release()
        return true
    }

    private fun finish(
        params: JobParameters, retry: Boolean, next: Long?, notices: Int,
        entered: Int = 0, backedUp: Boolean = false, synced: Boolean = false
    ) {
        if (running !== params) return
        release()
        jobFinished(params, retry)
        if (!retry) {
            handler.post {
                runCatching { RecurringJobs.schedule(this, next) }
                runCatching { RecurringJobs.notifications(this, notices) }
                if (entered > 0 || synced) {
                    RecurringJobs.foregroundChannel?.invokeMethod("refreshLedger", null)
                    widgetTasks.execute { LedgerWidgets.markDirty(applicationContext) }
                }
                if (backedUp) RecurringJobs.foregroundChannel?.invokeMethod("refreshBackups", null)
            }
        }
    }

    override fun onDestroy() {
        release()
        tasks.shutdown()
        super.onDestroy()
    }

    private fun release() {
        handler.removeCallbacks(timeout)
        running = null
        engine?.destroy()
        engine = null
    }
}
