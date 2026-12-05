package dev.localfinance.accounting

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.LinearGradient
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.net.Uri
import android.os.Build
import android.util.AtomicFile
import java.io.File
import java.io.IOException
import java.security.DigestOutputStream
import java.security.MessageDigest
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import org.json.JSONObject

internal object WidgetImages {
    private const val maxSide = 640
    private const val maxSourcePixels = 150_000_000L
    private const val maxStorage = 12_000_000L
    private val hex = Regex("[a-f0-9]{64}")
    fun valid(key: String) = hex.matches(key)
    private fun directory(context: Context) = File(context.noBackupFilesDir, "widget_backgrounds")

    fun import(context: Context, uri: Uri): String {
        val image = if (Build.VERSION.SDK_INT >= 28) {
            val source = ImageDecoder.createSource(context.contentResolver, uri)
            ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                val size = info.size
                require(size.width.toLong() * size.height <= maxSourcePixels)
                val factor = min(1.0, maxSide.toDouble() / max(size.width, size.height))
                decoder.setTargetSize(max(1, (size.width * factor).toInt()), max(1, (size.height * factor).toInt()))
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
        } else {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            context.contentResolver.openInputStream(uri).use {
                BitmapFactory.decodeStream(it, null, bounds)
            }
            require(bounds.outWidth > 0 && bounds.outHeight > 0 &&
                bounds.outWidth.toLong() * bounds.outHeight <= maxSourcePixels)
            var sample = 1
            while (max(bounds.outWidth, bounds.outHeight) / sample > maxSide) sample *= 2
            context.contentResolver.openInputStream(uri).use {
                BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
            } ?: throw IOException("Unreadable image")
        }
        val folder = directory(context)
        check(folder.isDirectory || folder.mkdirs())
        try {
            val payload = java.io.ByteArrayOutputStream()
            val digest = MessageDigest.getInstance("SHA-256")
            check(image.compress(Bitmap.CompressFormat.JPEG, 83, DigestOutputStream(payload, digest)))
            val key = digest.digest().joinToString("") { "%02x".format(it) }
            val file = AtomicFile(File(folder, key))
            if (!file.baseFile.isFile) {
                require(folder.listFiles().orEmpty().sumOf { it.length() } + payload.size() <= maxStorage)
                val stream = file.startWrite()
                try {
                    payload.writeTo(stream)
                    file.finishWrite(stream)
                } catch (error: Exception) {
                    file.failWrite(stream)
                    throw error
                }
            }
            return key
        } finally {
            image.recycle()
        }
    }

    fun load(context: Context, key: String): Bitmap? =
        if (valid(key)) BitmapFactory.decodeFile(File(directory(context), key).path) else null

    fun prune(context: Context, used: Set<String>, retired: Set<String>) {
        val expired = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
        directory(context).listFiles().orEmpty().forEach { file ->
            if (file.name !in used && (file.name in retired || file.lastModified() < expired)) file.delete()
        }
    }
}

internal data class WidgetPalette(
    val panel: Int, val ink: Int, val muted: Int, val accent: Int, val line: Int,
    val positive: Int, val expense: Int, val surface: Int, val theme: String, val dark: Boolean
)

internal object WidgetGraphics {
    private fun mix(first: Int, second: Int, amount: Float): Int {
        fun part(a: Int, b: Int) = (a + (b - a) * amount).roundToInt()
        return Color.rgb(
            part(Color.red(first), Color.red(second)),
            part(Color.green(first), Color.green(second)),
            part(Color.blue(first), Color.blue(second)),
        )
    }

