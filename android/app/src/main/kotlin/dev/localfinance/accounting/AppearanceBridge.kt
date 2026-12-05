package dev.localfinance.accounting

import android.app.ActivityManager
import android.content.Context
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import org.json.JSONObject

private val ocrLicenseFiles = mapOf(
    "OCR notices" to "NOTICE",
    "PaddleOCR and PP-OCRv6" to "PaddleOCR-LICENSE",
    "ONNX Runtime" to "ONNXRuntime-LICENSE",
    "ONNX Runtime third-party notices" to "ONNXRuntime-ThirdPartyNotices",
    "OpenCV" to "OpenCV-LICENSE",
)

internal class MotionScaleBridge(context: Context, messenger: BinaryMessenger) :
    EventChannel.StreamHandler {
    private val resolver = context.contentResolver
    private val channel = EventChannel(messenger, "dev.localfinance.accounting/motion-scale")
    private val setting = Settings.Global.ANIMATOR_DURATION_SCALE
    private var events: EventChannel.EventSink? = null
    private val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
        override fun onChange(selfChange: Boolean) = publish()
    }

    init {
        channel.setStreamHandler(this)
    }

    private fun publish() {
        events?.success(Settings.Global.getFloat(resolver, setting, 1f).toDouble())
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        onCancel(null)
        events = sink
        resolver.registerContentObserver(Settings.Global.getUriFor(setting), false, observer)
        publish()
    }

    override fun onCancel(arguments: Any?) {
        if (events != null) resolver.unregisterContentObserver(observer)
        events = null
    }

    fun close() {
        onCancel(null)
        channel.setStreamHandler(null)
    }
}

internal fun appearanceBridge(activity: MainActivity, messenger: BinaryMessenger) =
    MethodChannel(
        messenger,
        "dev.localfinance.accounting/appearance",
        StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue(),
    ).also { channel ->
        channel.setMethodCallHandler { call, result ->
            try {
                val prefs = activity.getSharedPreferences("display_settings", Context.MODE_PRIVATE)
                when (call.method) {
                    "appearance" -> {
                        val accent = if (Build.VERSION.SDK_INT >= 31) {
                            activity.getColor(android.R.color.system_accent1_500).toUInt().toLong()
                        } else null
                        val lowMemory = activity.getSystemService(ActivityManager::class.java)?.isLowRamDevice ?: false
                        result.success(mapOf("accent" to accent, "lowMemory" to lowMemory))
                    }
                    "visualLoad" -> {
                        val raw = prefs.getString("preferences", null)
                        val enabled = runCatching { JSONObject(raw ?: "{}").optBoolean("haptics", true) }.getOrDefault(true)
                        activity.runOnUiThread {
                            activity.window.decorView.isHapticFeedbackEnabled = enabled
                            result.success(raw)
                        }
                    }
                    "visualSave" -> {
                        val raw = call.arguments as String
                        require(raw.length <= 65536)
                        val enabled = JSONObject(raw).optBoolean("haptics", true)
                        check(prefs.edit().putString("preferences", raw).commit())
                        widgetTasks.execute { LedgerWidgets.systemChanged(activity.applicationContext, null) }
                        activity.runOnUiThread {
                            activity.window.decorView.isHapticFeedbackEnabled = enabled
                            result.success(null)
                        }
                    }
                    "appInfo" -> {
                        val manager = activity.packageManager
                        @Suppress("DEPRECATION")
                        val info = if (Build.VERSION.SDK_INT >= 33) {
                            manager.getPackageInfo(activity.packageName, PackageManager.PackageInfoFlags.of(0))
                        } else manager.getPackageInfo(activity.packageName, 0)
                        @Suppress("DEPRECATION")
                        val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                        result.success(mapOf(
                            "version" to info.versionName,
                            "name" to activity.applicationInfo.loadLabel(manager).toString(),
                            "sdk" to Build.VERSION.SDK_INT,
                            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
                            "build" to code,
                            "package" to activity.packageName,
                            "minimumSdk" to activity.applicationInfo.minSdkVersion,
                        ))
                    }
                    "bundledLicenses" -> {
                        val notices = ocrLicenseFiles.mapValuesTo(mutableMapOf()) { (_, asset) ->
                            activity.assets.open("ocr/$asset").bufferedReader().use { it.readText() }
                        }
                        notices["Prism UI notices"] =
                            activity.assets.open("licenses/prism-ui-NOTICE").bufferedReader().use { it.readText() }
                        result.success(notices)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("appearance_settings", null, null)
            }
        }
    }
