plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val performanceSandbox = providers.gradleProperty("target").orNull
    ?.replace('\\', '/')?.endsWith("tool/performance_main.dart") == true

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
        applicationId = if (performanceSandbox) {
            "dev.localfinance.accounting.benchmark"
        } else "dev.localfinance.accounting"
        manifestPlaceholders["ledgerAppLabel"] = if (performanceSandbox) {
            "记账（Profile 测试）"
        } else "记账（开发版）"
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
