package dev.localfinance.accounting

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class UpdateApkIdentityTest {
    private val installed = UpdateApkIdentity("isolated.package", "1.0.0", 10, 24, setOf("certificate-a"))
    private val release = installed.copy(versionName = "1.1.0", versionCode = 11)

    @Test
    fun rejectsWrongPackageOrIncompatibleSigningCertificate() {
        assertEquals("package", release.copy(packageName = "other.package").rejection(installed, release, 35))
        assertEquals("signature", release.copy(signingCertificates = setOf("certificate-b")).rejection(installed, release, 35))
        assertEquals("signature", release.copy(signingCertificates = emptySet()).rejection(installed, release, 35))
        assertEquals("signature", release.rejection(installed.copy(signingCertificates = emptySet()), release, 35))
        assertNull(release.rejection(installed, release, 35))
    }

    @Test
    fun rejectsVersionAndDeviceIncompatibilities() {
        assertEquals("version", release.copy(versionCode = 10).rejection(installed, release, 35))
        assertEquals("version", release.copy(versionCode = 12).rejection(installed, release, 35))
        assertEquals("version", release.copy(versionName = "unrelated").rejection(installed, release, 35))
        assertEquals("integrity", release.copy(minimumSdk = null).rejection(installed, release, 35))
        assertEquals("incompatible", release.copy(minimumSdk = 26).rejection(installed, release, 35))
        assertEquals("incompatible", release.rejection(installed, release, 23))
    }
}
