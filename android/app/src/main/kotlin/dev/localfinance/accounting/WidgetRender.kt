package dev.localfinance.accounting

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.FrameLayout
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.math.BigDecimal
import java.text.NumberFormat
import java.util.Locale
import kotlin.math.roundToInt

internal object WidgetRender {
    const val openAction = "dev.localfinance.accounting.WIDGET_OPEN"
    private val toolLabels = mapOf(
        "expense" to R.string.widget_action_expense,
        "income" to R.string.widget_action_income,
        "capture" to R.string.widget_action_capture,
        "transfer" to R.string.widget_action_transfer,
    )
    private val toolIcons = mapOf(
        "expense" to R.drawable.widget_icon_expense,
        "income" to R.drawable.widget_icon_income,
        "capture" to R.drawable.widget_icon_capture,
        "transfer" to R.drawable.widget_icon_transfer,
    )

    fun localized(context: Context): Context = context.createConfigurationContext(
        Configuration(context.resources.configuration).apply {
            setLocale(Locale.forLanguageTag(LedgerWidgets.language(context)))
        }
    )

    fun host(context: Context, kind: WidgetKind, id: Int, options: Bundle, cfg: JSONObject, data: JSONObject): RemoteViews {
        val ctx = localized(context)
        fun views(w: Int, h: Int) = build(ctx, kind, id, w, h, cfg, data)
        val minW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 } ?: kind.width
        val minH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT).takeIf { it > 0 } ?: kind.height
        val maxW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH).takeIf { it > 0 } ?: minW
        val maxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).takeIf { it > 0 } ?: minH
        if (Build.VERSION.SDK_INT >= 31) {
            val sizes = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                .orEmpty().filter { it.width > 0 && it.height > 0 }.distinct()
            if (sizes.isNotEmpty()) {
                // Phones normally report two orientations. Keep binder cost bounded on other hosts.
                val ordered = sizes.sortedBy { it.width * it.height }
                return RemoteViews(listOf(ordered.first(), ordered.last()).distinct().associateWith {
                    views(it.width.toInt(), it.height.toInt())
                })
            }
        }
        return if (maxW == minW && maxH == minH) views(minW, minH)
        else RemoteViews(views(maxW, minH), views(minW, maxH))
    }

    fun fallback(context: Context, kind: WidgetKind, id: Int): RemoteViews =
        build(localized(context), kind, id, kind.width, kind.height, JSONObject(), JSONObject())

    fun preview(context: Context, views: RemoteViews, width: Int, height: Int): ByteArray {
        val density = context.resources.displayMetrics.density
        val w = (width * density).roundToInt()
        val h = (height * density).roundToInt()
        val view = views.apply(context, FrameLayout(context))
        view.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
        view.layout(0, 0, w, h)
        val ratio = minOf(1f, 720f / maxOf(w, h))
        val image = Bitmap.createBitmap((w * ratio).roundToInt(), (h * ratio).roundToInt(), Bitmap.Config.ARGB_8888)
        try {
            val canvas = Canvas(image)
            canvas.scale(ratio, ratio)
            view.draw(canvas)
            return ByteArrayOutputStream().use {
                image.compress(Bitmap.CompressFormat.PNG, 100, it)
                it.toByteArray()
            }
        } finally {
            image.recycle()
        }
    }

    fun build(ctx: Context, kind: WidgetKind, id: Int, width: Int, height: Int, cfg: JSONObject, data: JSONObject): RemoteViews {
        val sizeW = width.coerceIn(56, 640)
        val sizeH = height.coerceIn(40, 640)
        val phoneFont = ctx.resources.configuration.fontScale.coerceIn(.85f, 2.0f)
        val wide = sizeW >= 220
        val short = sizeH < 100
        val palette = WidgetGraphics.palette(ctx, kind, cfg)
        val views = RemoteViews(ctx.packageName, R.layout.widget_ledger)
        val root = R.id.widget_content
        views.removeAllViews(root)
        val live = id != AppWidgetManager.INVALID_APPWIDGET_ID
        val padding = ctx.resources.displayMetrics.density * if (short) 5 else if (wide) 14 else 10
        val hidden = cfg.optBoolean("hidden") || LedgerWidgets.amountsHidden(ctx)
        fun section(layout: Int) = RemoteViews(ctx.packageName, layout)
        val language = Locale.forLanguageTag(LedgerWidgets.language(ctx))
        val limit = if (wide) 24 else 15
        fun textValue(value: String, size: Float = 30f) {
            val step = (size - ((value.length - limit).coerceAtLeast(0) * 1.08f)).coerceAtLeast(11f)
            val label = section(R.layout.widget_value)
            label.setTextViewText(R.id.widget_value, value)
            label.setTextColor(R.id.widget_value, palette.ink)
            label.setTextViewTextSize(R.id.widget_value, TypedValue.COMPLEX_UNIT_SP, step)
            views.addView(root, label)
        }
        fun caption(parent: RemoteViews, slot: Int, value: String, color: Int = palette.muted, size: Float = 11f) {
            if (value.isBlank()) return
            val line = section(R.layout.widget_caption)
            line.setTextViewText(R.id.widget_caption, value)
            line.setTextColor(R.id.widget_caption, color)
            line.setTextViewTextSize(R.id.widget_caption, TypedValue.COMPLEX_UNIT_SP, size)
            parent.addView(slot, line)
        }
        fun money(key: String, source: JSONObject = data): String {
            val minor = source.optString(key).toBigIntegerOrNull() ?: return ""
            val scale = source.optInt("scale", data.optInt("scale")).coerceIn(0, 6)
            val currency = source.optString("currency", data.optString("currency", "CNY"))
            val format = NumberFormat.getNumberInstance(language).apply {
                maximumFractionDigits = scale
                minimumFractionDigits = scale
            }
            val unit = if (currency == "CNY") "¥" else "$currency "
            val sign = if (minor.signum() < 0) "−" else ""
            return sign + unit + format.format(BigDecimal(minor.abs(), scale))
        }
        fun percent(value: Double): String = NumberFormat.getPercentInstance(language).apply {
            maximumFractionDigits = 1
        }.format(value)
        fun graph(parent: RemoteViews, slot: Int, bitmap: Bitmap, content: String, isRing: Boolean = false) {
            val chart = section(if (isRing) R.layout.widget_ring else R.layout.widget_graph)
            chart.setImageViewBitmap(R.id.widget_graph, bitmap)
            chart.setContentDescription(R.id.widget_graph, content)
            parent.addView(slot, chart)
        }
        fun progress() {
            if (!data.has("progress")) return
            val value = data.optDouble("progress", 0.0)
            graph(views, root, WidgetGraphics.progress(sizeW - 20, value, palette), percent(value))
        }
        val title = if (hidden) ctx.getString(kind.title) else
            data.optString("title").takeIf { it.isNotBlank() } ?: ctx.getString(kind.title)
        views.setImageViewBitmap(R.id.widget_background, WidgetGraphics.background(ctx, sizeW, sizeH, cfg, palette))
        views.setViewPadding(R.id.widget_body, padding.roundToInt(), padding.roundToInt(),
            padding.roundToInt(), padding.roundToInt())
        views.setTextViewText(R.id.widget_heading, title)
        views.setTextColor(R.id.widget_heading, palette.ink)
        if (short) views.setTextViewTextSize(R.id.widget_heading, TypedValue.COMPLEX_UNIT_SP, 11f)
        val defaultTap = when (kind) {
            WidgetKind.QUICK -> "entry"
            WidgetKind.TODAY, WidgetKind.DIARY, WidgetKind.TOOLS -> "expense"
            WidgetKind.CAPTURE -> "capture"
            WidgetKind.ASSETS -> "assets"
            WidgetKind.BUDGET -> "budget"
            WidgetKind.RECENT -> "recent"
            WidgetKind.GOAL -> "manage"
            else -> "statistics"
        }
        val tap = cfg.optString("tap", "default").let { if (it == "default") defaultTap else it }
        if (live && tap != "none") views.setOnClickPendingIntent(R.id.widget_root, link(ctx, id, tap, cfg))
        if (!kind.hasData) {
            views.setViewVisibility(R.id.widget_heading, View.GONE)
            val actions = when (kind) {
                WidgetKind.QUICK -> listOf("entry", "capture")
                WidgetKind.CAPTURE -> listOf("capture")
                else -> toolIcons.keys.toList()
            }
            val row = section(R.layout.widget_columns)
            for (action in actions) {
                val tool = section(R.layout.widget_tool)
                val label = ctx.getString(if (action == "entry") R.string.widget_record else toolLabels.getValue(action))
                tool.setTextViewText(R.id.widget_tool_name, label)
                tool.setTextColor(R.id.widget_tool_name, palette.ink)
                tool.setImageViewResource(R.id.widget_tool_icon,
                    if (action == "entry") R.drawable.widget_icon_income else toolIcons.getValue(action))
                tool.setInt(R.id.widget_tool_icon, "setColorFilter", palette.accent)
                if (live) tool.setOnClickPendingIntent(R.id.widget_tool, link(ctx, id, action, cfg))
                row.addView(R.id.widget_columns, tool)
            }
            views.addView(root, row)
            return views
        }
        val add = kind == WidgetKind.TODAY && sizeH >= 115 && phoneFont <= 1.5
        if ((!hidden && wide && sizeH >= 135 && kind != WidgetKind.RECENT) || add) {
            views.setViewVisibility(R.id.widget_footer, View.VISIBLE)
            views.setViewVisibility(R.id.widget_add, if (add) View.VISIBLE else View.GONE)
            views.setTextViewText(R.id.widget_scope, if (hidden) "" else data.optString("scope"))
            views.setTextColor(R.id.widget_scope, palette.muted)
            views.setTextColor(R.id.widget_add, palette.accent)
            if (live && add) views.setOnClickPendingIntent(R.id.widget_add, link(ctx, id, "expense", cfg))
        }
        if (hidden || data.length() == 0 || data.has("empty")) {
            caption(views, root, when {
                hidden -> ctx.getString(R.string.widget_hidden)
                data.has("empty") -> data.optString("empty")
                else -> ctx.getString(R.string.widget_loading)
            })
            return views
        }
        val normalSize = if (short || phoneFont > 1.45) 19f else if (wide) 33f else 28f
        when (kind) {
            WidgetKind.TODAY -> {
                textValue(money("value"), normalSize)
                caption(views, root, data.optString("subtitle"))
                if (!add && !wide && sizeH >= 110) caption(views, root, data.optString("scope"))
            }
            WidgetKind.MONTHLY -> {
                val metrics = data.optJSONArray("metrics").objects()
                if (wide) {
                    val row = section(R.layout.widget_columns)
                    for (metric in metrics) {
                        val column = section(R.layout.widget_metric)
                        val value = money("value", metric)
                        column.setTextViewText(R.id.widget_metric_label, metric.optString("label"))
                        column.setTextViewText(R.id.widget_metric_value, value)
                        column.setTextViewTextSize(R.id.widget_metric_value, TypedValue.COMPLEX_UNIT_SP,
                            (20f - (value.length - sizeW / 27).coerceAtLeast(0)).coerceAtLeast(10f))
                        column.setTextColor(R.id.widget_metric_label, palette.muted)
                        column.setTextColor(R.id.widget_metric_value, palette.ink)
                        row.addView(R.id.widget_columns, column)
                    }
                    views.addView(root, row)
                } else {
                    for (metric in metrics) caption(views, root, "${metric.optString("label")}  ${money("value", metric)}")
                }
                if (sizeH >= 130 && phoneFont < 1.35) progress()
            }
            WidgetKind.BUDGET -> {
                textValue(money("value"), normalSize)
                caption(views, root, data.optString("subtitle"))
                if (sizeH >= 110) progress()
                caption(views, root, "${data.optString("progressLabel")} ${percent(data.optDouble("progress", 0.0))} · ${money("secondary")}")
            }
            WidgetKind.DIARY -> {
                textValue(data.optString("headline"), normalSize)
                caption(views, root, "${data.optString("subtitle")} · ${data.optString("status")}")
                if (sizeH >= 132 && phoneFont < 1.45) {
                    val days = data.optJSONArray("days").objects()
                    caption(views, root, days.joinToString("  ") {
                        "${it.optString("label")}${if (it.optBoolean("checked")) "✓" else "·"}"
                    }, palette.accent, if (wide) 14f else 10f)
                }
            }
            WidgetKind.TREND, WidgetKind.ASSETS -> {
                textValue(money("value"), normalSize)
                val values = data.optJSONArray("chart").numbers()
                if (values.isNotEmpty() && sizeH >= 114 && phoneFont < 1.5) {
                    val chartSize = ((sizeH - 93) * .68f).roundToInt().coerceIn(18, 75)
                    val amount = data.optString("value").toBigIntegerOrNull()
                    val description = data.optString("subtitle") + ": " + money("secondary")
                    graph(views, root, WidgetGraphics.trend(sizeW - 22, chartSize, values,
                        kind == WidgetKind.ASSETS, palette), description)
                    val ticks = data.optJSONArray("ticks")
                    if (wide && sizeH >= 150 && ticks != null && ticks.length() > 1 && amount != null) {
                        caption(views, root, "${ticks.optString(0)}   ···   ${ticks.optString(ticks.length() - 1)}")
                    }
                }
                caption(views, root, "${data.optString("subtitle")}  ${money("secondary")}")
            }
            WidgetKind.CATEGORIES -> {
                val slices = data.optJSONArray("slices").objects()
                val shares = slices.map { it.optDouble("share", 0.0) }
                val descriptions = slices.zip(shares).map { (slice, share) ->
                    "${slice.optString("label")} ${percent(share)}"
                }
                if (wide || sizeW >= 140 && sizeH >= 126 && phoneFont < 1.3) {
                    val row = section(R.layout.widget_columns)
                    val legend = section(R.layout.widget_legend)
                    val size = minOf(sizeW / 3, sizeH - 48, 100).coerceAtLeast(24)
                    graph(row, R.id.widget_columns, WidgetGraphics.ring(size, shares, palette),
                        descriptions.joinToString(" · "), isRing = true)
                    descriptions.forEachIndexed { index, label ->
                        caption(legend, root, "● $label", WidgetGraphics.sliceColor(palette, index))
                    }
                    row.addView(R.id.widget_columns, legend)
                    views.addView(root, row)
                } else descriptions.forEach { caption(views, root, it) }
            }
            WidgetKind.RECENT -> {
                val rows = data.optJSONArray("rows").objects()
                val room = ((sizeH - 32 - 8 * (phoneFont - 1)) / 48).toInt().coerceIn(1, 7)
                for (bill in rows.take(room)) {
                    val row = section(R.layout.widget_bill)
                    row.setTextViewText(R.id.widget_bill_name, bill.optString("title"))
                    row.setTextViewText(R.id.widget_bill_date, bill.optString("subtitle"))
                    row.setTextViewText(R.id.widget_bill_amount, money("value", bill))
                    row.setTextColor(R.id.widget_bill_name, palette.ink)
                    row.setTextColor(R.id.widget_bill_date, palette.muted)
                    row.setTextColor(R.id.widget_bill_amount, palette.ink)
                    if (live) row.setOnClickPendingIntent(R.id.widget_bill, link(ctx, id, "detail", cfg, bill.optString("id")))
                    views.addView(root, row)
                }
            }
            WidgetKind.GOAL -> {
                val value = data.optDouble("progress", 0.0)
                if (wide && sizeH >= 120 && phoneFont < 1.4) {
                    val row = section(R.layout.widget_columns)
                    val text = section(R.layout.widget_legend)
                    val headline = section(R.layout.widget_value)
                    val amount = money("value")
                    headline.setTextViewText(R.id.widget_value, amount)
                    headline.setTextColor(R.id.widget_value, palette.ink)
                    headline.setTextViewTextSize(R.id.widget_value, TypedValue.COMPLEX_UNIT_SP,
                        (28f - (amount.length - 11).coerceAtLeast(0)).coerceAtLeast(11f))
                    text.addView(root, headline)
                    caption(text, root, "${data.optString("subtitle")} ${money("secondary")}")
                    caption(text, root, "${data.optString("targetLabel")} ${money("target")}")
                    row.addView(R.id.widget_columns, text)
                    graph(row, R.id.widget_columns, WidgetGraphics.ring(minOf(95, sizeH - 48),
                        listOf(value), palette, goal = true), percent(value), isRing = true)
                    views.addView(root, row)
                } else {
                    textValue(money("value"), normalSize)
                    caption(views, root, "${data.optString("subtitle")} ${money("secondary")}")
                    if (sizeH >= 116) progress()
                    caption(views, root, "${percent(value)} · ${money("target")}")
                }
            }
            else -> Unit
        }
        return views
    }

    private fun link(context: Context, id: Int, action: String, config: JSONObject, bill: String? = null): PendingIntent {
        val target = Uri.Builder().scheme("ledger-widget").authority("open")
            .appendPath(id.toString()).appendPath(action)
        if (bill != null) target.appendQueryParameter("bill", bill)
        config.optString("book").takeIf { it.isNotBlank() }?.let { target.appendQueryParameter("book", it) }
        return PendingIntent.getActivity(context, 0, entryIntent(context, openAction).setData(target.build()),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }
}

private fun JSONArray?.objects(): List<JSONObject> =
    if (this == null) emptyList() else (0 until length()).mapNotNull(::optJSONObject)
private fun JSONArray?.numbers(): List<Double> =
    if (this == null) emptyList() else (0 until length()).map { optDouble(it, 0.0) }
