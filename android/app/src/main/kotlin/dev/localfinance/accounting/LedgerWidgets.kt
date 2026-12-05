package dev.localfinance.accounting

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.Executors

internal enum class WidgetKind(val key: String, val title: Int, val width: Int, val height: Int) {
    QUICK("quick", R.string.widget_title, 240, 64),
    CAPTURE("capture", R.string.widget_kind_capture, 144, 76),
    TODAY("today", R.string.widget_kind_today, 158, 152),
    MONTHLY("monthly", R.string.widget_kind_monthly, 300, 152),
    BUDGET("budget", R.string.widget_kind_budget, 158, 152),
    DIARY("diary", R.string.widget_kind_diary, 158, 152),
    TREND("trend", R.string.widget_kind_trend, 158, 152),
    ASSETS("assets", R.string.widget_kind_assets, 158, 152),
    CATEGORIES("categories", R.string.widget_kind_categories, 158, 152),
    RECENT("recent", R.string.widget_kind_recent, 300, 152),
    TOOLS("tools", R.string.widget_kind_tools, 300, 76),
    GOAL("goal", R.string.widget_kind_goal, 158, 152);

    val hasData get() = this != QUICK && this != CAPTURE && this != TOOLS

    fun component(context: Context) = ComponentName(context, when (this) {
        QUICK -> QuickEntryWidget::class.java
        CAPTURE -> CaptureWidget::class.java
        TODAY -> TodayWidget::class.java
        MONTHLY -> MonthlyWidget::class.java
        BUDGET -> BudgetWidget::class.java
        DIARY -> DiaryWidget::class.java
        TREND -> TrendWidget::class.java
        ASSETS -> AssetsWidget::class.java
        CATEGORIES -> CategoriesWidget::class.java
        RECENT -> RecentWidget::class.java
        TOOLS -> ToolsWidget::class.java
        GOAL -> GoalWidget::class.java
    })

    companion object {
        fun from(key: String?) = entries.firstOrNull { it.key == key }
    }
}

abstract class LedgerWidgetProvider private constructor(private val key: WidgetKind) : AppWidgetProvider() {
    constructor(key: String) : this(requireNotNull(WidgetKind.from(key)))

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        runWidgetWork { LedgerWidgets.update(context, key, ids, refresh = true) }

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, id: Int, options: Bundle
    ) = runWidgetWork { LedgerWidgets.update(context, key, intArrayOf(id), refresh = false) }

    override fun onDeleted(context: Context, ids: IntArray) = runWidgetWork {
        LedgerWidgets.delete(context, ids)
    }

    override fun onRestored(context: Context, oldIds: IntArray, newIds: IntArray) = runWidgetWork {
        LedgerWidgets.restore(context, key, oldIds, newIds)
    }
}

class CaptureWidget : LedgerWidgetProvider("capture")
class TodayWidget : LedgerWidgetProvider("today")
class MonthlyWidget : LedgerWidgetProvider("monthly")
class BudgetWidget : LedgerWidgetProvider("budget")
class DiaryWidget : LedgerWidgetProvider("diary")
class TrendWidget : LedgerWidgetProvider("trend")
class AssetsWidget : LedgerWidgetProvider("assets")
class CategoriesWidget : LedgerWidgetProvider("categories")
class RecentWidget : LedgerWidgetProvider("recent")
class ToolsWidget : LedgerWidgetProvider("tools")
class GoalWidget : LedgerWidgetProvider("goal")

class WidgetPinReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = runWidgetWork {
        LedgerWidgets.pinned(context, intent)
    }
}

class WidgetEventsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = runWidgetWork {
        LedgerWidgets.systemChanged(context, intent.action)
    }
}

internal const val widgetLog = "LedgerWidgets"
internal val widgetTasks = Executors.newSingleThreadExecutor()

private fun BroadcastReceiver.runWidgetWork(action: () -> Unit) {
    val pending = goAsync()
    widgetTasks.execute {
        try {
            action()
        } catch (error: Exception) {
            Log.w(widgetLog, "receiver:${error.javaClass.simpleName}")
        } finally {
            pending?.finish()
        }
    }
}

