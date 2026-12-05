package dev.localfinance.accounting

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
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
    private val titleIcons = mapOf(
        WidgetKind.TODAY to R.drawable.widget_mark_wallet,
        WidgetKind.MONTHLY to R.drawable.widget_mark_chart,
        WidgetKind.BUDGET to R.drawable.widget_mark_target,
        WidgetKind.DIARY to R.drawable.widget_mark_calendar,
        WidgetKind.TREND to R.drawable.widget_mark_chart,
        WidgetKind.ASSETS to R.drawable.widget_mark_line,
        WidgetKind.CATEGORIES to R.drawable.widget_mark_pie,
        WidgetKind.RECENT to R.drawable.widget_mark_receipt,
        WidgetKind.GOAL to R.drawable.widget_mark_flag,
    )
    private val amountFace = Typeface.create("sans-serif-medium", Typeface.NORMAL)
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

    fun localized(context: Context, language: String = LedgerWidgets.language(context)): Context = context.createConfigurationContext(
        Configuration(context.resources.configuration).apply {
            setLocale(Locale.forLanguageTag(language))
        }
    )

    fun host(context: Context, kind: WidgetKind, id: Int, options: Bundle, cfg: JSONObject, data: JSONObject): RemoteViews {
        val ctx = localized(context)
        fun views(w: Int, h: Int) = build(ctx, kind, id, w, h, cfg, data)
        val (minW, minH, maxW, maxH) = bounds(kind, options)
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

    private data class HostBounds(val minW: Int, val minH: Int, val maxW: Int, val maxH: Int)

    private fun bounds(kind: WidgetKind, options: Bundle): HostBounds {
        val minW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 } ?: kind.width
        val minH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT).takeIf { it > 0 } ?: kind.height
        val maxW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH).takeIf { it > 0 } ?: minW
        val maxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).takeIf { it > 0 } ?: minH
        return HostBounds(minW, minH, maxW, maxH)
    }

    fun currentSize(context: Context, kind: WidgetKind, options: Bundle): Pair<Int, Int> {
        val (minW, minH, maxW, maxH) = bounds(kind, options)
        val portrait = context.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE
        return if (portrait) minW to maxH else maxW to minH
    }

    fun fallback(context: Context, kind: WidgetKind, id: Int): RemoteViews =
        build(localized(context), kind, id, kind.width, kind.height, JSONObject(), JSONObject())

    fun preview(context: Context, views: RemoteViews, width: Int, height: Int, thumbnail: Boolean = false): ByteArray {
        val density = context.resources.displayMetrics.density
        val w = (width * density).roundToInt()
        val h = (height * density).roundToInt()
        val view = views.apply(context, FrameLayout(context))
        view.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
        view.layout(0, 0, w, h)
        val pixelLimit = if (thumbnail) 250f else 720f
        val ratio = minOf(if (thumbnail) 1f else 1.8f, pixelLimit / maxOf(w, h))
        val image = Bitmap.createBitmap((w * ratio).roundToInt().coerceAtLeast(1), (h * ratio).roundToInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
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
        val density = ctx.resources.displayMetrics.density
        val inset = if (short) 8 else if (wide) 16 else 13
        val padding = (density * inset).roundToInt()
        val verticalInset = if (kind == WidgetKind.RECENT && !short) 10 else inset
        val verticalPadding = (density * verticalInset).roundToInt()
        val usable = sizeW - inset * 2
        val font = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = amountFace
            fontFeatureSettings = "tnum,lnum"
        }
        val hidden = cfg.optBoolean("hidden") || LedgerWidgets.amountsHidden(ctx)
        fun section(layout: Int) = RemoteViews(ctx.packageName, layout)
        val language = ctx.resources.configuration.locales[0]
        fun fittedSize(value: String, ideal: Float, column: Int): Float {
            var size = ideal
            val available = (column - 2).coerceAtLeast(10) * density
            while (size > 10f) {
                font.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, size, ctx.resources.displayMetrics)
                if (font.measureText(value) <= available) break
                size -= 1f
            }
            return size
        }
        fun amountText(view: RemoteViews, slot: Int, value: String, ideal: Float, column: Int, color: Int = palette.ink) {
            view.setTextViewText(slot, value)
            view.setContentDescription(slot, value)
            view.setTextColor(slot, color)
            view.setTextViewTextSize(slot, TypedValue.COMPLEX_UNIT_SP, fittedSize(value, ideal, column))
        }
        fun textValue(value: String, size: Float, parent: RemoteViews = views, column: Int = usable) {
            val label = section(R.layout.widget_value)
            amountText(label, R.id.widget_value, value, size, column)
            parent.addView(root, label)
        }
        fun tone(view: RemoteViews, slot: Int, color: Int) = view.setInt(slot, "setColorFilter", color)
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
            graph(views, root, WidgetGraphics.progress(usable, value, palette), percent(value))
        }
        val title = if (hidden || data.isNull("title")) ctx.getString(kind.title) else
            data.optString("title").takeIf { it.isNotBlank() } ?: ctx.getString(kind.title)
        views.setImageViewBitmap(R.id.widget_background, WidgetGraphics.background(ctx, sizeW, sizeH, cfg, palette))
        views.setViewPadding(R.id.widget_body, padding, verticalPadding, padding, verticalPadding)
        views.setTextViewText(R.id.widget_heading, title)
        views.setTextColor(R.id.widget_heading, palette.ink)
        val showsIcon = sizeW >= 126 && sizeH >= 62 && phoneFont <= 1.6f
        val showScope = wide && !hidden && kind != WidgetKind.RECENT && phoneFont <= 1.35f && data.optString("scope").isNotBlank()
        val headingWidth = usable - (if (showsIcon) 23 else 0) - (if (showScope) minOf(118, usable / 3) else 0)
        val headingIdeal = if (short || sizeW < 145 || phoneFont > 1.45f) 12f else 14f
        views.setTextViewTextSize(R.id.widget_heading, TypedValue.COMPLEX_UNIT_SP, fittedSize(title, headingIdeal, headingWidth))
        titleIcons[kind]?.let {
            views.setImageViewResource(R.id.widget_heading_icon, it)
            tone(views, R.id.widget_heading_icon, palette.accent)
        }
        if (!showsIcon) {
            views.setViewVisibility(R.id.widget_heading_icon, View.GONE)
        }
        if (showScope) {
            views.setViewVisibility(R.id.widget_header_scope, View.VISIBLE)
            views.setTextViewText(R.id.widget_header_scope, data.optString("scope"))
            views.setTextColor(R.id.widget_header_scope, palette.muted)
        }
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
        val tap = cfg.optString("tap", "default").let {
            if (it == "default" && hidden && kind.hasData && defaultTap in setOf("assets", "budget", "recent", "statistics")) "manage"
            else if (it == "default") defaultTap else it
        }
        if (live && tap != "none") views.setOnClickPendingIntent(R.id.widget_root, link(ctx, id, tap, cfg))
        if (!kind.hasData) {
            views.setViewVisibility(R.id.widget_header, View.GONE)
            val actions = when (kind) {
                WidgetKind.QUICK -> listOf("entry", "capture")
                WidgetKind.CAPTURE -> listOf("capture")
                else -> toolIcons.keys.toList()
            }
            val row = section(R.layout.widget_columns)
            val chip = WidgetGraphics.chip(palette.surface)
            for (action in actions) {
                val tool = section(R.layout.widget_tool)
                val label = ctx.getString(if (action == "entry") R.string.widget_record else toolLabels.getValue(action))
                tool.setTextViewText(R.id.widget_tool_name, label)
                tool.setTextColor(R.id.widget_tool_name, palette.ink)
                tool.setImageViewResource(R.id.widget_tool_icon,
                    if (action == "entry") R.drawable.widget_icon_income else toolIcons.getValue(action))
                val color = when (action) {
                    "expense" -> palette.expense
                    "income" -> palette.positive
                    else -> palette.accent
                }
                tool.setImageViewBitmap(R.id.widget_tool_surface, chip)
                tone(tool, R.id.widget_tool_icon, color)
                tool.setTextViewTextSize(R.id.widget_tool_name, TypedValue.COMPLEX_UNIT_SP, if (short) 10f else 12f)
                if (live) tool.setOnClickPendingIntent(R.id.widget_tool, link(ctx, id, action, cfg))
                row.addView(R.id.widget_columns, tool)
            }
            views.addView(root, row)
            return views
        }
        val add = kind == WidgetKind.TODAY && sizeH >= 145 && phoneFont <= 1.32f
        if (add) {
            views.setViewVisibility(R.id.widget_footer, View.VISIBLE)
            views.setTextViewText(R.id.widget_scope, if (hidden) "" else data.optString("scope"))
            views.setTextColor(R.id.widget_scope, palette.muted)
            views.setImageViewBitmap(R.id.widget_add_surface, WidgetGraphics.chip(palette.surface, 14f))
            tone(views, R.id.widget_add_icon, palette.accent)
            if (live) views.setOnClickPendingIntent(R.id.widget_add, link(ctx, id, "expense", cfg))
        }
        if (hidden || data.length() == 0 || data.has("empty")) {
            caption(views, root, when {
                hidden -> ctx.getString(R.string.widget_hidden)
                data.has("empty") -> data.optString("empty")
                else -> ctx.getString(R.string.widget_loading)
            })
            return views
        }
        val normalSize = when {
            short -> 20f
            phoneFont > 1.45f -> 23f
            wide -> 35f
            else -> 31f
        }
        when (kind) {
            WidgetKind.TODAY -> {
                textValue(money("value"), normalSize)
                if (sizeH >= 91) caption(views, root, data.optString("subtitle"), size = 12f)
                if (!add && !wide && sizeH >= 124 && phoneFont < 1.6f) caption(views, root, data.optString("scope"))
            }
            WidgetKind.MONTHLY -> {
                val metrics = data.optJSONArray("metrics").objects()
                if (wide && phoneFont <= 1.45f) {
                    val row = section(R.layout.widget_columns)
                    for ((index, metric) in metrics.withIndex()) {
                        if (index > 0) {
                            val divider = section(R.layout.widget_divider)
                            divider.setInt(R.id.widget_divider, "setBackgroundColor", palette.line)
                            row.addView(R.id.widget_columns, divider)
                        }
                        val column = section(R.layout.widget_metric)
                        val value = money("value", metric)
                        column.setTextViewText(R.id.widget_metric_label, metric.optString("label"))
                        column.setTextColor(R.id.widget_metric_label, palette.muted)
                        val color = when (index) {
                            0 -> palette.positive
                            1 -> palette.expense
                            else -> palette.ink
                        }
                        amountText(column, R.id.widget_metric_value, value, if (sizeW >= 290) 23f else 18f,
                            (usable - 16) / 3 - 5, color)
                        row.addView(R.id.widget_columns, column)
                    }
                    views.addView(root, row)
                } else {
                    for (metric in metrics) caption(views, root, "${metric.optString("label")}  ${money("value", metric)}")
                }
                if (sizeH >= 121 && phoneFont < 1.35f) progress()
            }
            WidgetKind.BUDGET -> {
                textValue(money("value"), normalSize)
                caption(views, root, data.optString("subtitle"))
                if (sizeH >= 108 && phoneFont <= 1.55f) progress()
                caption(views, root, "${data.optString("progressLabel")} ${percent(data.optDouble("progress", 0.0))} · ${money("secondary")}")
            }
            WidgetKind.DIARY -> {
                textValue(data.optString("headline"), normalSize)
                caption(views, root, data.optString("subtitle"), palette.accent, 11f)
                if (sizeH >= 109 && (wide || phoneFont <= 1.35f)) caption(views, root, data.optString("status"))
                if (sizeH >= 136 && phoneFont <= 1.30f && usable >= 115) {
                    val row = section(R.layout.widget_columns)
                    val checked = WidgetGraphics.chip(palette.line)
                    val other = WidgetGraphics.chip(palette.surface)
                    val days = data.optJSONArray("days").objects()
                    for (day in days) {
                        val tile = section(R.layout.widget_day)
                        val done = day.optBoolean("checked")
                        val label = day.optString("label")
                        tile.setTextViewText(R.id.widget_day_label, if (wide && done) "${label.take(2)} ✓" else label.take(2))
                        tile.setTextColor(R.id.widget_day_label, if (done) palette.accent else palette.muted)
                        tile.setImageViewBitmap(R.id.widget_day_surface, if (done) checked else other)
                        tile.setContentDescription(R.id.widget_day_label, ctx.getString(
                            if (done) R.string.widget_diary_checked else R.string.widget_diary_unchecked, label))
                        row.addView(R.id.widget_columns, tile)
                    }
                    views.addView(root, row)
                }
            }
            WidgetKind.TREND, WidgetKind.ASSETS -> {
                textValue(money("value"), normalSize)
                val values = data.optJSONArray("chart").numbers()
                if (values.isNotEmpty() && sizeH >= 125 && phoneFont <= 1.4f) {
                    val chartSize = ((sizeH - 93) * .85f).roundToInt().coerceIn(24, 85)
                    val description = data.optString("subtitle") + " " + money("secondary")
                    graph(views, root, WidgetGraphics.trend(usable, chartSize, values,
                        kind == WidgetKind.ASSETS, palette), description)
                    val ticks = data.optJSONArray("ticks")
                    if (wide && sizeH >= 145 && phoneFont <= 1.15f && ticks != null && ticks.length() > 1) {
                        val ticksRow = section(R.layout.widget_columns)
                        caption(ticksRow, R.id.widget_columns, "${ticks.optString(0)}   ···   ${ticks.optString(ticks.length() - 1)}", size = 9f)
                        views.addView(root, ticksRow)
                    }
                }
                caption(views, root, listOf(data.optString("subtitle"), money("secondary")).filter { it.isNotBlank() }.joinToString(" "), palette.accent)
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
                    val size = minOf(usable / 2, sizeH - 50, 102).coerceAtLeast(24)
                    graph(row, R.id.widget_columns, WidgetGraphics.ring(size, shares, palette, center = shares.firstOrNull()?.let(::percent)),
                        descriptions.joinToString(" · "), isRing = true)
                    slices.zip(shares).forEachIndexed { index, (slice, share) ->
                        val item = section(R.layout.widget_legend_item)
                        tone(item, R.id.widget_legend_marker, WidgetGraphics.sliceColor(palette, index))
                        item.setTextViewText(R.id.widget_legend_title, slice.optString("label"))
                        item.setTextViewText(R.id.widget_legend_share, percent(share))
                        item.setTextColor(R.id.widget_legend_title, palette.ink)
                        item.setTextColor(R.id.widget_legend_share, palette.muted)
                        if (wide) item.setTextViewTextSize(R.id.widget_legend_title, TypedValue.COMPLEX_UNIT_SP, 12f)
                        legend.addView(root, item)
                    }
                    row.addView(R.id.widget_columns, legend)
                    views.addView(root, row)
                } else descriptions.forEach { caption(views, root, it) }
            }
            WidgetKind.RECENT -> {
                val rows = data.optJSONArray("rows").objects()
                val rowHeight = maxOf(51f, 35f * phoneFont + 10f)
                val room = ((sizeH - verticalInset * 2 - (22 * phoneFont)) / rowHeight).toInt().coerceIn(1, 7)
                for (bill in rows.take(room)) {
                    val row = section(R.layout.widget_bill)
                    row.setTextViewText(R.id.widget_bill_name, bill.optString("title"))
                    row.setTextViewText(R.id.widget_bill_date, bill.optString("subtitle"))
                    val value = money("value", bill)
                    amountText(row, R.id.widget_bill_amount, value, 16f, (usable * .45f).roundToInt(),
                        if (bill.optString("value").startsWith("-")) palette.ink else palette.positive)
                    row.setTextColor(R.id.widget_bill_name, palette.ink)
                    row.setTextColor(R.id.widget_bill_date, palette.muted)
                    if (live) row.setOnClickPendingIntent(R.id.widget_bill, link(ctx, id, "detail", cfg, bill.optString("id")))
                    views.addView(root, row)
                }
            }
            WidgetKind.GOAL -> {
                val value = data.optDouble("progress", 0.0)
                if (wide && sizeH >= 120 && phoneFont < 1.4) {
                    val row = section(R.layout.widget_columns)
                    val text = section(R.layout.widget_legend)
                    textValue(money("value"), 31f, text, usable / 2)
                    caption(text, root, "${data.optString("subtitle")} ${money("secondary")}")
                    caption(text, root, "${data.optString("targetLabel")} ${money("target")}")
                    row.addView(R.id.widget_columns, text)
                    graph(row, R.id.widget_columns, WidgetGraphics.ring(minOf(95, sizeH - 48),
                        listOf(value), palette, center = percent(value), goal = true), percent(value), isRing = true)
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
