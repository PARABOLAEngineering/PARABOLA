import java.io.File

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

val externalNdkRevision: String? =
    listOfNotNull(
        System.getenv("ANDROID_NDK_HOME"),
        System.getenv("ANDROID_NDK_ROOT"),
        "/opt/android-ndk"
    )
        .map { File(it) }
        .firstOrNull { File(it, "source.properties").isFile }
        ?.let { dir ->
            File(dir, "source.properties")
                .readLines()
                .firstOrNull { it.startsWith("Pkg.Revision") }
                ?.substringAfter("=")
                ?.trim()
                ?.takeIf { it.isNotEmpty() }
        }

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
    if (externalNdkRevision != null) {
        val current =
            (project.findProperty("flutter.installedNdkVersions") as? String)
                ?.split(",")
                ?.map(String::trim)
                ?.filter(String::isNotEmpty)
                ?.toMutableSet()
                ?: mutableSetOf()
        if (current.add(externalNdkRevision)) {
            project.extensions.extraProperties["flutter.installedNdkVersions"] =
                current.joinToString(",")
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
