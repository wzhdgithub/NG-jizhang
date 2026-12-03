package dev.localfinance.accounting

internal data class UpdateApkIdentity(
    val packageName: String,
    val versionName: String?,
    val versionCode: Long,
    val minimumSdk: Int?,
    val signingCertificates: Set<String>,
) {
    fun rejection(installed: UpdateApkIdentity, expected: UpdateApkIdentity, deviceSdk: Int): String? =
        when {
            packageName != installed.packageName -> "package"
            versionCode <= installed.versionCode || versionCode != expected.versionCode ||
                versionName != expected.versionName -> "version"
            minimumSdk == null -> "integrity"
            minimumSdk != expected.minimumSdk || minimumSdk > deviceSdk -> "incompatible"
            signingCertificates.isEmpty() || signingCertificates != installed.signingCertificates -> "signature"
            else -> null
        }
}
