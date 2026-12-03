package dev.localfinance.accounting

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.ClipData
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

internal class ReceiptPicker(private val activity: Activity) {
    companion object { const val request = 6206 }
    private var pending: MethodChannel.Result? = null
    private var multiple = false
    private val queue = ArrayDeque<Uri>()
    private val executor = Executors.newSingleThreadExecutor()

    fun pick(result: MethodChannel.Result, batch: Boolean = false) {
        if (pending != null) {
            result.error("busy", null, null)
            return
        }
        pending = result
        multiple = batch
        queue.clear()
        try {
            activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, batch)
            }, request)
        } catch (_: ActivityNotFoundException) {
            pending = null
            result.error("no_picker", null, null)
        }
    }

    fun handle(resultCode: Int, uri: Uri?, clip: ClipData?) {
        val result = pending ?: return
        if (multiple) {
            pending = null
            if (resultCode != Activity.RESULT_OK) {
                result.success(null)
                return
            }
            if (clip != null && clip.itemCount > 30) {
                result.error("image_batch_limit", null, null)
                return
            }
            val selected = if (clip == null) listOfNotNull(uri) else
                (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
            queue.addAll(selected.distinct().filter { it.scheme == "content" })
            result.success(queue.size)
            return
        }
        if (resultCode != Activity.RESULT_OK || uri == null || uri.scheme != "content") {
            pending = null
            result.success(null)
            return
        }
        executor.execute {
            val images = runCatching { images(uri) }.getOrNull()
            activity.runOnUiThread {
                if (pending !== result) return@runOnUiThread
                pending = null
                if (images == null) result.error("image_decode", null, null)
                else result.success(images)
            }
        }
    }

    fun next(result: MethodChannel.Result) {
        val uri = queue.removeFirstOrNull()
        if (uri == null) {
            result.success(null)
            return
        }
        executor.execute {
            val image = runCatching { images(uri).getValue("image") }
            val originalTime = runCatching {
                activity.contentResolver.openInputStream(uri)?.use {
                    ExifInterface(it).getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL)
                }
            }.getOrNull()
            activity.runOnUiThread {
                image.fold({ result.success(mapOf("image" to it, "screenshotAt" to originalTime)) },
                    { result.error("image_decode", null, null) })
            }
        }
    }

    fun cancelBatch() = queue.clear()

    fun close() {
        pending?.success(null)
        pending = null
        executor.shutdownNow()
    }

    fun images(uri: Uri): Map<String, ByteArray> {
        val decoded = if (Build.VERSION.SDK_INT >= 28) {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(activity.contentResolver, uri)) { decoder, info, _ ->
                val longest = max(info.size.width, info.size.height)
                require(longest in 1..96000)
                val shortest = minOf(info.size.width, info.size.height)
                val pixels = info.size.width.toDouble() * info.size.height
                val scale = minOf(1.0, 1440.0 / shortest, 12000.0 / longest,
                    kotlin.math.sqrt(10_000_000.0 / pixels))
                decoder.setTargetSize((info.size.width * scale).roundToInt().coerceAtLeast(1),
                    (info.size.height * scale).roundToInt().coerceAtLeast(1))
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
        } else {
            legacyDecode(uri)
        }
        val white = Bitmap.createBitmap(decoded.width, decoded.height, Bitmap.Config.ARGB_8888)
        try {
            Canvas(white).apply {
                drawColor(Color.WHITE)
                drawBitmap(decoded, 0f, 0f, null)
            }
            val preferred = jpeg(white, 95)
            val compression = if (preferred.size <= 4194304) preferred else jpeg(white, 82)
            require(compression.size <= 4194304)
            val scale = (320.0 / max(white.width, white.height)).coerceAtMost(1.0)
            val thumb = Bitmap.createScaledBitmap(white, (white.width * scale).roundToInt().coerceAtLeast(1),
                (white.height * scale).roundToInt().coerceAtLeast(1), true)
            try {
                return mapOf("image" to compression, "thumbnail" to jpeg(thumb, 77))
            } finally {
                if (thumb !== white) thumb.recycle()
            }
        } finally {
            decoded.recycle()
            white.recycle()
        }
    }

    private fun jpeg(bitmap: Bitmap, quality: Int) = ByteArrayOutputStream().use { stream ->
        check(bitmap.compress(Bitmap.CompressFormat.JPEG, quality, stream))
        stream.toByteArray()
    }

    private fun legacyDecode(uri: Uri): Bitmap {
        val resolver = activity.contentResolver
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        val longest = max(bounds.outWidth, bounds.outHeight)
        require(longest in 1..96000)
        var sample = 1
        while ((longest + sample - 1) / sample > 2048) sample *= 2
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        val decoded = resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
            ?: error("No image")
        val orientation = runCatching {
            resolver.openInputStream(uri)?.use {
                ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            }
        }.getOrNull()
        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.setScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.setRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.setScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> { matrix.setRotate(90f); matrix.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.setRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> { matrix.setRotate(-90f); matrix.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.setRotate(-90f)
        }
        val aligned = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
        if (aligned !== decoded) decoded.recycle()
        return aligned
    }
}
