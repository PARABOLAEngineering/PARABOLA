pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    // AGP 9.0-9.5 bundles KGP 2.2.10, below Flutter 3.47's 2.2.20 minimum.
    // Declaring KGP 2.4.20 here aligns the plugin AGP's built-in Kotlin resolves.
    id("org.jetbrains.kotlin.jvm") version "2.4.20" apply false
}

include(":app")
// Wear OS companion (Tile + complications); see docs/WATCH_INTEGRATIONS.md.
include(":wear")
