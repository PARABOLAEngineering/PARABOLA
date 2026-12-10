// PARABOLA for Wear OS: a Tile and two complications fed by the phone's widget
// snapshot when one arrives, and by a small on-watch sky calculator otherwise.
// No Google Play Services here: the store edition overlay
// (scripts/apply_store_edition.sh) adds the Wearable Data Layer receiver.
// See docs/WATCH_INTEGRATIONS.md.
plugins {
    id("com.android.application")
}

android {
    namespace = "science.deptoftheunseen.parabola.wear"
    compileSdk = 36

    defaultConfig {
        // Same package as the phone app: the Wearable Data Layer only pairs apps
        // with the same application id and signing key.
        applicationId = "science.deptoftheunseen.parabola"
        minSdk = 30 // Wear OS 3
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.wear.tiles:tiles:1.6.2")
    implementation("androidx.wear.protolayout:protolayout:1.4.2")
    implementation("androidx.wear.watchface:watchface-complications-data-source:1.3.0")
    implementation("androidx.concurrent:concurrent-futures:1.1.0")
    testImplementation("junit:junit:4.13.2")
    // Real org.json for JVM tests (android.jar only has stubs).
    testImplementation("org.json:json:20250517")
}