    fun palette(context: Context, kind: WidgetKind, config: JSONObject): WidgetPalette {
        val theme = config.optString("theme", "plain")
        val dark = when (config.optString("mode", "system")) {
            "light" -> false
            "dark" -> true
            else -> theme == "dark" || (context.resources.configuration.uiMode and
                Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        }
        val defaultAccent = when (kind) {
            WidgetKind.BUDGET -> 0xff4777a0.toInt()
            WidgetKind.TREND -> 0xff585eac.toInt()
            WidgetKind.DIARY, WidgetKind.RECENT -> 0xff79579a.toInt()
            WidgetKind.CATEGORIES -> 0xffa85f4c.toInt()
            WidgetKind.MONTHLY -> 0xff8a6e48.toInt()
            else -> 0xff30775e.toInt()
        }
        val seed = when {
            config.has("tint") -> config.optLong("tint").toInt() or Color.BLACK
            theme == "dynamic" && Build.VERSION.SDK_INT >= 31 -> context.getColor(android.R.color.system_accent1_500)
            else -> defaultAccent
        }
        val photo = theme == "image" && WidgetImages.valid(config.optString("image"))
        val dim = dark || photo
        val panel = when {
            photo -> 0xff172022.toInt()
            dim -> mix(0xff141a20.toInt(), seed, if (theme == "dark") .16f else .10f)
            theme == "plain" -> mix(0xfffbfbf8.toInt(), seed, .075f)
            theme == "soft" -> mix(0xfffaf9ff.toInt(), seed, .19f)
            theme == "glass" -> mix(0xffeef5ff.toInt(), seed, .13f)
            theme == "image" -> mix(0xffe9edf5.toInt(), seed, .11f)
            else -> mix(0xfffcfdfb.toInt(), seed, .15f)
        }
        val foreground = if (dim) 0xfff6f8fb.toInt() else mix(0xff121d19.toInt(), seed, .12f)
        val muted = if (dim) 0xffd8dde6.toInt() else mix(0xff424c49.toInt(), seed, .20f)
        val accent = if (dim) mix(seed, Color.WHITE, .62f) else mix(seed, Color.BLACK, .24f)
        val surface = mix(panel, foreground, if (dim) .11f else .06f)
        return WidgetPalette(panel, foreground, muted, accent, mix(panel, accent, .22f),
            if (dim) 0xffa4ddbc.toInt() else 0xff226144.toInt(),
            if (dim) 0xffffca9a.toInt() else 0xff874a28.toInt(), surface, theme, dim)
    }

    fun background(context: Context, width: Int, height: Int, cfg: JSONObject, p: WidgetPalette): Bitmap {
        val scale = min(1f, 224f / max(width, height))
        val bitmap = Bitmap.createBitmap(max(1, (width * scale).toInt()), max(1, (height * scale).toInt()), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val w = bitmap.width.toFloat()
        val h = bitmap.height.toFloat()
        val r = min(25f * scale, h / 3f)
        val frame = RectF(0f, 0f, w, h)
        val edge = Path().apply { addRoundRect(frame, r, r, Path.Direction.CW) }
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val opacity = (cfg.optInt("opacity", 100).coerceIn(72, 100) * 2.55f).roundToInt()
        val fill = if (p.theme == "glass") min(211, opacity) else opacity
        paint.color = p.panel
        paint.alpha = fill
        canvas.drawPath(edge, paint)
        canvas.save()
        canvas.clipPath(edge)
        val photo = if (p.theme == "image") WidgetImages.load(context, cfg.optString("image")) else null
        if (photo != null) {
            val zoom = cfg.optDouble("zoom", 100.0).coerceIn(100.0, 300.0).toFloat() / 100
            val x = cfg.optDouble("cropX", 50.0).coerceIn(0.0, 100.0).toFloat() / 100
            val y = cfg.optDouble("cropY", 50.0).coerceIn(0.0, 100.0).toFloat() / 100
            val factor = max(w / photo.width, h / photo.height) * zoom
            val pw = photo.width * factor
            val ph = photo.height * factor
            val left = (w - pw) * x
            val top = (h - ph) * y
            paint.alpha = opacity
            canvas.drawBitmap(photo, null, RectF(left, top, left + pw, top + ph), paint)
            photo.recycle()
            // Keep the entire range dark enough for white native text.
            paint.alpha = 255
            paint.shader = LinearGradient(0f, 0f, w, h, 0xb4000000.toInt(), 0x9c000000.toInt(), Shader.TileMode.CLAMP)
            canvas.drawRect(frame, paint)
            paint.shader = null
        } else {
            paint.color = p.accent
            when (p.theme) {
                "dynamic" -> {
                    paint.alpha = 25
                    canvas.drawOval(w * .73f, -h * .32f, w * 1.18f, h * .48f, paint)
                }
                "dark" -> {
                    paint.alpha = if (p.dark) 31 else 17
                    canvas.drawOval(w * .28f, h * .76f, w * 1.7f, h * 1.68f, paint)
                    paint.alpha = 14
                    canvas.drawOval(w * .63f, h * .28f, w * 1.64f, h * 1.46f, paint)
                }
                "soft" -> {
                    paint.alpha = 18
                    val contour = Path().apply {
                        moveTo(0f, h * .95f)
                        cubicTo(w * .30f, h * .70f, w * .53f, h * 1.0f, w, h * .63f)
                        lineTo(w, h)
                        lineTo(0f, h)
                        close()
                    }
                    canvas.drawPath(contour, paint)
                }
                "glass" -> {
                    paint.color = if (p.dark) p.accent else Color.WHITE
                    paint.alpha = 60
                    canvas.drawOval(w * .52f, -h * .65f, w * 1.42f, h * .63f, paint)
                    paint.alpha = 25
                    canvas.drawOval(-w * .30f, h * .76f, w * .68f, h * 1.82f, paint)
                }
                "image" -> {
                    // The same photo slot is used on an unconfigured widget and in the theme strip.
                    paint.alpha = 21
                    canvas.drawOval(w * .63f, -h * .30f, w * 1.12f, h * .61f, paint)
                    canvas.drawOval(-w * .22f, h * .77f, w * 1.17f, h * 1.65f, paint)
                }
            }
        }
        canvas.restore()
        paint.color = if (p.theme == "glass") Color.WHITE else p.ink
        paint.alpha = if (p.theme == "glass") 119 else if (p.dark) 31 else 19
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = 1f
        canvas.drawRoundRect(RectF(.5f, .5f, w - .5f, h - .5f), r, r, paint)
        return bitmap
    }

    fun chip(color: Int, radius: Float = 9f): Bitmap = graph(42, 42) { canvas, w, h, paint ->
        paint.color = color
        canvas.drawRoundRect(0f, 0f, w, h, radius, radius, paint)
    }

    fun progress(width: Int, value: Double, p: WidgetPalette): Bitmap =
        graph(width, 7) { canvas, w, h, paint ->
            paint.color = p.line
            canvas.drawRoundRect(0f, 0f, w, h, h / 2, h / 2, paint)
            paint.color = p.accent
            val right = w * value.coerceIn(0.0, 1.0).toFloat()
            if (right > 0) canvas.drawRoundRect(0f, 0f, right, h, h / 2, h / 2, paint)
        }

    fun sliceColor(p: WidgetPalette, index: Int) = when (index) {
        0 -> p.accent
        1 -> mix(p.accent, 0xffe6a06a.toInt(), .72f)
        2 -> mix(p.accent, 0xff887abb.toInt(), .67f)
        else -> mix(p.accent, p.muted, .50f)
    }

    fun ring(size: Int, shares: List<Double>, p: WidgetPalette, center: String? = null, goal: Boolean = false): Bitmap =
        graph(size, size) { canvas, w, h, paint ->
            paint.strokeWidth = w * .13f
            paint.style = Paint.Style.STROKE
            val padding = paint.strokeWidth / 2 + 2
            val rect = RectF(padding, padding, w - padding, h - padding)
            paint.color = p.line
            canvas.drawOval(rect, paint)
            var offset = -90f
            if (goal) paint.strokeCap = Paint.Cap.ROUND
            for ((index, value) in shares.withIndex()) {
                val sweep = (360 * value.coerceIn(0.0, 1.0)).toFloat()
                paint.color = sliceColor(p, index)
                if (sweep > 0) canvas.drawArc(rect, offset, sweep, false, paint)
                offset += sweep
            }
            if (!center.isNullOrBlank()) {
                paint.style = Paint.Style.FILL
                paint.color = p.ink
                paint.textAlign = Paint.Align.CENTER
                paint.typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
                paint.textSize = w * .21f
                canvas.drawText(center, w / 2,
                    h / 2 - (paint.ascent() + paint.descent()) / 2, paint)
            }
        }

    fun trend(width: Int, height: Int, values: List<Double>, line: Boolean, p: WidgetPalette): Bitmap =
        graph(width, height) { canvas, w, h, paint ->
            if (values.isNotEmpty()) {
                val minimum = if (line) values.min() else min(0.0, values.min())
                val maximum = if (line) values.max() else max(0.0, values.max())
                val range = maximum - minimum
                fun y(value: Double) = if (range == 0.0) h / 2 else
                    h - 3f - ((value - minimum) / range * (h - 6)).toFloat()
                paint.color = p.accent
                if (line) {
                    val points = Path()
                    values.forEachIndexed { index, value ->
                        val x = 2 + (w - 4) * index / (values.size - 1).coerceAtLeast(1)
                        if (index == 0) points.moveTo(x, y(value)) else points.lineTo(x, y(value))
                    }
                    val area = Path(points).apply { lineTo(w - 2, h); lineTo(2f, h); close() }
                    paint.shader = LinearGradient(0f, 0f, 0f, h, p.accent and 0x00ffffff or 0x46000000,
                        p.accent and 0x00ffffff, Shader.TileMode.CLAMP)
                    canvas.drawPath(area, paint)
                    paint.shader = null
                    paint.style = Paint.Style.STROKE
                    paint.strokeWidth = 2f
                    paint.strokeJoin = Paint.Join.ROUND
                    paint.strokeCap = Paint.Cap.ROUND
                    canvas.drawPath(points, paint)
                    paint.style = Paint.Style.FILL
                    canvas.drawCircle(w - 2, y(values.last()), 2.7f, paint)
                } else {
                    val step = w / values.size
                    val zero = y(0.0)
                    values.forEachIndexed { index, value ->
                        val left = index * step + step * .20f
                        val right = (index + 1) * step - step * .20f
                        val position = y(value)
                        if (abs(position - zero) > 0f) {
                            paint.alpha = if (index == values.lastIndex) 255 else 163
                            canvas.drawRoundRect(left, min(zero, position), right, max(zero, position),
                                3f, 3f, paint)
                        }
                    }
                }
            }
        }

    private inline fun graph(width: Int, height: Int, draw: (Canvas, Float, Float, Paint) -> Unit): Bitmap {
        val bitmap = Bitmap.createBitmap(width.coerceIn(1, 320), height.coerceIn(1, 144), Bitmap.Config.ARGB_8888)
        draw(Canvas(bitmap), bitmap.width.toFloat(), bitmap.height.toFloat(), Paint(Paint.ANTI_ALIAS_FLAG))
        return bitmap
    }
}
