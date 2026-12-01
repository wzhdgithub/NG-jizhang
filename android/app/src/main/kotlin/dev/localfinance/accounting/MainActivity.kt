package dev.localfinance.accounting

import android.Manifest
import android.app.ActivityManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var appearanceChannel: MethodChannel? = null
    private var ledgerChannel: MethodChannel? = null
    private var recurringChannel: MethodChannel? = null
    private var receiptChannel: MethodChannel? = null
    private var receiptPicker: ReceiptPicker? = null
    private var features: FeatureBridge? = null
    private var security: SecurityBridge? = null
    private var resumed = false
    private var documents: LedgerDocuments? = null
    private var pendingNotification: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        security = SecurityBridge(this, messenger)
        documents = LedgerDocuments(this, messenger)

        ledgerChannel = MethodChannel(messenger, "dev.localfinance.accounting/ledger-storage").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "privateDirectory") {
                    result.success(noBackupFilesDir.absolutePath)
                } else {
                    result.notImplemented()
                }
            }
        }

        val picker = ReceiptPicker(this)
        receiptPicker = picker
        features = FeatureBridge(this, messenger, picker::images).also { it.accept(intent) }
        receiptChannel = MethodChannel(messenger, "dev.localfinance.accounting/receipt").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "pick") receiptPicker?.pick(result)
                else result.notImplemented()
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

        appearanceChannel = MethodChannel(messenger, "dev.localfinance.accounting/appearance").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "appearance") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val accent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    getColor(android.R.color.system_accent1_500)
                } else {
                    null
                }
                val lowMemory = getSystemService(ActivityManager::class.java)?.isLowRamDevice ?: false
                result.success(mapOf("accent" to accent?.toUInt()?.toLong(), "lowMemory" to lowMemory))
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        setIntent(intent)
        super.onNewIntent(intent)
        features?.accept(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == ReceiptPicker.request) receiptPicker?.handle(resultCode, data?.data)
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
        security?.applyWindowPrivacy(true)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        resumed = true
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
        ledgerChannel?.setMethodCallHandler(null)
        ledgerChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
