package dev.localfinance.accounting

import android.app.usage.StorageStatsManager
import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Build
import android.os.storage.StorageManager
import java.io.File

internal object AppStorage {
    private data class PlatformStorage(val installed: Long, val data: Long, val cache: Long)

    private val workName = Regex("(?:snapshot|portable|restore|export|dav-sync|dav-backup|dav-restore)-[A-Za-z0-9]{6,}")
    private val documentName = Regex("document--?[0-9]+\\.tmp")
    private val updateName = Regex("[0-9a-f]{64}\\.(?:part\\.)?apk")
    private val ledgerFiles = setOf("ledger.sqlite", "ledger.sqlite-wal", "ledger.sqlite-shm", "ledger.sqlite-journal")
    private var recovered = false

    // The activity and the background Flutter engine share one Android process.
    // Run before either can start a file task, so these paths have no live owner.
    @Synchronized
    fun recover(context: Context) {
        if (recovered) return
        val root = context.noBackupFilesDir.canonicalFile
        root.listFiles().orEmpty().filter(::isWork).forEach(::deleteTree)
        val tessdata = File(root, "ocr-models-4.1.0/tessdata")
        for (model in listOf("eng.traineddata", "chi_sim.traineddata")) {
            for (suffix in listOf("", ".new", ".bak")) deleteTree(File(tessdata, model + suffix))
        }
        tessdata.delete()
        tessdata.parentFile?.delete()
        if (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE == 0) {
            val flutter = context.getDir("flutter", Context.MODE_PRIVATE).canonicalFile
            val assets = File(flutter, "flutter_assets")
            for (file in listOf("kernel_blob.bin", "isolate_snapshot_data", "vm_snapshot_data")) {
                deleteTree(File(assets, file))
            }
            assets.delete()
            flutter.listFiles().orEmpty().filter {
                it.isFile && it.name.matches(Regex("res_timestamp-[0-9]+-[0-9]+"))
            }.forEach(::deleteTree)
        }
        recovered = true
    }

    fun stats(context: Context): Map<String, Long> {
        val root = context.noBackupFilesDir.canonicalFile
        val files = root.listFiles().orEmpty()
        val app = context.applicationInfo
        val packageBytes = File(app.sourceDir).length() + app.splitSourceDirs.orEmpty().sumOf { File(it).length() }
        val system = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) runCatching {
            val volume = context.getSystemService(StorageManager::class.java).getUuidForPath(File(app.dataDir))
            val stats = context.getSystemService(StorageStatsManager::class.java)
                .queryStatsForPackage(volume, context.packageName, android.os.Process.myUserHandle())
            PlatformStorage(stats.appBytes, (stats.dataBytes - stats.cacheBytes).coerceAtLeast(0L), stats.cacheBytes)
        }.getOrNull() else null
        val cache = system?.cache ?: bytes(context.cacheDir.canonicalFile) + bytes(context.codeCacheDir.canonicalFile)
        val data = system?.data
            ?: File(app.dataDir).canonicalFile.listFiles().orEmpty()
                .filterNot { it.name == "cache" || it.name == "code_cache" }.sumOf(::bytes)
        return mapOf(
            "installed" to (system?.installed ?: packageBytes + bytes(File(app.nativeLibraryDir))),
            "data" to data,
            "cache" to cache,
            "database" to files.filter { it.name in ledgerFiles }.sumOf(::bytes),
            "backups" to bytes(File(root, "backups")),
            "temporary" to files.filter(::isWork).sumOf(::bytes),
            "updates" to File(root, "updates").listFiles().orEmpty()
                .filter { it.name.matches(updateName) }.sumOf(::bytes),
        )
    }

    private fun isWork(file: File) = (file.isDirectory && file.name.matches(workName)) ||
        (file.isFile && file.name.matches(documentName))

    private fun isLocal(file: File) = runCatching { file.canonicalFile == file.absoluteFile }.getOrDefault(false)

    private fun bytes(file: File): Long = when {
        !isLocal(file) -> 0L
        file.isDirectory -> file.listFiles().orEmpty().sumOf(::bytes)
        file.isFile -> file.length()
        else -> 0L
    }

    private fun deleteTree(file: File) {
        if (!isLocal(file)) return
        if (file.isDirectory) file.listFiles().orEmpty().forEach(::deleteTree)
        file.delete()
    }
}
