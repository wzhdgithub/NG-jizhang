package dev.localfinance.accounting

import android.app.ActivityManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var appearanceChannel: MethodChannel? = null
    private var ledgerChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        ledgerChannel = MethodChannel(messenger, "dev.localfinance.accounting/ledger-storage").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "privateDirectory") {
                    result.success(noBackupFilesDir.absolutePath)
                } else {
                    result.notImplemented()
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

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        appearanceChannel?.setMethodCallHandler(null)
        appearanceChannel = null
        ledgerChannel?.setMethodCallHandler(null)
        ledgerChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