internal object LedgerWidgets {
    private const val activePin = "active_pin"
    private const val pinStatus = "pin_status"
    private const val generation = "generation"
    private const val pendingLifetime = 10 * 60 * 1000L
    private const val maxConfigLength = 4096
    private const val maxSnapshotLength = 24000

    private val listeners = java.util.concurrent.CopyOnWriteArraySet<() -> Unit>()

    fun listen(listener: () -> Unit) { listeners.add(listener) }
    fun unlisten(listener: () -> Unit) { listeners.remove(listener) }
    private fun notifyChanged() { listeners.forEach { it() } }

    fun pinDiagnostic(context: Context): String {
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val launcher = context.packageManager.resolveActivity(home,
            android.content.pm.PackageManager.MATCH_DEFAULT_ONLY)?.activityInfo?.packageName ?: "unknown"
        val audio = context.getSystemService(android.media.AudioManager::class.java)?.mode
        return "sdk=${Build.VERSION.SDK_INT} launcher=$launcher audioMode=$audio"
    }

    @Synchronized fun foregroundChanged(context: Context, foreground: Boolean) {
        val pending = active(context)
        if (!pending.has("token")) return
        if (!foreground) {
            prefs(context).edit().putString(activePin, pending.put("departed", true).toString()).apply()
        } else if (pending.optBoolean("departed") && status(context) == "submitted") {
            prefs(context).edit().putString(pinStatus, "unknown").apply()
            notifyChanged()
        }
        Log.d(widgetLog, "pin:foreground=$foreground ${pinDiagnostic(context)}")
    }

    private fun prefs(context: Context) = context.getSharedPreferences("ledger_widgets", Context.MODE_PRIVATE)
    private fun manager(context: Context) = AppWidgetManager.getInstance(context)

    fun language(context: Context): String {
        val raw = context.getSharedPreferences("display_settings", Context.MODE_PRIVATE)
            .getString("preferences", null)
        return when (read(raw).optString("language")) {
            "chinese" -> "zh"
            "english" -> "en"
            else -> if (context.resources.configuration.locales[0].language == "zh") "zh" else "en"
        }
    }

    fun read(raw: String?): JSONObject = try {
        JSONObject(raw ?: "{}")
    } catch (_: org.json.JSONException) {
        JSONObject()
    }

    fun ids(context: Context): Map<Int, WidgetKind> = buildMap {
        for (kind in WidgetKind.entries) {
            for (id in manager(context).getAppWidgetIds(kind.component(context))) put(id, kind)
        }
    }

