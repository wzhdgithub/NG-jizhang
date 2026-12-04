package dev.localfinance.accounting

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Rect
import com.paddle.ocr.EngineConfig
import com.paddle.ocr.PaddleOCR
import com.paddle.ocr.PaddleOCRConfig
import kotlinx.coroutines.runBlocking
import kotlin.math.abs
import kotlin.math.roundToInt

internal object ReceiptOcr {
    private data class Line(val text: String, val box: Rect, val confidence: Float) {
        val center: Int get() = box.centerY()
    }

    @Suppress("DEPRECATION")
    fun read(context: Context, bytes: ByteArray): Map<String, Any> = runBlocking {
        require(bytes.size in 1..4_194_304)
        check(org.opencv.android.OpenCVLoader.initLocal())
        val decoder = requireNotNull(BitmapRegionDecoder.newInstance(bytes, 0, bytes.size, false))
        try {
            require(decoder.width in 1..4096 && decoder.height in 1..12000)
            val reader = PaddleOCR.create(
                context,
                PaddleOCRConfig(detMaxSideLimit = 1920, detBoxThresh = 0.45f, recScoreThresh = 0.35f),
                EngineConfig(numThreads = 2),
                "ocr/models/det/inference.onnx",
                "ocr/models/rec/inference.onnx",
                "ocr/models/rec/inference.yml",
            )
            try {
                val lines = mutableListOf<Line>()
                val tileHeight = minOf(1920, maxOf(1152, decoder.width * 2))
                val overlap = minOf(200, decoder.width / 4)
                var top = 0
                var failed = 0
                while (top < decoder.height) {
                    val bottom = minOf(top + tileHeight, decoder.height)
                    val area = Rect(0, top, decoder.width, bottom)
                    val options = BitmapFactory.Options().apply {
                        inPreferredConfig = Bitmap.Config.ARGB_8888
                        inSampleSize = if (decoder.width > 1920) 2 else 1
                    }
                    val bitmap = requireNotNull(decoder.decodeRegion(area, options))
                    try {
                        val result = reader.recognize(bitmap)
                        for (row in result.results) {
                            val text = row.text.trim()
                            if (text.isEmpty()) continue
                            val points = row.box.points
                            val scale = options.inSampleSize
                            val box = Rect(
                                (points.minOf { it.x } * scale).roundToInt(),
                                top + (points.minOf { it.y } * scale).roundToInt(),
                                (points.maxOf { it.x } * scale).roundToInt(),
                                top + (points.maxOf { it.y } * scale).roundToInt(),
                            )
                            if (box.isEmpty) continue
                            val line = Line(text, box, row.confidence * 100)
                            val existing = lines.indexOfLast { old ->
                                Rect.intersects(old.box, box) && abs(old.center - line.center) < box.height() / 2 &&
                                    (old.text == text || abs(old.box.left - box.left) < box.height() / 2)
                            }
                            if (existing < 0) lines.add(line)
                            else if (line.confidence > lines[existing].confidence) lines[existing] = line
                        }
                    } catch (failure: com.paddle.ocr.model.OCRError) {
                        failed++
                        if (bottom == decoder.height && lines.isEmpty()) throw failure
                    } finally {
                        bitmap.recycle()
                    }
                    if (bottom == decoder.height) break
                    top = bottom - overlap
                }
                val rows = mutableListOf<MutableList<Line>>()
                for (line in lines.sortedBy { it.center }) {
                    val row = rows.lastOrNull()
                    val first = row?.firstOrNull()
                    if (first != null &&
                        abs(line.center - first.center) <= minOf(line.box.height(), first.box.height()) / 2) {
                        row.add(line)
                    } else {
                        rows.add(mutableListOf(line))
                    }
                }
                val ordered = rows.map { row -> row.sortedBy { it.box.left } }
                mapOf(
                    "text" to ordered.joinToString("\n") { row -> row.joinToString(" ") { it.text } }.take(32_000),
                    "lines" to ordered.flatten().map {
                        listOf(it.text, it.box.left, it.box.top, it.box.right, it.box.bottom, it.confidence)
                    },
                    "fingerprint" to sha256Hex(bytes),
                    "partial" to (failed > 0),
                )
            } finally {
                reader.release()
            }
        } finally {
            decoder.recycle()
        }
    }
}
