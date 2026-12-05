package dev.localfinance.accounting

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.StatFs
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.IOException
import java.security.DigestInputStream
import java.security.MessageDigest
import java.util.zip.ZipFile

internal class UpdateBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val directory get() = File(activity.noBackupFilesDir, "updates")
    private val manager get() = activity.packageManager
    private val installer get() = manager.packageInstaller
    private val preferences get() = activity.getSharedPreferences("app_updates", Context.MODE_PRIVATE)
    private var permissionRequest: MethodChannel.Result? = null
    private val channel = MethodChannel(messenger, "dev.localfinance.accounting/updates",
        StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())

    private val installationChanged: (String) -> Unit = { status ->
        channel.invokeMethod("installationChanged", status)
    }

    init {
        UpdateInstallReceiver.changed = installationChanged
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "directory" -> result.success(directory.absolutePath)
                    "unmeteredWifi" -> result.success(unmeteredWifi())
                    "space" -> result.success(StatFs(activity.noBackupFilesDir.absolutePath).availableBytes)
                    "settings" -> result.success(preferences.all.filterKeys { it in preferenceKeys })
                    "save" -> save(call, result)
                    "verify" -> {
                        validate(call)
                        result.success(null)
                    }
                    "install" -> {
                        if (!canInstall()) throw UpdateFailure("permission")
                        stage(call)
                        result.success(null)
                    }
                    "canInstall" -> result.success(canInstall())
                    "requestPermission" -> activity.runOnUiThread { requestPermission(result) }
                    "confirm" -> activity.runOnUiThread { confirm(result) }
                    "abandon" -> activity.runOnUiThread { abandon(result) }
                    "openLink" -> activity.runOnUiThread { openLink(call, result) }
                    else -> result.notImplemented()
                }
            } catch (error: UpdateFailure) {
                result.error(error.code, null, null)
            } catch (_: SecurityException) {
                result.error("permission", null, null)
            } catch (_: IOException) {
                result.error("storage", null, null)
            } catch (_: Exception) {
                result.error("installer", null, null)
            }
        }
    }

    private fun save(call: MethodCall, result: MethodChannel.Result) {
        val values = requireNotNull(call.arguments as? Map<*, *>)
        val editor = preferences.edit()
        for ((rawKey, value) in values) {
            val key = rawKey as String
            when (key) {
                "auto", "lastSuccess", "wifiDownload" -> editor.putBoolean(key, value as Boolean)
                "lastAttempt", "skipped", "snoozedCode", "snoozedUntil" ->
                    editor.putLong(key, (value as Number).toLong())
                "preferred", "sourceOrigin" -> {
                    val origin = value as String
                    require(origin in setOf("automatic", "gitee", "github"))
                    editor.putString(key, origin)
                }
                "envelope" -> {
                    val text = value as String
                    require(text.length <= 128 * 1024)
                    editor.putString(key, text)
                }
                else -> error("Unknown update preference")
            }
        }
        if (!editor.commit()) throw IOException()
        result.success(null)
    }

    private fun unmeteredWifi(): Boolean {
        val network = activity.getSystemService(ConnectivityManager::class.java)
        val active = network.activeNetwork ?: return false
        val capabilities = network.getNetworkCapabilities(active) ?: return false
        return capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
            capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) &&
            capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    private fun canInstall() = Build.VERSION.SDK_INT < 26 || manager.canRequestPackageInstalls()

    private fun requestPermission(result: MethodChannel.Result) {
        if (canInstall()) {
            result.success(true)
            return
        }
        if (permissionRequest != null) {
            result.error("permission", null, null)
            return
        }
        permissionRequest = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.fromParts("package", activity.packageName, null)), permissionCode)
        } catch (_: Exception) {
            permissionRequest = null
            result.error("permission", null, null)
        }
    }

    fun permissionReturned() {
        permissionRequest?.success(runCatching { canInstall() }.getOrDefault(false))
        permissionRequest = null
    }

    private fun openLink(call: MethodCall, result: MethodChannel.Result) {
        try {
            val link = requireNotNull(call.arguments as? String)
            require(link in setOf(projectHome, "$projectHome/issues"))
            activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link))
                .addCategory(Intent.CATEGORY_BROWSABLE))
            result.success(null)
        } catch (_: Exception) {
            result.error("unavailable", null, null)
        }
    }

    private fun validate(call: MethodCall): File {
        val digest = requireNotNull(call.argument<String>("sha256"))
        if (!Regex("^[0-9a-f]{64}$").matches(digest)) throw UpdateFailure("integrity")
        val file = File(requireNotNull(call.argument<String>("path"))).canonicalFile
        if (file.parentFile != directory.canonicalFile || !file.isFile ||
            file.name !in setOf("$digest.apk", "$digest.part.apk")) throw UpdateFailure("integrity")
        val bytes = call.argument<Number>("bytes")?.toLong()
        if (file.length() !in 1..(512L * 1024 * 1024) ||
            (bytes != null && bytes != file.length())) throw UpdateFailure("integrity")

        @Suppress("DEPRECATION")
        val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
            else PackageManager.GET_SIGNATURES
        @Suppress("DEPRECATION")
        val archive = manager.getPackageArchiveInfo(file.path, flags)
            ?: throw UpdateFailure("integrity")
        @Suppress("DEPRECATION")
        val installed = manager.getPackageInfo(activity.packageName, flags)
        val installedIdentity = identity(installed)
        val expected = installedIdentity.copy(
            versionCode = call.argument<Number>("code")?.toLong() ?: throw UpdateFailure("version"),
            versionName = call.argument<String>("name") ?: throw UpdateFailure("version"),
            minimumSdk = call.argument<Int>("minimumSdk"),
        )
        identity(archive).rejection(installedIdentity, expected, Build.VERSION.SDK_INT)?.let {
            throw UpdateFailure(it)
        }
        ZipFile(file).use { zip ->
            val supported = Build.SUPPORTED_ABIS.toSet()
            val compatible = zip.entries().asSequence().any { entry ->
                val path = entry.name.split('/', limit = 3)
                path.size == 3 && path[0] == "lib" &&
                    path[1] in supported && path[2].endsWith(".so")
            }
            if (!compatible) throw UpdateFailure("incompatible")
        }
        return file
    }

    @Suppress("DEPRECATION")
    private fun identity(info: PackageInfo): UpdateApkIdentity {
        val modern = Build.VERSION.SDK_INT >= 28
        val signers = if (modern) info.signingInfo?.apkContentsSigners else info.signatures
        return UpdateApkIdentity(
            info.packageName,
            info.versionName,
            if (modern) info.longVersionCode else info.versionCode.toLong(),
            info.applicationInfo?.minSdkVersion,
            signers?.map { it.toCharsString() }?.toSet().orEmpty(),
        )
    }

    private fun stage(call: MethodCall) {
        if (UpdateInstallReceiver.currentSession != null) throw UpdateFailure("installer")
        val file = validate(call)
        val size = file.length()
        if (StatFs(directory.absolutePath).availableBytes < size + 16 * 1024 * 1024) {
            throw UpdateFailure("storage")
        }
        installer.mySessions.forEach { installer.abandonSession(it.sessionId) }
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(activity.packageName)
        params.setSize(size)
        if (Build.VERSION.SDK_INT >= 31) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED)
        }
        val sessionId = installer.createSession(params)
        UpdateInstallReceiver.currentSession = sessionId
        try {
            installer.openSession(sessionId).use { session ->
                val digest = MessageDigest.getInstance("SHA-256")
                session.openWrite("base.apk", 0, size).use { output ->
                    DigestInputStream(file.inputStream(), digest).use { input ->
                        if (input.copyTo(output, 128 * 1024) != size) throw UpdateFailure("integrity")
                    }
                    val hash = digest.digest().joinToString("") { "%02x".format(it) }
                    if (hash != call.argument<String>("sha256")) throw UpdateFailure("integrity")
                    session.fsync(output)
                }
                val callback = Intent(activity, UpdateInstallReceiver::class.java)
                    .setAction(UpdateInstallReceiver.action).putExtra("session", sessionId)
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                if (!preferences.edit()
                        .putLong("stagedCode", requireNotNull(call.argument<Number>("code")).toLong())
                        .putString("stagedHash", call.argument<String>("sha256")).commit()) {
                    throw UpdateFailure("storage")
                }
                session.commit(PendingIntent.getBroadcast(activity, sessionId, callback, flags).intentSender)
            }
        } catch (error: Exception) {
            runCatching { installer.abandonSession(sessionId) }
            UpdateInstallReceiver.reset()
            throw error
        }
    }

    private fun confirm(result: MethodChannel.Result) {
        val intent = UpdateInstallReceiver.confirmation
        try {
            activity.startActivity(requireNotNull(intent))
            UpdateInstallReceiver.confirmation = null
            result.success(null)
        } catch (_: Exception) {
            runCatching { UpdateInstallReceiver.currentSession?.let(installer::abandonSession) }
            UpdateInstallReceiver.reset()
            result.error("installer", null, null)
        }
    }

    private fun abandon(result: MethodChannel.Result) {
        try {
            UpdateInstallReceiver.currentSession?.let(installer::abandonSession)
            UpdateInstallReceiver.reset()
            installationChanged("cancelled")
            result.success(null)
        } catch (_: Exception) {
            result.error("installer", null, null)
        }
    }

    fun close() {
        permissionRequest?.success(false)
        permissionRequest = null
        if (UpdateInstallReceiver.changed === installationChanged) UpdateInstallReceiver.changed = null
        channel.setMethodCallHandler(null)
    }

    private class UpdateFailure(val code: String) : Exception()

    companion object {
        const val permissionCode = 6212
        private const val projectHome = "https://github.com/wzhdgithub/NG-jizhang"
        private val preferenceKeys = setOf(
            "auto", "wifiDownload", "preferred", "sourceOrigin", "lastSuccess", "lastAttempt", "skipped", "envelope", "snoozedCode", "snoozedUntil",
        )
    }
}

class UpdateInstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            cleanInstalledPackage(context)
            return
        }
        if (intent.action != action) return
        val session = intent.getIntExtra("session", -1)
        if (session != currentSession) return
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            @Suppress("DEPRECATION")
            val prompt = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
            if (prompt != null) {
                confirmation = prompt
                changed?.invoke("confirmation")
                return
            }
            runCatching { context.packageManager.packageInstaller.abandonSession(session) }
        }
        reset()
        changed?.invoke(when (status) {
            PackageInstaller.STATUS_SUCCESS -> "success"
            PackageInstaller.STATUS_FAILURE_ABORTED -> "cancelled"
            PackageInstaller.STATUS_FAILURE_BLOCKED -> "permission"
            PackageInstaller.STATUS_FAILURE_STORAGE -> "storage"
            PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "incompatible"
            else -> "installer"
        })
    }

    @Suppress("DEPRECATION")
    private fun cleanInstalledPackage(context: Context) {
        val prefs = context.getSharedPreferences("app_updates", Context.MODE_PRIVATE)
        val code = prefs.getLong("stagedCode", Long.MAX_VALUE)
        val hash = prefs.getString("stagedHash", null) ?: return
        if (!Regex("^[0-9a-f]{64}$").matches(hash)) return
        val installed = context.packageManager.getPackageInfo(context.packageName, 0)
        val installedCode = if (Build.VERSION.SDK_INT >= 28) installed.longVersionCode else installed.versionCode.toLong()
        if (installedCode < code) return
        val directory = File(context.noBackupFilesDir, "updates")
        val cleared = listOf("$hash.apk", "$hash.part.apk").all { name ->
            val file = File(directory, name)
            !file.exists() || file.delete()
        }
        if (cleared) prefs.edit().remove("stagedCode").remove("stagedHash").apply()
    }

    companion object {
        const val action = "dev.localfinance.accounting.UPDATE_INSTALL_STATUS"
        @Volatile var currentSession: Int? = null
        var confirmation: Intent? = null
        var changed: ((String) -> Unit)? = null

        fun reset() {
            confirmation = null
            currentSession = null
        }
    }
}
