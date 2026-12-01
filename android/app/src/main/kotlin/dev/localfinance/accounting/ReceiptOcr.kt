package dev.localfinance.accounting

import android.content.Context
import android.graphics.BitmapFactory
import android.util.AtomicFile
import com.googlecode.tesseract.android.TessBaseAPI
import java.io.File

internal object ReceiptOcr {
    private const val LIMIT = 4194304
    private const val MAX_EDGE = 2048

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

    fun read(context: Context, bytes: ByteArray): Map<String, String> {
        require(bytes.size in 1..LIMIT)
        val dimensions = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, dimensions)
        require(dimensions.outWidth in 1..MAX_EDGE && dimensions.outHeight in 1..MAX_EDGE)
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: error("No receipt image")
        try {
            val model = prepare(context)
            val engine = TessBaseAPI()
            try {
                check(engine.init(model.absolutePath, "chi_sim+eng", TessBaseAPI.OEM_LSTM_ONLY))
                engine.setPageSegMode(TessBaseAPI.PageSegMode.PSM_AUTO)
                engine.setImage(bitmap)
                return mapOf(
                    "text" to engine.getUTF8Text().orEmpty().trim().take(16000),
                    "fingerprint" to sha256Hex(bytes),
                )
            } finally {
                engine.recycle()
            }
        } finally {
            bitmap.recycle()
        }
    }
}
