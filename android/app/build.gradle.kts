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

android {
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
            else -> "dev.localfinance.accounting"
        }
        manifestPlaceholders["ledgerAppLabel"] = when {
            performanceSandbox -> "记账（Profile 测试）"
            settingsSandbox -> "记账（设置测试）"
            else -> "记账（开发版）"
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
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

dependencies {
    implementation(files("libs/tesseract4android-4.9.0.aar"))
    testImplementation("junit:junit:4.13.2")
}
