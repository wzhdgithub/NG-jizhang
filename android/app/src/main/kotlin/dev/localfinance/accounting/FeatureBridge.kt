package dev.localfinance.accounting

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

internal class FeatureBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val readImage: (Uri) -> Map<String, ByteArray>,
) {
    private companion object { val sharedFileLock = Any() }
    private val channel = MethodChannel(messenger, AndroidFeatures.channel)
    private val tasks = Executors.newSingleThreadExecutor()
    private val share = AtomicFile(File(activity.cacheDir, "shared-ledger-receipt.jpg"))
    private var launch: String? = null
    private var closed = false
    private var staging = false
    private var shareFailed = false
    private val update: () -> Unit = {
        activity.runOnUiThread { changed() }
    }

    init {
        AndroidFeatures.updated = update
        tasks.execute {
            synchronized(sharedFileLock) {
                // Opening recovers AtomicFile's legacy backup and discards an
                // interrupted replacement when the previous image still exists.
                runCatching { share.openRead().close() }
                if (!sharedAvailable()) share.delete()
            }
        }
        channel.setMethodCallHandler { call, reply ->
            try {
                when (call.method) {
                    "state" -> reply.success(state())
                    "takeLaunch" -> {
                        val action = launch
                        launch = null
                        reply.success(action)
                    }
                    "paymentConsent" -> {
                        PaymentQueue.configure(activity, call.argument<Boolean>("enabled") == true)
                        reply.success(state())
                    }
                    "openNotificationAccess" -> reply.success(openSystemSettings(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    "openAppNotifications" -> reply.success(openSystemSettings(Settings.ACTION_APP_NOTIFICATION_SETTINGS))
                    "pullPayments" -> run(reply) { PaymentQueue.pull(activity) }
                    "ackPayments" -> run(reply) {
                        PaymentQueue.acknowledge(activity, call.argument<List<String>>("keys").orEmpty().toSet())
                        null
                    }
                    "ocr" -> {
                        val image = call.arguments as? ByteArray
                        if (image == null) reply.error("image_decode", null, null)
                        else run(reply) { ReceiptOcr.read(activity, image) }
                    }
                    "ocrShared" -> run(reply) {
                        val image = synchronized(sharedFileLock) {
                            if (sharedAvailable()) share.readFully() else null
                        }
                        if (image == null) null else {
                            ReceiptOcr.read(activity, image) + ("image" to image)
                        }
                    }
                    "ackShared" -> run(reply) {
                        synchronized(sharedFileLock) {
                            if (sharedAvailable() &&
                                call.argument<String>("fingerprint") == sha256Hex(share.readFully())) share.delete()
                        }
                        null
                    }
                    "dropShared" -> run(reply) { synchronized(sharedFileLock) { share.delete() }; null }
                    "setDaily" -> {
                        val minutes = call.argument<Number>("minute")?.toInt() ?: -1
                        LocalReminders.setDaily(activity, minutes)
                        reply.success(state())
                    }
                    "creditDays" -> {
                        LocalReminders.setCreditDays(activity,
                            call.argument<List<Number>>("days").orEmpty().map(Number::toInt))
                        reply.success(null)
                    }
                    else -> reply.notImplemented()
                }
            } catch (_: Exception) {
                reply.error("android_features", null, null)
            }
        }
    }

    private fun state() = mapOf(
        "paymentEnabled" to PaymentQueue.enabled(activity),
        "paymentAccess" to AndroidFeatures.notificationAccess(activity),
        "daily" to LocalReminders.daily(activity),
        "notices" to LocalReminders.notificationsAllowed(activity),
        "shared" to sharedAvailable(),
        "shareBusy" to staging,
        "shareFailed" to shareFailed,
    )

    private fun sharedAvailable(): Boolean =
        share.baseFile.isFile && System.currentTimeMillis() - share.baseFile.lastModified() < 86400000

    fun accept(intent: Intent?) {
        if (intent == null) return
        val action = when (intent.action) {
            WidgetRender.openAction -> {
                val target = intent.data ?: return
                val id = target.pathSegments.getOrNull(0)?.toIntOrNull() ?: return
                if (target.scheme != "ledger-widget" || target.authority != "open" ||
                    LedgerWidgets.owner(activity, id) == null) return
                "widget:$target"
            }
            AppWidgetManager.ACTION_APPWIDGET_CONFIGURE -> {
                val configuration = activity as? WidgetConfigurationActivity ?: return
                if (LedgerWidgets.owner(activity, configuration.widgetId) == null) return
                "widget-config:${configuration.widgetId}"
            }
            AndroidFeatures.quickAction -> "entry"
            AndroidFeatures.assetsAction -> "assets"
            AndroidFeatures.captureAction -> "capture"
            Intent.ACTION_SEND -> {
                if (intent.type?.startsWith("image/") != true) return
                val uri = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                }
                val selected = uri ?: intent.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.uri
                if (selected?.scheme != "content") return
                stageSelected(selected)
                "capture"
            }
            else -> return
        }
        launch = action
        if (activity !is WidgetConfigurationActivity) intent.action = Intent.ACTION_MAIN
        changed()
    }

    private fun stageSelected(uri: Uri) {
        if (staging) return
        staging = true
        shareFailed = false
        tasks.execute {
            val ok = runCatching {
                val image = readImage(uri).getValue("image")
                synchronized(sharedFileLock) {
                    val out = share.startWrite()
                    try {
                        out.write(image)
                        share.finishWrite(out)
                    } catch (error: Exception) {
                        share.failWrite(out)
                        throw error
                    }
                }
            }.isSuccess
            activity.runOnUiThread {
                staging = false
                shareFailed = !ok
                changed()
            }
        }
    }

    private fun run(reply: MethodChannel.Result, action: () -> Any?) {
        tasks.execute {
            try {
                val data = action()
                activity.runOnUiThread {
                    if (!closed) {
                        reply.success(data)
                    }
                }
            } catch (_: LinkageError) {
                activity.runOnUiThread { if (!closed) reply.error("ocr_unavailable", null, null) }
            } catch (_: Exception) {
                activity.runOnUiThread { if (!closed) reply.error("android_features", null, null) }
            }
        }
    }



    private fun openSystemSettings(action: String): Boolean = try {
        val intent = if (action == Settings.ACTION_APP_NOTIFICATION_SETTINGS && Build.VERSION.SDK_INT < 26)
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}"))
        else Intent(action).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        activity.startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    fun activate() {
        AndroidFeatures.updated = update
    }

    fun changed() {
        if (!closed) channel.invokeMethod("changed", null)
    }

    fun close() {
        closed = true
        if (AndroidFeatures.updated === update) AndroidFeatures.updated = null
        channel.setMethodCallHandler(null)
        tasks.shutdownNow()
    }
}
