import java.io.File
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // Kotlin comes from AGP 9's built-in Kotlin. The Flutter Gradle Plugin must follow AGP.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties().apply {
    if (keyPropertiesFile.isFile) {
        FileInputStream(keyPropertiesFile).use { load(it) }
    }
}

fun resolveReleaseSigningValue(propKey: String, envKey: String): String? =
    keyProperties.getProperty(propKey)?.trim()?.takeIf { it.isNotEmpty() }
        ?: System.getenv(envKey)?.trim()?.takeIf { it.isNotEmpty() }

val releaseStorePath = resolveReleaseSigningValue("storeFile", "PARABOLA_KEYSTORE_PATH")
val releaseStorePassword = resolveReleaseSigningValue("storePassword", "PARABOLA_KEYSTORE_PASSWORD")
val releaseKeyAlias = resolveReleaseSigningValue("keyAlias", "PARABOLA_KEY_ALIAS")
val releaseKeyPassword = resolveReleaseSigningValue("keyPassword", "PARABOLA_KEY_PASSWORD")
val resolvedReleaseStoreFile = releaseStorePath?.let { raw ->
    // Java does not expand "~", so "~/PARABOLA.keystore" would resolve inside the project.
    val path = if (raw == "~" || raw.startsWith("~/")) System.getProperty("user.home") + raw.substring(1) else raw
    val direct = File(path)
    if (direct.isAbsolute) direct else rootProject.file(path)
}
val hasReleaseKeystore =
    resolvedReleaseStoreFile?.isFile == true &&
        releaseStorePassword != null &&
        releaseKeyAlias != null &&
        releaseKeyPassword != null

val unsignedRelease =
    (project.findProperty("parabolaUnsignedRelease")?.toString() == "true") ||
        (System.getenv("PARABOLA_UNSIGNED_RELEASE") == "1")

val customNdkDir: File? =
    listOfNotNull(
        System.getenv("ANDROID_NDK_HOME"),
        System.getenv("ANDROID_NDK_ROOT"),
        "/opt/android-ndk"
    )
        .map { File(it) }
        .firstOrNull { File(it, "source.properties").isFile }

val customNdkRevision: String? =
    customNdkDir
        ?.let { dir ->
            File(dir, "source.properties")
                .readLines()
                .firstOrNull { it.startsWith("Pkg.Revision") }
                ?.substringAfter("=")
                ?.trim()
                ?.takeIf { it.isNotEmpty() }
        }

