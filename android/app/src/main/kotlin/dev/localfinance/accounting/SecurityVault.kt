package dev.localfinance.accounting

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal class SecurityVault(context: Context) {
    companion object { const val channelName = "dev.localfinance.accounting/security" }
    private val prefs = context.getSharedPreferences("security_policy", Context.MODE_PRIVATE)
    private val random = SecureRandom()

    private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    private fun key(alias: String, algorithm: String, purposes: Int, config: KeyGenParameterSpec.Builder.() -> Unit): SecretKey {
        (store().getKey(alias, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(algorithm, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias, purposes).apply(config).build())
        }.generateKey()
    }

    val enabled get() = prefs.contains("verifier")
    val hideAmounts get() = prefs.getBoolean("hidden", false)
    val secureScreens get() = prefs.getBoolean("secure", false)
    val biometric get() = prefs.getBoolean("biometric", false)
    val hasAutomatic get() = prefs.contains("automatic") || prefs.getBoolean("automatic_plain", false)

    fun state() = mapOf("enabled" to enabled, "hidden" to hideAmounts, "secure" to secureScreens,
        "biometric" to biometric, "automatic" to hasAutomatic)

    fun configure(hidden: Boolean?, secure: Boolean?) {
        val edit = prefs.edit()
        if (hidden != null) edit.putBoolean("hidden", hidden)
        if (secure != null) edit.putBoolean("secure", secure)
        check(edit.commit())
    }

    private fun signature(salt: ByteArray, password: String): ByteArray {
        val signer = key("ledger-pin-v1", KeyProperties.KEY_ALGORITHM_HMAC_SHA256, KeyProperties.PURPOSE_SIGN) {
            setDigests(KeyProperties.DIGEST_SHA256)
            setKeySize(256)
        }
        val bytes = password.toByteArray(Charsets.UTF_8)
        try {
            return Mac.getInstance("HmacSHA256").apply {
                init(signer)
                update(salt)
            }.doFinal(bytes)
        } finally {
            bytes.fill(0)
        }
    }

    fun verify(password: String): Int {
        if (!enabled) return 1
        val now = System.currentTimeMillis()
        val next = prefs.getLong("next_try", 0)
        if (next > now) return -(((next - now) + 999) / 1000).coerceAtMost(300).toInt()
        val stored = Base64.decode(prefs.getString("verifier", null), Base64.NO_WRAP)
        check(stored.size == 48)
        val valid = MessageDigest.isEqual(stored.copyOfRange(16, 48), signature(stored.copyOfRange(0, 16), password))
        if (valid) {
            resetAttempts()
            return 1
        }
        val failures = (prefs.getInt("attempts", 0) + 1).coerceAtMost(20)
        val wait = if (failures < 5) 0L else (30L shl (failures - 5).coerceAtMost(4)).coerceAtMost(300L)
        check(prefs.edit().putInt("attempts", failures).putLong("next_try", now + wait * 1000).commit())
        return if (wait == 0L) 0 else -wait.toInt()
    }

    fun resetAttempts() {
        check(prefs.edit().remove("attempts").remove("next_try").commit())
    }

    fun setPassword(current: String, password: String?): Int {
        val result = verify(current)
        if (result != 1) return result
        val edit = prefs.edit()
        if (password == null) {
            edit.remove("verifier").remove("biometric")
        } else {
            require(password.length in 6..128)
            val salt = ByteArray(16).also(random::nextBytes)
            edit.putString("verifier", Base64.encodeToString(salt + signature(salt, password), Base64.NO_WRAP))
        }
        check(edit.commit())
        return 1
    }

    fun setBiometric(current: String, enabled: Boolean): Int {
        check(this.enabled)
        val result = verify(current)
        if (result != 1) return result
        if (enabled) createBiometricKey()
        else store().deleteEntry("ledger-biometric-v1")
        check(prefs.edit().putBoolean("biometric", enabled).commit())
        return 1
    }

    private fun createBiometricKey(): SecretKey {
        check(android.os.Build.VERSION.SDK_INT >= 28)
        return key("ledger-biometric-v1", KeyProperties.KEY_ALGORITHM_AES, KeyProperties.PURPOSE_ENCRYPT) {
            setKeySize(256)
            setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            setUserAuthenticationRequired(true)
            setInvalidatedByBiometricEnrollment(true)
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
            } else {
                setUserAuthenticationValidityDurationSeconds(-1)
            }
        }
    }

    fun biometricCipher() = Cipher.getInstance("AES/GCM/NoPadding").apply {
        val existing = store().getKey("ledger-biometric-v1", null) as? SecretKey
            ?: error("Biometric key is unavailable")
        init(Cipher.ENCRYPT_MODE, existing)
    }

    private fun vaultKey() = key("ledger-vault-v1", KeyProperties.KEY_ALGORITHM_AES,
        KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT) {
        setKeySize(256)
        setBlockModes(KeyProperties.BLOCK_MODE_GCM)
        setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
    }

    fun setAutomatic(enabled: Boolean, password: String?) {
        require(enabled || password == null)
        val edit = prefs.edit().putBoolean("automatic_plain", enabled && password == null)
        if (password == null) edit.remove("automatic")
        else {
            require(password.length in 12..512)
            edit.putString("automatic", seal(password, "ledger-auto-backup-v1"))
        }
        check(edit.commit())
    }

    fun automaticPassword(): String? = prefs.getString("automatic", null)
        ?.let { open(it, "ledger-auto-backup-v1") }

    fun cloudProfile(): String? = prefs.getString("cloud_profile", null)
        ?.let { open(it, "ledger-webdav-v1") }

    fun setCloudProfile(value: String?) {
        val edit = prefs.edit()
        if (value == null) edit.remove("cloud_profile")
        else {
            require(value.length in 1..16384)
            edit.putString("cloud_profile", seal(value, "ledger-webdav-v1"))
        }
        check(edit.commit())
    }

    private fun seal(value: String, purpose: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, vaultKey())
        cipher.updateAAD(purpose.toByteArray(Charsets.UTF_8))
        val clear = value.toByteArray(Charsets.UTF_8)
        return try {
            check(cipher.iv.size == 12)
            Base64.encodeToString(cipher.iv + cipher.doFinal(clear), Base64.NO_WRAP)
        } finally { clear.fill(0) }
    }

    private fun open(stored: String, purpose: String): String {
        val bytes = Base64.decode(stored, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, vaultKey(), GCMParameterSpec(128, bytes.copyOfRange(0, 12)))
        cipher.updateAAD(purpose.toByteArray(Charsets.UTF_8))
        val clear = cipher.doFinal(bytes, 12, bytes.size - 12)
        return try { String(clear, Charsets.UTF_8) } finally { clear.fill(0) }
    }
}
