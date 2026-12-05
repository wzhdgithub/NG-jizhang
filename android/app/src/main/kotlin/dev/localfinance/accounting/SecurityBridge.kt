package dev.localfinance.accounting

import android.app.Activity
import android.content.ClipboardManager
import android.content.ClipData
import android.os.PersistableBundle
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.hardware.fingerprint.FingerprintManager
import android.os.Build
import android.os.CancellationSignal
import android.view.View
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

internal class SecurityBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val vault = SecurityVault(activity)
    private val channel = MethodChannel(messenger, SecurityVault.channelName)
    private val tasks = Executors.newSingleThreadExecutor()
    private var cancellation: CancellationSignal? = null
    private var background = true
    private val curtain = requireNotNull(activity.getDrawable(R.drawable.ledger_task_background)).mutate()
    private var curtainVisible = false
    private val resizeCurtain = View.OnLayoutChangeListener { view, _, _, _, _, _, _, _, _ ->
        curtain.setBounds(0, 0, view.width, view.height)
    }

    init {
        if (Build.VERSION.SDK_INT >= 33) activity.setRecentsScreenshotEnabled(false)
        updateScreenshotPolicy()
        channel.setMethodCallHandler { call, reply ->
            when (call.method) {
                "state" -> reply.success(vault.state() + ("biometricAvailable" to available()))
                "privacy" -> {
                    vault.configure(call.argument<Boolean>("hidden"), call.argument<Boolean>("secure"))
                    updateScreenshotPolicy()
                    widgetTasks.execute { LedgerWidgets.systemChanged(activity.applicationContext, null) }
                    reply.success(null)
                }
                "copyRecovery" -> {
                    val secret = call.argument<String>("secret").orEmpty()
                    require(secret.length in 12..512)
                    val clip = ClipData.newPlainText("", secret)
                    clip.description.extras = PersistableBundle().apply {
                        putBoolean("android.content.extra.IS_SENSITIVE", true)
                    }
                    activity.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
                    reply.success(null)
                }
                "biometric" -> authenticate(reply, call.argument<String>("title").orEmpty(),
                    call.argument<String>("cancel").orEmpty())
                "cloudNetwork" -> reply.success(cloudNetwork(activity))
                "verify", "setPassword", "setBiometric", "setAutomatic", "cloudProfile", "setCloudProfile" -> tasks.execute {
                    try {
                        val current = call.argument<String>("current").orEmpty()
                        val result = when (call.method) {
                            "verify" -> vault.verify(current)
                            "setPassword" -> vault.setPassword(current, call.argument<String>("password"))
                            "setBiometric" -> vault.setBiometric(current, call.argument<Boolean>("enabled") == true)
                            "cloudProfile" -> vault.cloudProfile()
                            "setCloudProfile" -> vault.setCloudProfile(call.argument<String>("profile"))
                            else -> vault.setAutomatic(
                                call.argument<Boolean>("enabled") == true, call.argument<String>("password")
                            )
                        }
                        if (call.method == "setPassword" && result == 1) {
                            widgetTasks.execute { LedgerWidgets.systemChanged(activity.applicationContext, null) }
                        }
                        activity.runOnUiThread { reply.success(if (result is Int || result is String) result else null) }
                    } catch (_: Exception) {
                        activity.runOnUiThread { reply.error("security_unavailable", null, null) }
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }

    private fun available(): Boolean {
        if (Build.VERSION.SDK_INT < 28) return false
        return if (Build.VERSION.SDK_INT >= 30) {
            activity.getSystemService(BiometricManager::class.java)
                ?.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) == BiometricManager.BIOMETRIC_SUCCESS
        } else if (Build.VERSION.SDK_INT >= 29) {
            activity.getSystemService(BiometricManager::class.java)
                ?.canAuthenticate() == BiometricManager.BIOMETRIC_SUCCESS
        } else {
            activity.getSystemService(FingerprintManager::class.java)?.let {
                it.isHardwareDetected && it.hasEnrolledFingerprints()
            } == true
        }
    }

    private fun authenticate(reply: MethodChannel.Result, title: String, cancel: String) {
        if (Build.VERSION.SDK_INT < 28 || !vault.enabled || !vault.biometric ||
            !available() || cancellation != null) {
            reply.success(false)
            return
        }
        try {
            val signal = CancellationSignal()
            cancellation = signal
            fun done(ok: Boolean) {
                if (cancellation !== signal) return
                cancellation = null
                reply.success(ok)
            }
            val prompt = BiometricPrompt.Builder(activity).setTitle(title)
                .setNegativeButton(cancel, activity.mainExecutor) { _, _ -> done(false) }
            if (Build.VERSION.SDK_INT >= 30) {
                prompt.setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            }
            prompt.build().authenticate(BiometricPrompt.CryptoObject(vault.biometricCipher()),
                signal, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) = done(false)
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                        done(runCatching {
                            val cipher = result.cryptoObject?.cipher ?: error("Missing authenticated key")
                            cipher.doFinal(byteArrayOf(1))
                            vault.resetAttempts()
                            true
                        }.getOrDefault(false))
                    }
                })
        } catch (_: Exception) {
            cancellation = null
            reply.success(false)
        }
    }

    fun applyWindowPrivacy(background: Boolean) {
        this.background = background
        updateScreenshotPolicy()
        val decor = activity.window.decorView
        if (background && !curtainVisible) {
            curtain.setBounds(0, 0, decor.width, decor.height)
            decor.overlay.add(curtain)
            decor.addOnLayoutChangeListener(resizeCurtain)
        } else if (!background && curtainVisible) {
            decor.removeOnLayoutChangeListener(resizeCurtain)
            decor.overlay.remove(curtain)
        }
        curtainVisible = background
    }

    private fun updateScreenshotPolicy() {
        val flag = WindowManager.LayoutParams.FLAG_SECURE
        if (background || vault.secureScreens) activity.window.addFlags(flag)
        else activity.window.clearFlags(flag)
    }

    fun close() {
        cancellation?.cancel()
        activity.window.decorView.removeOnLayoutChangeListener(resizeCurtain)
        activity.window.decorView.overlay.remove(curtain)
        channel.setMethodCallHandler(null)
        tasks.shutdown()
    }
}
