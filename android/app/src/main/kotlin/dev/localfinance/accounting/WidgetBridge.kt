package dev.localfinance.accounting

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class WidgetConfigurationActivity : MainActivity() {
    internal val widgetId: Int
        get() = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        setResult(Activity.RESULT_CANCELED, widgetResult())
        super.onCreate(savedInstanceState)
        if (intent.action != AppWidgetManager.ACTION_APPWIDGET_CONFIGURE ||
            LedgerWidgets.owner(this, widgetId) == null) finish()
    }

    private fun widgetResult() = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)

    internal fun configured() {
        setResult(Activity.RESULT_OK, widgetResult())
        finish()
    }
}

internal class WidgetBridge(private val activity: MainActivity, messenger: BinaryMessenger) {
    private val context = activity.applicationContext
    private val channel = MethodChannel(messenger, WidgetRefresh.bridge)
    private var imageReply: MethodChannel.Result? = null
    private var closed = false
    private val notifyChanged: () -> Unit = {
        activity.runOnUiThread { if (!closed) channel.invokeMethod("changed", null) }
    }

    init {
        LedgerWidgets.listen(notifyChanged)
        channel.setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        try {
            when (call.method) {
                "pin" -> pin(call, reply)
                "status" -> reply.success(mapOf("state" to LedgerWidgets.status(context),
                    "supported" to LedgerWidgets.supportsPin(context),
                    "waiting" to LedgerWidgets.waiting(context),
                    "sdk" to android.os.Build.VERSION.SDK_INT))
                "check" -> reply.success(LedgerWidgets.acknowledgeUnknown(context))
                "pick" -> pick(reply)
                "configuration" -> reply.success((activity as? WidgetConfigurationActivity)?.widgetId)
                "closeConfiguration" -> {
                    (activity as? WidgetConfigurationActivity)?.finish()
                    reply.success(null)
                }
                else -> (if (call.method == "preview") previews else widgetTasks).execute {
                    try {
                        if (closed) return@execute
                        val result = work(call)
                        if (result == Unhandled) reply.notImplemented() else reply.success(result)
                    } catch (error: Exception) {
                        Log.w(widgetLog, "${call.method}:${error.javaClass.simpleName}")
                        reply.error("widget_operation_failed", null, null)
                    }
                }
            }
        } catch (error: Exception) {
            Log.w(widgetLog, "${call.method}:${error.javaClass.simpleName}")
            reply.error("widget_operation_failed", null, null)
        }
    }

    private object Unhandled

    private fun work(call: MethodCall): Any? = when (call.method) {
        "instances" -> LedgerWidgets.instances(context)
        "requests" -> LedgerWidgets.requests(context)
        "dirty" -> {
            LedgerWidgets.markDirty(context, notify = false)
            null
        }
        "publish" -> LedgerWidgets.publish(context, call.argument<Number>("generation")!!.toLong(),
            call.argument<String>("language")!!, call.argument<String>("snapshots")!!)
        "save" -> {
            val id = call.argument<Int>("id")!!
            val kind = requireNotNull(LedgerWidgets.owner(context, id))
            LedgerWidgets.save(context, id, LedgerWidgets.normalized(kind, call.argument("config")))
            if (activity is WidgetConfigurationActivity && activity.widgetId == id) {
                activity.runOnUiThread { activity.configured() }
            }
            null
        }
        "preview" -> {
            val kind = requireNotNull(WidgetKind.from(call.argument("kind")))
            val width = call.argument<Int>("width")!!.coerceIn(56, 640)
            val height = call.argument<Int>("height")!!.coerceIn(40, 640)
            val cfg = LedgerWidgets.normalized(kind, call.argument("config"))
            val data = LedgerWidgets.read(call.argument("data"))
            val language = call.argument<String>("language")?.takeIf { it in listOf("zh", "en") }
            val ctx = WidgetRender.localized(activity, language ?: LedgerWidgets.language(activity))
            val views = WidgetRender.build(ctx, kind, AppWidgetManager.INVALID_APPWIDGET_ID, width, height, cfg, data)
            WidgetRender.preview(ctx, views, width, height, thumbnail = call.argument<Boolean>("thumbnail") == true)
        }
        else -> Unhandled
    }

    private fun pin(call: MethodCall, reply: MethodChannel.Result) {
        val kind = requireNotNull(WidgetKind.from(call.argument("kind")))
        val config = LedgerWidgets.normalized(kind, call.argument("config"))
        val snapshot = LedgerWidgets.read(call.argument<String>("data")?.takeIf { it.length <= 24000 })
        widgetTasks.execute {
            val preview = try {
                val ctx = WidgetRender.localized(context)
                android.os.Bundle().apply {
                    putParcelable(AppWidgetManager.EXTRA_APPWIDGET_PREVIEW, WidgetRender.build(ctx, kind,
                        AppWidgetManager.INVALID_APPWIDGET_ID, kind.width, kind.height, config, snapshot))
                }
            } catch (error: RuntimeException) {
                Log.w(widgetLog, "pin-preview:${error.javaClass.simpleName}")
                null
            }
            activity.runOnUiThread {
                if (!closed) {
                    try {
                        reply.success(LedgerWidgets.pin(activity, kind, config, preview))
                    } catch (error: RuntimeException) {
                        Log.w(widgetLog, "pin-submit:${error.javaClass.simpleName}")
                        reply.error("widget_operation_failed", null, null)
                    }
                }
            }
        }
    }

    private fun pick(reply: MethodChannel.Result) {
        if (imageReply != null) {
            reply.error("busy", null, null)
            return
        }
        val request = Intent(Intent.ACTION_OPEN_DOCUMENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE)
        imageReply = reply
        try {
            activity.startActivityForResult(request, imageRequest)
        } catch (error: RuntimeException) {
            imageReply = null
            throw error
        }
    }

    fun picture(result: Int, data: Intent?) {
        val reply = imageReply ?: return
        imageReply = null
        val uri = data?.data?.takeIf { result == Activity.RESULT_OK && it.scheme == "content" }
        if (uri == null) {
            reply.success(null)
            return
        }
        widgetTasks.execute {
            try {
                reply.success(WidgetImages.import(context, uri))
            } catch (error: Exception) {
                Log.w(widgetLog, "image:${error.javaClass.simpleName}")
                reply.error("widget_image_failed", null, null)
            }
        }
    }

    fun onAppearanceChanged() {
        widgetTasks.execute { LedgerWidgets.systemChanged(context, null) }
    }

    fun close() {
        closed = true
        LedgerWidgets.unlisten(notifyChanged)
        imageReply?.success(null)
        imageReply = null
        channel.setMethodCallHandler(null)
    }

    companion object {
        private val previews = java.util.concurrent.Executors.newSingleThreadExecutor()
        const val imageRequest = 6240
    }
}
