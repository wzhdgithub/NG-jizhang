package dev.localfinance.accounting

import android.Manifest
import android.app.ActivityManager
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

open class MainActivity : FlutterActivity() {
    private var widgets: WidgetBridge? = null
    internal val widgetPinForeground get() = resumed && hasWindowFocus()
    private var appearanceChannel: MethodChannel? = null
    private var motionScale: MotionScaleBridge? = null
    private var ledgerChannel: MethodChannel? = null
    private var recurringChannel: MethodChannel? = null
    private var receiptChannel: MethodChannel? = null
    private var receiptPicker: ReceiptPicker? = null
    private var features: FeatureBridge? = null
    private var security: SecurityBridge? = null
    private var resumed = false
    private var documents: LedgerDocuments? = null
    private var updates: UpdateBridge? = null
    private var pendingNotification: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        publishTaskIdentity()
    }

    override fun setTaskDescription(taskDescription: ActivityManager.TaskDescription) {
        publishTaskIdentity()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        publishTaskIdentity()
        widgets?.onAppearanceChanged()
    }

    @Suppress("DEPRECATION")
    private fun publishTaskIdentity() {
        if (!isTaskRoot) return
        val label = applicationInfo.loadLabel(packageManager).toString()
        val background = getColor(R.color.ledger_task_surface)
        val description = when {
            Build.VERSION.SDK_INT >= 33 -> ActivityManager.TaskDescription.Builder()
                .setLabel(label)
                .setIcon(applicationInfo.icon)
                .setBackgroundColor(background)
                .build()
            Build.VERSION.SDK_INT >= 28 -> ActivityManager.TaskDescription(label, applicationInfo.icon, background)
            else -> ActivityManager.TaskDescription(label, BitmapFactory.decodeResource(resources, R.mipmap.ic_launcher), background)
        }
        super.setTaskDescription(description)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        security = SecurityBridge(this, messenger)
        documents = LedgerDocuments(this, messenger)
        updates = UpdateBridge(this, messenger)
        widgets = WidgetBridge(this, messenger)

        ledgerChannel = MethodChannel(messenger, "dev.localfinance.accounting/ledger-storage",
            StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue()).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "privateDirectory" -> {
                        runCatching { AppStorage.recover(applicationContext) }
                        result.success(noBackupFilesDir.absolutePath)
                    }
                    "stats" -> runCatching { AppStorage.stats(applicationContext) }.fold(
                        { result.success(it) }, { result.error("storage_unavailable", null, null) })
                    else -> result.notImplemented()
                }
            }
        }

        val picker = ReceiptPicker(this)
        receiptPicker = picker
        features = FeatureBridge(this, messenger, picker::images).also { it.accept(intent) }
        receiptChannel = MethodChannel(messenger, "dev.localfinance.accounting/receipt").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick" -> receiptPicker?.pick(result)
                    "pickBatch" -> receiptPicker?.pick(result, batch = true)
                    "nextBatchImage" -> receiptPicker?.next(result)
                    "cancelBatch" -> {
                        receiptPicker?.cancelBatch()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        recurringChannel = MethodChannel(messenger, RecurringJobs.channel).also { channel ->
            RecurringJobs.foregroundChannel = channel
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> {
                        try {
                            RecurringJobs.schedule(this, call.argument<Number>("next")?.toLong())
                            RecurringJobs.notifications(this, call.argument<Number>("notices")?.toInt() ?: 0)
                            result.success(null)
                        } catch (_: Exception) {
                            result.error("schedule_failed", null, null)
                        }
                    }
                    "requestNotifications" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            if (pendingNotification != null) {
                                result.error("busy", null, null)
                            } else {
                                pendingNotification = result
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 6207)
                            }
                        } else result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        appearanceChannel = appearanceBridge(this, messenger)
        motionScale = MotionScaleBridge(this, messenger)
    }

    override fun onNewIntent(intent: Intent) {
        setIntent(intent)
        super.onNewIntent(intent)
        features?.accept(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == WidgetBridge.imageRequest) widgets?.picture(resultCode, data)
        if (requestCode == UpdateBridge.permissionCode) updates?.permissionReturned()
        if (requestCode == ReceiptPicker.request) receiptPicker?.handle(resultCode, data?.data, data?.clipData)
        if (requestCode == LedgerDocuments.request) documents?.handle(resultCode, data?.data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 6207) {
            pendingNotification?.success(null)
            pendingNotification = null
            runCatching { LocalReminders.schedule(this) }
            features?.changed()
        }
    }

    override fun onPause() {
        resumed = false
        LedgerWidgets.foregroundChanged(this, false)
        security?.applyWindowPrivacy(true)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        RecurringJobs.foregroundChannel = recurringChannel
        features?.activate()
        LedgerWidgets.foregroundChanged(this, true)
        security?.applyWindowPrivacy(!hasWindowFocus())
        features?.changed()
    }

    override fun onUserLeaveHint() {
        security?.applyWindowPrivacy(true)
        super.onUserLeaveHint()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        security?.applyWindowPrivacy(!hasFocus || !resumed)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        widgets?.close()
        widgets = null
        updates?.close()
        updates = null
        documents?.close()
        documents = null
        security?.close()
        security = null
        if (RecurringJobs.foregroundChannel === recurringChannel) RecurringJobs.foregroundChannel = null
        pendingNotification?.success(null)
        pendingNotification = null
        receiptChannel?.setMethodCallHandler(null)
        recurringChannel?.setMethodCallHandler(null)
        receiptChannel = null
        recurringChannel = null
        features?.close()
        features = null
        receiptPicker?.close()
        receiptPicker = null
        appearanceChannel?.setMethodCallHandler(null)
        appearanceChannel = null
        motionScale?.close()
        motionScale = null
        ledgerChannel?.setMethodCallHandler(null)
        ledgerChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
