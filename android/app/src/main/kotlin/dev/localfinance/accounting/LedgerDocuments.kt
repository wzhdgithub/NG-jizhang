package dev.localfinance.accounting

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.util.concurrent.Executors

internal class LedgerDocuments(private val activity: Activity, messenger: BinaryMessenger) {
    companion object { const val request = 7208 }
    private data class Pending(val result: MethodChannel.Result, val source: File?, val max: Long, val named: Boolean)
    private val channel = MethodChannel(messenger, "dev.localfinance.accounting/documents")
    private val tasks = Executors.newSingleThreadExecutor()
    private var pending: Pending? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "open", "openNamed", "save" -> {
                    if (pending != null) {
                        result.error("busy", null, null)
                    } else try {
                        val saving = call.method == "save"
                        val source = if (saving) privateFile(call.argument<String>("path")!!) else null
                        val max = if (saving) 0 else (call.argument<Number>("max")?.toLong() ?: 0)
                        require(saving || max in 1..2150000000L)
                        val intent = Intent(if (saving) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .setType(if (saving) call.argument<String>("mime")!! else "*/*")
                        if (saving) intent.putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                        pending = Pending(result, source, max, call.method == "openNamed")
                        activity.startActivityForResult(intent, request)
                    } catch (_: Exception) {
                        pending = null
                        result.error("document_unavailable", null, null)
                    }
                }
                "decodeGb18030" -> tasks.execute {
                    try {
                        val source = privateFile(call.argument<String>("path")!!)
                        require(source.length() <= 24L * 1024 * 1024)
                        val decoded = charset("GB18030").newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                            .onUnmappableCharacter(CodingErrorAction.REPORT)
                            .decode(ByteBuffer.wrap(source.readBytes())).toString()
                        activity.runOnUiThread { result.success(decoded) }
                    } catch (_: Exception) {
                        activity.runOnUiThread { result.error("encoding_unavailable", null, null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun handle(resultCode: Int, uri: Uri?) {
        val item = pending ?: return
        if (resultCode != Activity.RESULT_OK || uri == null || uri.scheme != "content") {
            pending = null
            item.result.success(null)
            return
        }
        tasks.execute {
            var staging: File? = null
            val resolver = activity.contentResolver
            val value = runCatching {
                val source = item.source
                if (source != null) {
                    val output = resolver.openOutputStream(uri, "wt") ?: error("Document could not be opened")
                    output.use { destination -> source.inputStream().use { it.copyTo(destination) } }
                    true
                } else {
                    val file = File.createTempFile("document-", ".tmp", activity.noBackupFilesDir)
                    staging = file
                    val input = resolver.openInputStream(uri) ?: error("Document could not be opened")
                    input.use { stream -> file.outputStream().use { copyBounded(stream, it, item.max) } }
                    if (!item.named) file.absolutePath else {
                        val name = runCatching {
                            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                                ?.use { if (it.moveToFirst()) it.getString(0) else null }
                        }.getOrNull()
                        mapOf("path" to file.absolutePath, "name" to name?.take(256), "bytes" to file.length())
                    }
                }
            }
            if (value.isFailure) {
                staging?.delete()
                if (item.source != null) runCatching { DocumentsContract.deleteDocument(resolver, uri) }
            }
            activity.runOnUiThread {
                if (pending === item) {
                    pending = null
                    value.fold({ item.result.success(it) },
                        { item.result.error(if (it is DocumentLimit) "document_limit" else "document_io", null, null) })
                } else staging?.delete()
            }
        }
    }

    private fun privateFile(path: String): File {
        val file = File(path).canonicalFile
        val parent = activity.noBackupFilesDir.canonicalPath + File.separator
        require(file.path.startsWith(parent) && file.isFile)
        return file
    }

    private fun copyBounded(input: InputStream, output: OutputStream, limit: Long) {
        var total = 0L
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val read = input.read(buffer)
            if (read < 0) break
            total += read
            if (total > limit) throw DocumentLimit()
            output.write(buffer, 0, read)
        }
    }

    private class DocumentLimit : Exception()

    fun close() {
        channel.setMethodCallHandler(null)
        pending?.result?.success(null)
        pending = null
        tasks.shutdown()
    }
}
