package dev.localfinance.accounting

import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

internal object AndroidFeatures {
    const val channel = "dev.localfinance.accounting/android-features"
    const val quickAction = "dev.localfinance.accounting.QUICK_ENTRY"
    const val captureAction = "dev.localfinance.accounting.CAPTURE"
    const val assetsAction = "dev.localfinance.accounting.ACCOUNTS"
    var updated: (() -> Unit)? = null

    fun notificationAccess(context: Context): Boolean {
        val listener = ComponentName(context, PaymentInbox::class.java)
        return if (Build.VERSION.SDK_INT >= 27) {
            context.getSystemService(NotificationManager::class.java)
                ?.isNotificationListenerAccessGranted(listener) == true
        } else {
            Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners")
                .orEmpty().split(':').any { ComponentName.unflattenFromString(it) == listener }
        }
    }
}

internal object PaymentQueue {
    private val lock = Any()
    private const val name = "payment_capture"
    private const val age = 14L * 24 * 60 * 60 * 1000

    private fun prefs(context: Context) = context.getSharedPreferences(name, Context.MODE_PRIVATE)
    private fun file(context: Context) = AtomicFile(File(context.noBackupFilesDir, "payment-inbox.json"))
    fun enabled(context: Context) = prefs(context).getBoolean("enabled", false)

    fun configure(context: Context, allow: Boolean) = synchronized(lock) {
        val editing = prefs(context).edit().putBoolean("enabled", allow)
        if (allow && !enabled(context)) editing.putLong("enabledAt", System.currentTimeMillis())
        check(editing.commit())
        if (!allow) file(context).delete()
    }

    private fun read(context: Context): List<JSONObject> {
        val queue = file(context)
        val raw = try {
            JSONArray(queue.readFully().toString(Charsets.UTF_8))
        } catch (_: java.io.FileNotFoundException) {
            return emptyList()
        }
        val after = System.currentTimeMillis() - age
        return (0 until raw.length()).map { raw.getJSONObject(it) }.filter { it.getLong("at") >= after }
    }

    private fun write(context: Context, values: List<JSONObject>) {
        val queue = file(context)
        val stream = queue.startWrite()
        try {
            stream.write(JSONArray(values).toString().toByteArray(Charsets.UTF_8))
            queue.finishWrite(stream)
        } catch (error: Exception) {
            queue.failWrite(stream)
            throw error
        }
    }

    fun offer(context: Context, value: PaymentCandidate, time: Long): Boolean = synchronized(lock) {
        if (!enabled(context) || !AndroidFeatures.notificationAccess(context) ||
            time < prefs(context).getLong("enabledAt", Long.MAX_VALUE)) return false
        val active = read(context)
        if (active.any { it.getString("fingerprint") == value.fingerprint } || active.size >= 256) return false
        write(context, active + JSONObject().apply {
            put("source", value.source)
            put("kind", value.kind)
            put("minor", value.minor)
            put("fingerprint", value.fingerprint)
            put("at", time)
        })
        true
    }

    fun pull(context: Context): List<Map<String, Any>> = synchronized(lock) {
        if (!enabled(context) || !AndroidFeatures.notificationAccess(context)) return emptyList()
        read(context).map { candidate -> mapOf(
            "source" to candidate.getString("source"),
            "kind" to candidate.getString("kind"),
            "minor" to candidate.getLong("minor"),
            "fingerprint" to candidate.getString("fingerprint"),
            "at" to candidate.getLong("at")
        ) }
    }

    fun acknowledge(context: Context, fingerprints: Set<String>) = synchronized(lock) {
        if (fingerprints.isEmpty() || !enabled(context)) return
        write(context, read(context).filterNot { it.getString("fingerprint") in fingerprints })
    }
}

class PaymentInbox : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val source = sbn.packageName
        if (source != PaymentText.WECHAT && source != PaymentText.ALIPAY) return
        if (!PaymentQueue.enabled(this) || !AndroidFeatures.notificationAccess(this)) return
        val extras = sbn.notification.extras ?: return
        if (sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val body = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
            ?: extras.getCharSequence(Notification.EXTRA_TEXT)
            ?: return
        val parsed = PaymentText.parse(source, title, body.toString(), sbn.key, sbn.postTime) ?: return
        if (runCatching { PaymentQueue.offer(this, parsed, sbn.postTime) }.getOrDefault(false)) {
            AndroidFeatures.updated?.invoke()
        }
    }
}
