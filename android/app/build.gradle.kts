import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val targetFile = providers.gradleProperty("target").orNull?.replace('\\', '/').orEmpty()
val performanceSandbox = targetFile.endsWith("tool/performance_main.dart")
val sandboxDefine = Base64.getEncoder()
    .encodeToString("ACCOUNTING_SETTINGS_SANDBOX=true".toByteArray(Charsets.UTF_8))
val settingsSandbox = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(',').contains(sandboxDefine)
val updateSandboxDefine = Base64.getEncoder()
    .encodeToString("ACCOUNTING_UPDATE_SANDBOX=true".toByteArray(Charsets.UTF_8))
val updateSandbox = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(',').contains(updateSandboxDefine)

val releaseSigning = providers.environmentVariable("ACCOUNTING_RELEASE_KEYSTORE").orNull
val releaseSigningRequired = providers.environmentVariable("ACCOUNTING_REQUIRE_RELEASE_SIGNING").orNull == "true"
require(!releaseSigningRequired || releaseSigning != null) { "Release keystore is required" }

android {
    if (releaseSigning != null) {
        signingConfigs.create("official") {
            storeFile = file(releaseSigning)
            storePassword = providers.environmentVariable("ACCOUNTING_STORE_PASSWORD").get()
            keyAlias = providers.environmentVariable("ACCOUNTING_KEY_ALIAS").get()
            keyPassword = providers.environmentVariable("ACCOUNTING_KEY_PASSWORD").get()
        }
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("official")
    }
    namespace = "dev.localfinance.accounting"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Temporary application ID for development builds.
        applicationId = when {
            performanceSandbox -> "dev.localfinance.accounting.benchmark"
            settingsSandbox -> "dev.localfinance.accounting.settingsqa"
            updateSandbox -> "dev.localfinance.accounting.updateqa"
            else -> "dev.localfinance.accounting"
        }
        manifestPlaceholders["ledgerAppLabel"] = when {
            performanceSandbox -> "记账（Profile 测试）"
            settingsSandbox -> "记账（设置测试）"
            updateSandbox -> "记账（更新测试）"
            else -> "NG 记账"
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // The version code matches across APKs so either can be updated in place.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// The standalone ARM64 download can trade extraction at install time for a smaller APK.
if (providers.gradleProperty("ledgerCompactArm64").orNull == "true") {
    require(providers.gradleProperty("target-platform").orNull == "android-arm64" &&
        providers.gradleProperty("split-per-abi").orNull == "true") {
        "The compact APK requires --target-platform android-arm64 --split-per-abi"
    }
    androidComponents.onVariants(androidComponents.selector().withBuildType("release")) { variant ->
        variant.packaging.jniLibs.useLegacyPackaging.set(true)
    }
}

dependencies {
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.21.1")
    implementation("org.opencv:opencv:4.12.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    testImplementation("junit:junit:4.13.2")
}