    fun owner(context: Context, id: Int): WidgetKind? {
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) return null
        val provider = manager(context).getAppWidgetInfo(id)?.provider ?: return null
        return WidgetKind.entries.firstOrNull { it.component(context) == provider }
    }

    fun config(context: Context, kind: WidgetKind, id: Int): JSONObject =
        read(prefs(context).getString("config_$id", null)).put("kind", kind.key)

    fun instances(context: Context): String = JSONObject().apply {
        val manager = manager(context)
        for ((id, kind) in ids(context)) {
            val (width, height) = WidgetRender.currentSize(context, kind, manager.getAppWidgetOptions(id))
            put(id.toString(), config(context, kind, id).put("width", width).put("height", height))
        }
    }.toString()

    fun supportsPin(context: Context): Boolean =
        Build.VERSION.SDK_INT >= 26 && manager(context).isRequestPinAppWidgetSupported

    private fun active(context: Context): JSONObject {
        val stored = read(prefs(context).getString(activePin, null))
        val age = SystemClock.elapsedRealtime() - stored.optLong("started", Long.MAX_VALUE)
        return if (age in 0..pendingLifetime) stored else JSONObject()
    }

    fun waiting(context: Context) = active(context).has("token")

    fun status(context: Context): String {
        val store = prefs(context)
        val state = store.getString(pinStatus, "idle") ?: "idle"
        return when {
            state == "submitted" && !waiting(context) -> "unknown"
            state == "added" && owner(context, store.getInt("pin_instance", AppWidgetManager.INVALID_APPWIDGET_ID)) == null ->
                "idle"
            else -> state
        }
    }

    // Called on the Activity thread since Android requires its foreground UID.
    @Synchronized fun pin(activity: MainActivity, kind: WidgetKind, config: JSONObject, preview: Bundle?): String {
        val preferences = prefs(activity)
        if (active(activity).has("token")) return status(activity)
        val check = when {
            !activity.widgetPinForeground -> "foreground"
            !supportsPin(activity) -> "unsupported"
            else -> null
        }
        if (check != null) {
            preferences.edit().putString(pinStatus, check).apply()
            return check
        }
        val token = UUID.randomUUID().toString()
        val intent = Intent(activity, WidgetPinReceiver::class.java)
            .setData(android.net.Uri.Builder().scheme("ledger-widget-pin").authority(token).build())
        val callback = PendingIntent.getBroadcast(activity, 0, intent,
            PendingIntent.FLAG_ONE_SHOT or if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
        val record = JSONObject().put("token", token).put("started", SystemClock.elapsedRealtime())
            .put("config", config).put("kind", kind.key)
        // Set state before submission so a fast launcher callback can validate the token.
        if (!preferences.edit().putString(activePin, record.toString())
                .putString(pinStatus, "submitted").commit()) {
            callback.cancel()
            return "failed"
        }
        val status = try {
            if (Build.VERSION.SDK_INT >= 26 &&
                manager(activity).requestPinAppWidget(kind.component(activity), preview, callback)) "submitted"
            else "rejected"
        } catch (error: RuntimeException) {
            Log.w(widgetLog, "pin:${error.javaClass.simpleName} ${pinDiagnostic(activity)}")
            "failed"
        }
        if (status != "submitted") {
            callback.cancel()
            preferences.edit().remove(activePin).putString(pinStatus, status).apply()
        }
        Log.i(widgetLog, "pin:$status type=${kind.key} ${pinDiagnostic(activity)}")
        return status
    }

    @Synchronized fun acknowledgeUnknown(context: Context): String {
        val preferences = prefs(context)
        val status = status(context)
        if (status == "submitted" || status == "unknown") {
            val retired = active(context).optJSONObject("config")?.optString("image").orEmpty()
            preferences.edit().remove(activePin).putString(pinStatus, "unknown").apply()
            pruneImages(context, setOf(retired))
            return "unknown"
        }
        return status
    }

    @Synchronized fun pinned(context: Context, intent: Intent) {
        val record = active(context)
        if (record.optString("token").isEmpty() || record.optString("token") != intent.data?.authority) return
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val kind = owner(context, id)
        val preferences = prefs(context)
        if (kind == null || record.optString("kind") != kind.key) {
            Log.w(widgetLog, "pin:unverified callback sdk=${Build.VERSION.SDK_INT}")
            preferences.edit().remove(activePin).putString(pinStatus, "unknown").apply()
            notifyChanged()
            return
        }
        val config = record.getJSONObject("config")
        check(preferences.edit().remove(activePin).putString(pinStatus, "added")
            .putInt("pin_instance", id).putString("config_$id", config.toString()).remove("data_$id").commit())
        bump(context)
        update(context, kind, intArrayOf(id), refresh = true)
        pruneImages(context)
        Log.i(widgetLog, "pin:added type=${kind.key}")
    }

    fun normalized(kind: WidgetKind, raw: String?): JSONObject {
        require(raw == null || raw.length <= maxConfigLength)
        val from = read(raw)
        val clean = JSONObject().put("kind", kind.key)
        val enums = mapOf(
            "theme" to setOf("dynamic", "plain", "dark", "soft", "glass", "image"),
            "mode" to setOf("system", "light", "dark"),
            "period" to setOf("week", "month", "year"),
            "tap" to setOf("default", "expense", "income", "capture", "transfer", "manage", "none"),
        )
        for ((key, values) in enums) if (from.optString(key) in values) clean.put(key, from.optString(key))
        for (key in listOf("book", "currency", "budget", "wallet", "target", "goal", "image")) {
            if (!from.isNull(key)) {
                val value = from.optString(key)
                if (value.isNotBlank() && value.length <= 120 &&
                    (key != "image" || WidgetImages.valid(value))) clean.put(key, value)
            }
        }
        if (from.has("tint")) clean.put("tint", from.optLong("tint"))
        clean.put("opacity", from.optInt("opacity", 100).coerceIn(50, 100))
        clean.put("hidden", from.optBoolean("hidden", false))
        for (key in listOf("cropX", "cropY", "zoom")) {
            if (from.has(key)) clean.put(key, from.optInt(key).coerceIn(
                if (key == "zoom") 100 else 0, if (key == "zoom") 300 else 100))
        }
        return clean
    }

    @Synchronized fun save(context: Context, id: Int, config: JSONObject) {
        val kind = requireNotNull(owner(context, id))
        require(kind.key == config.optString("kind"))
        val old = this.config(context, kind, id)
        val scopes = listOf("book", "currency", "period", "budget", "wallet", "target", "goal")
        val dataChanged = old.optBoolean("hidden") != config.optBoolean("hidden") ||
            scopes.any { old.optString(it) != config.optString(it) }
        val store = prefs(context)
        val edit = store.edit().putString("config_$id", config.toString())
        if (dataChanged) edit.remove("data_$id")
        check(edit.commit())
        val needsData = kind.hasData && (dataChanged || !store.contains("data_$id"))
        update(context, kind, intArrayOf(id), refresh = needsData)
        if (!needsData) notifyChanged()
        pruneImages(context, setOf(old.optString("image")))
    }

    @Synchronized fun delete(context: Context, ids: IntArray) {
        val store = prefs(context)
        val formerImages = ids.map { read(store.getString("config_$it", null)).optString("image") }.toSet()
        val edit = store.edit()
        for (id in ids) edit.remove("config_$id").remove("data_$id")
        edit.apply()
        bump(context)
        pruneImages(context, formerImages)
        WidgetRefresh.reconcile(context)
        notifyChanged()
    }

    @Synchronized fun restore(context: Context, kind: WidgetKind, oldIds: IntArray, newIds: IntArray) {
        val preferences = prefs(context)
        val configs = oldIds.map { preferences.getString("config_$it", null) }
        val edit = preferences.edit()
        for (id in oldIds) edit.remove("config_$id").remove("data_$id")
        for ((id, value) in newIds.zip(configs)) if (value != null) edit.putString("config_$id", value)
        edit.apply()
        bump(context)
        update(context, kind, newIds, refresh = true)
    }

    @Synchronized fun markDirty(context: Context, notify: Boolean = true) {
        if (!hasVisibleData(context)) {
            WidgetRefresh.reconcile(context)
            if (notify) notifyChanged()
            return
        }
        bump(context)
        WidgetRefresh.request(context)
        if (notify) notifyChanged()
    }

    private fun bump(context: Context) {
        val store = prefs(context)
        store.edit().putLong(generation, store.getLong(generation, 0) + 1).apply()
    }

    @Synchronized fun requests(context: Context): Map<String, Any> {
        val configs = JSONObject()
        val store = prefs(context)
        val stale = store.getLong("published_generation", -1) != store.getLong(generation, 0) ||
            store.getString("snapshot_day", null) != widgetDay()
        if (stale && !amountsHidden(context)) for ((id, kind) in ids(context)) if (kind.hasData) {
            val config = config(context, kind, id)
            if (!config.optBoolean("hidden")) configs.put(id.toString(), config)
        }
        return mapOf("configs" to configs.toString(),
            "language" to language(context), "generation" to prefs(context).getLong(generation, 0))
    }

    @Synchronized fun publish(context: Context, version: Long, language: String, raw: String, background: Boolean = false): Boolean {
        val store = prefs(context)
        if (version != store.getLong(generation, 0) || language != language(context)) return false
        val snapshots = JSONObject(raw)
        val widgets = ids(context).filterValues { it.hasData }
        val edit = store.edit()
        val forbidden = amountsHidden(context)
        for ((id, _) in widgets) {
            val snapshot = snapshots.optJSONObject(id.toString())
            val perWidgetHidden = read(store.getString("config_$id", null)).optBoolean("hidden")
            val bounded = if (forbidden || perWidgetHidden) null else snapshot?.toString()?.takeIf { it.length <= maxSnapshotLength }
            if (bounded == null) edit.remove("data_$id") else edit.putString("data_$id", bounded)
        }
        edit.putString("snapshot_day", widgetDay()).putLong("published_generation", version).apply()
        widgets.entries.groupBy({ it.value }, { it.key }).forEach { (kind, ids) ->
            update(context, kind, ids.toIntArray(), refresh = false)
        }
        if (!background) WidgetRefresh.reconcile(context, published = true)
        return true
    }

    fun hasVisibleData(context: Context): Boolean = !amountsHidden(context) &&
        ids(context).any { (id, kind) -> kind.hasData && !config(context, kind, id).optBoolean("hidden") }

    fun amountsHidden(context: Context): Boolean {
        val security = SecurityVault(context)
        return security.enabled || security.hideAmounts
    }

    @Synchronized fun systemChanged(context: Context, action: String?) {
        val store = prefs(context)
        if (amountsHidden(context) || action in setOf(Intent.ACTION_TIME_CHANGED,
                Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_LOCALE_CHANGED, Intent.ACTION_MY_PACKAGE_REPLACED)) {
            val edit = store.edit()
            for (key in store.all.keys) if (key.startsWith("data_")) edit.remove(key)
            edit.apply()
        }
        val widgets = ids(context)
        val edit = store.edit()
        for (key in store.all.keys) {
            val id = key.substringAfter('_', "").toIntOrNull() ?: continue
            if ((key.startsWith("config_") || key.startsWith("data_")) && id !in widgets) edit.remove(key)
        }
        if (!active(context).has("token") || action == Intent.ACTION_BOOT_COMPLETED) {
            edit.remove(activePin)
            if (store.getString(pinStatus, null) == "submitted") edit.putString(pinStatus, "unknown")
        }
        edit.apply()
        for ((kind, ids) in widgets.entries.groupBy({ it.value }, { it.key })) {
            update(context, kind, ids.toIntArray(), refresh = false)
        }
        pruneImages(context)
        markDirty(context)
        WidgetRefresh.reconcile(context)
    }

    @Synchronized fun update(context: Context, kind: WidgetKind, ids: IntArray, refresh: Boolean) {
        val host = manager(context)
        val store = prefs(context)
        val fresh = store.getString("snapshot_day", null) == widgetDay()
        for (id in ids) {
            try {
                val options = host.getAppWidgetOptions(id)
                val config = config(context, kind, id)
                val data = read(if (fresh) store.getString("data_$id", null) else null)
                host.updateAppWidget(id, WidgetRender.host(context, kind, id, options, config, data))
            } catch (error: RuntimeException) {
                Log.w(widgetLog, "render:${error.javaClass.simpleName} type=${kind.key}")
                try {
                    host.updateAppWidget(id, WidgetRender.fallback(context, kind, id))
                } catch (fallback: RuntimeException) {
                    Log.w(widgetLog, "fallback:${fallback.javaClass.simpleName} type=${kind.key}")
                }
            }
        }
        if (refresh) {
            if (kind.hasData) {
                bump(context)
                if (hasVisibleData(context)) WidgetRefresh.request(context)
                WidgetRefresh.reconcile(context)
            }
            notifyChanged()
        }
    }

    private fun pruneImages(context: Context, retired: Set<String> = emptySet()) {
        val used = ids(context).mapNotNull { (id, kind) ->
            config(context, kind, id).optString("image").takeIf(WidgetImages::valid)
        }.toMutableSet()
        active(context).optJSONObject("config")?.optString("image")?.let { used.add(it) }
        WidgetImages.prune(context, used, retired)
    }
}
