package dev.localfinance.accounting

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.util.Calendar

internal fun widgetDay(): String = Calendar.getInstance().run {
    "${get(Calendar.YEAR)}-${get(Calendar.MONTH)}-${get(Calendar.DAY_OF_MONTH)}"
}

internal object WidgetRefresh {
    const val bridge = "dev.localfinance.accounting/widgets"
    private const val jobId = 62404
    private const val changeDelay = 60_000L

    fun request(context: Context) {
        val jobs = context.getSystemService(JobScheduler::class.java)
        if (jobs.getPendingJob(jobId)?.extras?.getBoolean("dirty") == true) return
        schedule(context, jobs, System.currentTimeMillis() + changeDelay, true)
    }

    fun reconcile(context: Context, published: Boolean = false) {
        val jobs = context.getSystemService(JobScheduler::class.java)
        if (!LedgerWidgets.hasVisibleData(context)) {
            jobs.cancel(jobId)
            return
        }
        val previous = jobs.getPendingJob(jobId)?.extras
        if (!published && previous?.getBoolean("dirty") == true) return
        val midnight = Calendar.getInstance().apply {
            add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        if (previous?.getLong("due") == midnight) return
        schedule(context, jobs, midnight, false)
    }

    private fun schedule(context: Context, jobs: JobScheduler, due: Long, dirty: Boolean) {
        val spec = JobInfo.Builder(jobId, ComponentName(context, WidgetRefreshService::class.java))
            .setMinimumLatency((due - System.currentTimeMillis()).coerceAtLeast(1_000))
            .setPersisted(true)
            .setExtras(PersistableBundle().apply {
                putLong("due", due)
                putBoolean("dirty", dirty)
            })
            .build()
        if (jobs.schedule(spec) != JobScheduler.RESULT_SUCCESS) Log.w(widgetLog, "refresh:schedule rejected")
    }
}

class WidgetRefreshService : JobService() {
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    @Volatile private var running: JobParameters? = null
    private val timeout = Runnable { running?.let { finish(it, true) } }

    override fun onStartJob(params: JobParameters): Boolean {
        running = params
        widgetTasks.execute {
            val needed = LedgerWidgets.hasVisibleData(this)
            main.post {
                if (running === params) {
                    if (needed) start(params) else finish(params, false)
                }
            }
        }
        return true
    }

    private fun start(params: JobParameters) {
        try {
            val context = applicationContext
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context)
            loader.ensureInitializationComplete(context, null)
            val worker = FlutterEngine(context, null, false)
            engine = worker
            val messenger = worker.dartExecutor.binaryMessenger
            MethodChannel(messenger, WidgetRefresh.bridge,
                StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue()).setMethodCallHandler { call, reply ->
                if (running !== params) {
                    reply.error("inactive", null, null)
                    return@setMethodCallHandler
                }
                try {
                    when (call.method) {
                        "requests" -> reply.success(LedgerWidgets.requests(context))
                        "publish" -> reply.success(LedgerWidgets.publish(context, call.argument<Number>("generation")!!.toLong(),
                            call.argument<String>("language")!!, call.argument<String>("snapshots")!!, background = true))
                        "complete" -> {
                            val ok = call.arguments == true
                            reply.success(null)
                            main.post { finish(params, !ok) }
                        }
                        else -> reply.notImplemented()
                    }
                } catch (error: Exception) {
                    Log.w(widgetLog, "job:${error.javaClass.simpleName}")
                    reply.error("refresh_failed", null, null)
                }
            }
            worker.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "widgetWorker"),
                listOf(noBackupFilesDir.absolutePath),
            )
            main.postDelayed(timeout, 45_000)
        } catch (error: Exception) {
            Log.w(widgetLog, "worker:${error.javaClass.simpleName}")
            finish(params, true)
        }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        if (running === params) release()
        return true
    }

    private fun finish(params: JobParameters, retry: Boolean) {
        if (running !== params) return
        release()
        jobFinished(params, retry)
        if (!retry) WidgetRefresh.reconcile(this, published = true)
    }

    private fun release() {
        running = null
        main.removeCallbacks(timeout)
        engine?.destroy()
        engine = null
    }

    override fun onDestroy() {
        release()
        super.onDestroy()
    }
}