android {
    androidResources {
        noCompress += listOf("ephe", "bin")
    }
    namespace = "science.deptoftheunseen.parabola"
    compileSdk = flutter.compileSdkVersion
    if (customNdkDir != null && customNdkRevision != null) {
        ndkVersion = customNdkRevision
        ndkPath = customNdkDir.absolutePath
    } else {
        ndkVersion = flutter.ndkVersion
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "science.deptoftheunseen.parabola"
        // Android 7.0 (API 24) is the oldest platform Flutter 3.50 supports.
        // Keep this explicit so a future Flutter default can never silently
        // raise the floor without a documented compatibility review; if the
        // Flutter default is higher, follow it (the engine requires it).
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        val overrideVersionCode =
            (project.findProperty("parabolaVersionCode") as? String)?.trim()?.toIntOrNull()
        val overrideVersionName =
            (project.findProperty("parabolaVersionName") as? String)?.trim()?.takeIf { it.isNotEmpty() }
        // Without an explicit code (release scripts pass one), use the git
        // commit count so every build from a new commit installs as newer and
        // is told apart in Settings > Apps. An explicit --build-number still wins.
        val gitCommitCount = runCatching {
            providers.exec {
                commandLine("git", "rev-list", "--count", "HEAD")
                isIgnoreExitValue = true
            }.standardOutput.asText.get().trim().toIntOrNull()
        }.getOrNull()
        versionCode = overrideVersionCode
            ?: flutter.versionCode.takeIf { it > 1 }
            ?: gitCommitCount
            ?: flutter.versionCode
        versionName = overrideVersionName ?: flutter.versionName
    }

    packaging {
        jniLibs {
            useLegacyPackaging = false
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                storeFile = resolvedReleaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = when {
                unsignedRelease -> null
                hasReleaseKeystore -> signingConfigs.getByName("release")
                else -> null
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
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
    implementation("com.google.zxing:core:3.5.3")
    // JVM unit tests only (ChartWheelLogicTest); same versions as :wear, nothing ships.
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
}

val buildRustAndroidJni by tasks.registering(Exec::class) {
    group = "build"
    description = "Builds and strips Rust/C LaminarOne JNI libraries (libparabola.so)."
    val jniScript = project.file("../../../scripts/build_android_jni.sh")
    val existingArm64Lib = project.file("src/main/jniLibs/arm64-v8a/libparabola.so")
    val skipJni = System.getenv("PARABOLA_SKIP_RUST_JNI") == "1"
    val pathDirs =
        (System.getenv("PATH")?.split(File.pathSeparator) ?: emptyList()) +
            listOfNotNull(System.getenv("HOME")?.let { "$it/.cargo/bin" })
    val hasCargo = pathDirs.any { dir -> File(dir, "cargo").canExecute() }

    onlyIf {
        !skipJni && jniScript.isFile && (hasCargo || !existingArm64Lib.isFile)
    }

    if (customNdkDir != null) {
        environment("ANDROID_NDK_HOME", customNdkDir.absolutePath)
    }
    val requestedAbis =
        (project.findProperty("target-platform") as? String)
            ?.split(",")
            ?.mapNotNull {
                when (it.trim()) {
                    "android-arm" -> "armeabi-v7a"
                    "android-arm64" -> "arm64-v8a"
                    "android-x64" -> "x86_64"
                    else -> null
                }
            }
            ?.distinct()
            ?.takeIf { it.isNotEmpty() }
    if (requestedAbis != null) {
        environment("PARABOLA_ANDROID_ABIS", requestedAbis.joinToString(","))
    }
    // Release tasks (store APK/AAB) get the fully optimised Rust profile; debug
    // and profile builds get fast-release, which compiles about 3x faster.
    val releaseTask = gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) }
    environment("PARABOLA_BUILD_MODE", if (releaseTask) "release" else "debug")

    workingDir = jniScript.parentFile.parentFile
    commandLine("bash", jniScript.absolutePath)
}

tasks.named { it == "preBuild" }.configureEach {
    dependsOn(buildRustAndroidJni)
}

// The DE441 ephemeris ships as an uncompressed APK asset that MainActivity
// memory-maps in place (assets.openFd("ephe_blob.ephe")); without it the core
// silently falls back to the analytic theory with no asteroids.
abstract class StageEphemerisAsset : DefaultTask() {
    @get:Internal
    abstract val blob: RegularFileProperty

    @get:Input
    abstract val required: Property<Boolean>

    /// The 1.6-million-asteroid MPCORB catalogue: bundled in debug builds only; release
    /// users download it in-app (Settings → Asteroids).
    @get:Internal
    abstract val asteroidCatalog: RegularFileProperty

    @get:Input
    abstract val bundleAsteroids: Property<Boolean>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun stage() {
        val src = blob.get().asFile
        val out = outputDir.get().asFile.apply { deleteRecursively(); mkdirs() }
        val mpcorb = asteroidCatalog.get().asFile
        if (bundleAsteroids.get()) {
            if (mpcorb.isFile) {
                mpcorb.copyTo(File(out, "mpcorb.ephe"), overwrite = true)
            } else {
                logger.warn("WARNING: ${mpcorb.absolutePath} missing; run scripts/pack_mpcorb.py to bundle every asteroid in debug builds")
            }
        }
        if (!src.isFile) {
            val msg = "Ephemeris blob missing at ${src.absolutePath}. " +
                "Run: scripts/ensure_ephemeris_blob.sh --profile full"
            if (required.get()) throw GradleException(msg)
            logger.warn("WARNING: $msg (debug build continues without it)")
            return
        }
        src.copyTo(File(out, "ephe_blob.ephe"), overwrite = true)
    }
}

androidComponents {
    onVariants { variant ->
        val name = variant.name.replaceFirstChar { it.uppercase() }
        val stage = tasks.register<StageEphemerisAsset>("stage${name}EphemerisAsset") {
            blob.set(rootProject.file("../../core/LaminarOne/ephe/ephe_blob.bin"))
            required.set(variant.buildType == "release")
            asteroidCatalog.set(rootProject.file("../../core/LaminarOne/ephe/mpcorb.bin"))
            bundleAsteroids.set(variant.buildType == "debug")
            inputs.file(asteroidCatalog).optional()
            // Re-stage whenever the packed blob changes.
            inputs.file(blob).optional()
        }
        variant.sources.assets?.addGeneratedSourceDirectory(stage, StageEphemerisAsset::outputDir)
    }
}

val releaseSigningReady = unsignedRelease || hasReleaseKeystore
tasks.matching { task ->
    val n = task.name
    n == "preReleaseBuild" ||
        (n.contains("Release") &&
            (n.startsWith("assemble") || n.startsWith("bundle") || n.startsWith("package")))
}.configureEach {
    val ok = releaseSigningReady
    val missingStore = resolvedReleaseStoreFile?.takeIf { !it.isFile }?.absolutePath
    doFirst {
        if (!ok) {
            throw GradleException(
                "PARABOLA release build refused: no release signing keystore configured. " +
                    (missingStore?.let { "storeFile resolves to $it, which does not exist. " } ?: "") +
                    "Provide flutter_ui/android/key.properties (or PARABOLA_KEYSTORE_* env vars) " +
                    "for signed releases, or pass --unsigned / -PparabolaUnsignedRelease=true for unsigned F-Droid builds."
            )
        }
    }
}

tasks.configureEach {
    val taskClassName = this::class.java.name
    if (taskClassName.startsWith("com.flutter.gradle.tasks.FlutterTask") ||
        taskClassName.startsWith("com.flutter.gradle.tasks.BaseFlutterTask")
    ) {
        notCompatibleWithConfigurationCache(
            "Flutter Gradle plugin's FlutterTask invokes Task.project at execution time."
        )
    }
}
