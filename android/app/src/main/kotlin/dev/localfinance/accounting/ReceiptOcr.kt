package dev.localfinance.accounting

import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Rect
import android.util.AtomicFile
import com.googlecode.tesseract.android.TessBaseAPI
import java.io.File

internal object ReceiptOcr {
    private const val LIMIT = 4194304
    private const val MAX_EDGE = 12000
    private const val MAX_PIXELS = 8_000_000L

    private fun prepare(context: Context): File {
        val dir = File(context.noBackupFilesDir, "ocr-models-4.1.0")
        val files = File(dir, "tessdata")
        check(files.isDirectory || files.mkdirs())
        for (name in listOf("chi_sim.traineddata", "eng.traineddata")) {
            val model = AtomicFile(File(files, name))
            if (model.baseFile.length() > 0) continue
            val stream = model.startWrite()
            try {
                context.assets.open("ocr/tessdata/$name").use { it.copyTo(stream) }
                model.finishWrite(stream)
            } catch (error: Exception) {
                model.failWrite(stream)
                throw error
            }
        }
        return dir
    }

    fun read(context: Context, bytes: ByteArray): Map<String, Any> {
        require(bytes.size in 1..LIMIT)
        val dimensions = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, dimensions)
        require(dimensions.outWidth > 0 && dimensions.outHeight > 0)
        val opts = BitmapFactory.Options().apply {
            inSampleSize = 1
            inMutable = true
            inPreferredConfig = Bitmap.Config.ARGB_8888
            while (maxOf(dimensions.outWidth, dimensions.outHeight) / inSampleSize > MAX_EDGE ||
                dimensions.outWidth.toLong() * dimensions.outHeight / inSampleSize / inSampleSize > MAX_PIXELS) {
                inSampleSize *= 2
            }
        }
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: error("No receipt image")
        try {
            val model = prepare(context)
            val engine = TessBaseAPI()
            try {
                check(engine.init(model.absolutePath, "chi_sim+eng", TessBaseAPI.OEM_LSTM_ONLY))
                val imageKey = sha256Hex(bytes)
                if (bitmap.height <= bitmap.width * 3 / 2) {
                    engine.setPageSegMode(TessBaseAPI.PageSegMode.PSM_AUTO)
                    engine.setImage(bitmap)
                    val text = engine.getUTF8Text().orEmpty().trim()
                    if (totalLabel.containsMatchIn(text.replace(" ", "")) &&
                        Regex("\\d+[.,]\\s*\\d{2}").containsMatchIn(text)) {
                        return result(text, readLines(engine), imageKey)
                    }
                    engine.clear()
                }
                enhanceContrast(bitmap)
                engine.setImage(bitmap)
                val lines = mutableListOf<Line>()
                val band = maxOf(2200, bitmap.width * 2)
                var top = 0
                while (top < bitmap.height) {
                    val bottom = minOf(top + band, bitmap.height)
                    engine.setRectangle(Rect(0, top, bitmap.width, bottom))
                    engine.setPageSegMode(TessBaseAPI.PageSegMode.PSM_AUTO)
                    val first = readLines(engine)
                    val selected = if (first.size < 3 || first.count { it.confidence < 60 } > first.size / 2) {
                        engine.setRectangle(Rect(0, top, bitmap.width, bottom))
                        engine.setPageSegMode(TessBaseAPI.PageSegMode.PSM_SPARSE_TEXT)
                        val second = readLines(engine)
                        if (score(second) > score(first)) second else first
                    } else first
                    lines.addAll(selected.filter { line ->
                        lines.none { it.text == line.text && Rect.intersects(it.box, line.box) }
                    })
                    if (bottom == bitmap.height) break
                    top = bottom - 200
                }
                engine.clear()
                val numeric = numericLines(model, bitmap)
                if (numeric.isNotEmpty() && (lines.size < 25 ||
                            lines.count { it.confidence < 65 } > lines.size / 2)) {
                    val segmented = readRowRegions(engine, bitmap, numeric)
                    for (line in segmented) {
                        val previous = lines.filter { old -> Rect.intersects(old.box, line.box) }
                        if (previous.isEmpty() || line.confidence >= previous.maxOf { it.confidence } - 8) {
                            lines.removeAll(previous.toSet())
                            lines.add(line)
                        }
                    }
                }
                for (line in numeric) {
                    lines.removeAll { existing ->
                        Rect.intersects(line.box, existing.box) &&
                            existing.box.height() <= line.box.height() + 12 &&
                            !totalLabel.containsMatchIn(existing.text.replace(" ", ""))
                    }
                    lines.add(line)
                }
                val ordered = lines.sortedWith(compareBy({ it.box.centerY() / 16 }, { it.box.left }))
                val text = StringBuilder()
                var previous: Line? = null
                for (line in ordered) {
                    val prior = previous
                    if (prior != null) {
                        val sameRow = kotlin.math.abs(line.box.centerY() - prior.box.centerY()) <=
                            minOf(line.box.height(), prior.box.height()) / 2
                        text.append(if (sameRow) ' ' else '\n')
                    }
                    text.append(line.text)
                    previous = line
                }
                return result(text.toString(), ordered, imageKey)
            } finally {
                engine.recycle()
            }
        } finally {
            bitmap.recycle()
        }
    }

    private data class Line(val text: String, val box: Rect, val confidence: Float)
    private val totalLabel = Regex("合计|总计|实际支付|实付|实收|付款金额|支付金额|收款金额")

    private fun result(text: String, lines: List<Line>, fingerprint: String): Map<String, Any> =
        mapOf(
            "text" to text.take(32000),
            "lines" to lines.map {
                listOf(it.text, it.box.left, it.box.top, it.box.right, it.box.bottom, it.confidence)
            },
            "fingerprint" to fingerprint,
        )

    private fun enhanceContrast(input: Bitmap) {
        val width = input.width
        val height = input.height
        val row = IntArray(width)
        var dark = 0
        var total = 0
        for (y in 0 until height step 24) {
            input.getPixels(row, 0, width, 0, y, width, 1)
            for (x in row.indices step 24) {
                val value = row[x]
                if (Color.alpha(value) >= 128 && luminance(value) < 100) dark++
                total++
            }
        }
        val invert = dark * 2 > total
        for (y in 0 until height) {
            input.getPixels(row, 0, width, 0, y, width, 1)
            for (x in row.indices) {
                val pixel = row[x]
                val gray = if (Color.alpha(pixel) < 128) 255 else luminance(pixel)
                val light = if (invert) 255 - gray else gray
                val enhanced = ((light - 18) * 1.18).toInt().coerceIn(0, 255)
                row[x] = Color.rgb(enhanced, enhanced, enhanced)
            }
            input.setPixels(row, 0, width, 0, y, width, 1)
        }
    }

    private fun luminance(color: Int) =
        (Color.red(color) * 299 + Color.green(color) * 587 + Color.blue(color) * 114) / 1000

    private fun readRowRegions(engine: TessBaseAPI, bitmap: Bitmap, numbers: List<Line>): List<Line> {
        val width = bitmap.width
        val height = bitmap.height
        val edge = maxOf(8, width / 25)
        val sample = IntArray(width - 2 * edge)
        val regions = mutableListOf<Rect>()
        var left = width
        var right = 0
        var top = -1
        var last = 0
        fun endRow() {
            if (top >= 0 && last - top in maxOf(9, width / 100)..maxOf(75, width / 8)) {
                val padded = Rect(maxOf(0, left - 12), maxOf(0, top - 9),
                    minOf(width, right + 12), minOf(height, last + 10))
                if (numbers.none { Rect.intersects(it.box, padded) }) {
                    regions.addAll(splitRow(bitmap, padded))
                }
            }
            top = -1
            left = width
            right = 0
        }
        for (y in 0 until height) {
            bitmap.getPixels(sample, 0, sample.size, edge, y, sample.size, 1)
            val background = sample.asSequence().filterIndexed { index, _ -> index % 24 == 0 }
                .map(Color::red).sorted().toList()
            val threshold = minOf(218, background[background.size * 3 / 4] - 24)
            var rowLeft = width
            var rowRight = 0
            var ink = 0
            for (x in sample.indices) {
                if (Color.red(sample[x]) < threshold) {
                    rowLeft = minOf(rowLeft, x + edge)
                    rowRight = x + edge
                    ink++
                }
            }
            if (ink in maxOf(5, width / 125)..(sample.size * 4 / 5)) {
                if (top < 0) top = y
                last = y
                left = minOf(left, rowLeft)
                right = maxOf(right, rowRight)
            } else if (top >= 0 && y - last > maxOf(4, width / 160)) {
                endRow()
            }
        }
        endRow()
        engine.setPageSegMode(TessBaseAPI.PageSegMode.PSM_SINGLE_LINE)
        val result = mutableListOf<Line>()
        try {
            for (region in regions.take(100)) {
                val crop = Bitmap.createBitmap(bitmap, region.left, region.top, region.width(), region.height())
                try {
                    engine.setImage(crop)
                    val text = engine.getUTF8Text().orEmpty().trim()
                    val confidence = engine.meanConfidence().toFloat()
                    if (text.length >= 2 && confidence > 35) result.add(Line(text, region, confidence))
                } finally {
                    crop.recycle()
                }
            }
        } finally {
            engine.clear()
        }
        return result
    }

    private fun splitRow(bitmap: Bitmap, row: Rect): List<Rect> {
        val width = row.width()
        val pixels = IntArray(width * row.height())
        bitmap.getPixels(pixels, 0, width, row.left, row.top, width, row.height())
        val ink = IntArray(width)
        for (index in pixels.indices) {
            if (Color.red(pixels[index]) < 160) ink[index % width]++
        }
        val pieces = mutableListOf<Rect>()
        val minimumGap = maxOf(25, bitmap.width / 34)
        var start = -1
        var previous = 0
        fun finish() {
            if (start >= 0 && previous - start >= row.height() * 1.25) {
                pieces.add(Rect(maxOf(row.left, row.left + start - 9), row.top,
                    minOf(row.right, row.left + previous + 10), row.bottom))
            }
        }
        for (x in ink.indices) {
            if (ink[x] < 2) continue
            if (start < 0 || x - previous > minimumGap) {
                finish()
                start = x
            }
            previous = x
        }
        finish()
        return pieces.ifEmpty { listOf(row) }
    }

    private fun numericLines(model: File, bitmap: Bitmap): List<Line> {
        val width = bitmap.width
        val left = width / 5
        val right = width - left
        val row = IntArray(right - left)
        val heights = mutableListOf<Rect>()
        var first = -1
        var last = 0
        fun finish() {
            if (first >= 0 && last - first in maxOf(14, width / 32)..maxOf(42, width / 7)) {
                val margin = maxOf(8, (last - first) / 5)
                heights.add(Rect(left, maxOf(0, first - margin), right, minOf(bitmap.height, last + margin)))
            }
            first = -1
        }
        for (y in 0 until bitmap.height) {
            bitmap.getPixels(row, 0, row.size, left, y, row.size, 1)
            if (row.count { Color.red(it) < 110 } >= maxOf(5, width / 70)) {
                if (first < 0) first = y
                last = y
            } else if (first >= 0 && y - last > maxOf(4, width / 120)) {
                finish()
            }
        }
        finish()
        if (heights.isEmpty()) return emptyList()
        val reader = TessBaseAPI()
        val validated = Regex("^[+\u2212-]?\\s*[¥Yy]?\\s*\\d{1,9}[.,]\\s*\\d{2}$")
        try {
            check(reader.init(model.absolutePath, "eng", TessBaseAPI.OEM_LSTM_ONLY))
            reader.setVariable(TessBaseAPI.VAR_CHAR_WHITELIST, "0123456789.+-¥Y")
            reader.setPageSegMode(TessBaseAPI.PageSegMode.PSM_SINGLE_LINE)
            reader.setImage(bitmap)
            return heights.sortedByDescending { it.height() }.take(18).mapNotNull { region ->
                reader.setRectangle(region)
                val value = reader.getUTF8Text().orEmpty().trim().replace(" ", "")
                if (!validated.matches(value)) null else
                    Line(value, region, reader.meanConfidence().toFloat())
            }
        } finally {
            reader.recycle()
        }
    }

    private fun score(lines: List<Line>) = lines.sumOf { line ->
        line.text.length * line.confidence.toDouble().coerceAtLeast(0.0)
    }

    private fun readLines(engine: TessBaseAPI): List<Line> {
        engine.getUTF8Text()
        val iterator = engine.resultIterator ?: return emptyList()
        val result = mutableListOf<Line>()
        val level = TessBaseAPI.PageIteratorLevel.RIL_TEXTLINE
        try {
            iterator.begin()
            do {
                val text = iterator.getUTF8Text(level)?.trim().orEmpty()
                if (text.isNotEmpty()) {
                    result.add(Line(text, iterator.getBoundingRect(level), iterator.confidence(level)))
                }
            } while (result.size < 1800 && iterator.next(level))
        } finally {
            iterator.delete()
        }
        return result
    }
}
