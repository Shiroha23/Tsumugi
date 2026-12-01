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
    id("com.android.application") version "9.1.0" apply false
    id("org.jetbrains.kotlin.android") version "2.4.0" apply false
}

include(":app")

// media_kit_libs_android_video 的原生库换成本项目自建的 libmpv（docs/architecture.md §6.4.6 第 2 项）：
// 插件工程改用 android/media_kit_libs_android_video/build.gradle.kts（Java 源码仍取自 pub 包，原生库按 android/libmpv.lock
// 下载并校验 sha256），原包的 build.gradle 不再执行。
findProject(":media_kit_libs_android_video")?.let { plugin ->
    gradle.extra["mediaKitLibsAndroidVideoPackageDir"] = plugin.projectDir
    plugin.projectDir = file("media_kit_libs_android_video")
} ?: error("media_kit_libs_android_video is not a Flutter plugin dependency any more; update android/settings.gradle.kts")
