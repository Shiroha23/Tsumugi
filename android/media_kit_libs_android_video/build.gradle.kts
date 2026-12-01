// 替代 media_kit_libs_android_video 自带的 android/build.gradle（docs/architecture.md §6.4.6 第 2 项）。
//
// settings.gradle.kts 把插件工程的目录指到这里：Java 源码与清单仍取自 pub 包（不改 pub 缓存），
// 原生库（lib/<ABI>/libmpv.so、lib/<ABI>/libmediakitandroidhelper.so）换成本项目自建的版本——
// Shiroha23/Tsumugi-libmpv 的不可变 Release，地址与 sha256 固定在 android/libmpv.lock。
// 原包的 build.gradle（下载 2023 年的 FFmpeg 6.0 构建）因此不再执行。
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.security.MessageDigest
import java.util.Timer
import java.util.TimerTask
import java.util.zip.ZipFile

plugins {
    id("com.android.library")
}

val packageDir = gradle.extra["mediaKitLibsAndroidVideoPackageDir"] as File

fun readLock(file: File): Map<String, String> =
    file.readLines()
        .filter { it.isNotBlank() && !it.startsWith("#") }
        .associate { line ->
            val parts = line.split('\t')
            require(parts.size == 2) { "${file.name}: malformed line: $line" }
            parts[0] to parts[1]
        }

val lockFile = rootProject.file("libmpv.lock")
val lock = readLock(lockFile)
val libmpvTag = lock.getValue("tag")
val libmpvZipUrl = lock.getValue("zip_url")
val libmpvZipSha256 = lock.getValue("zip_sha256")
val abis = listOf("arm64-v8a", "armeabi-v7a", "x86_64", "x86")
val nativeLibs = listOf("libmpv.so", "libmediakitandroidhelper.so")

val jniLibsDir: File = layout.buildDirectory.dir("libmpv/jniLibs").get().asFile

fun sha256(file: File): String {
    val digest = MessageDigest.getInstance("SHA-256")
    file.inputStream().use { input ->
        val buffer = ByteArray(1 shl 16)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            digest.update(buffer, 0, n)
        }
    }
    return digest.digest().joinToString("") { "%02x".format(it) }
}

// 只用 https（GitHub 的 Release 会重定向到同为 https 的下载地址）；限制大小与总时长，校验通过后才放入缓存。
// 总时长覆盖每次重定向、响应头与整个响应体：到期时由定时器断开当前连接，阻塞中的读取随即失败。
fun download(url: String, dest: File, maxBytes: Long, totalMillis: Long) {
    val deadline = System.nanoTime() + totalMillis * 1_000_000
    fun remainingMillis(): Int {
        val left = (deadline - System.nanoTime()) / 1_000_000
        if (left <= 0) throw GradleException("downloading $url took longer than ${totalMillis / 1000} s")
        return minOf(left, 60_000L).toInt()
    }
    val watchdog = Timer("fetchLibmpv-deadline", true)
    try {
        var current = URI(url)
        repeat(5) {
            require(current.scheme == "https") { "refusing non-https URL: $current" }
            val conn = current.toURL().openConnection() as HttpURLConnection
            conn.instanceFollowRedirects = false
            conn.connectTimeout = remainingMillis()
            conn.readTimeout = remainingMillis()
            val kill = object : TimerTask() {
                override fun run() = conn.disconnect()
            }
            watchdog.schedule(kill, ((deadline - System.nanoTime()) / 1_000_000).coerceAtLeast(1))
            try {
                when (val code = conn.responseCode) {
                    in 300..399 -> {
                        val location = conn.getHeaderField("Location") ?: error("redirect without Location: $current")
                        current = current.resolve(location)
                    }
                    200 -> {
                        var total = 0L
                        conn.inputStream.use { input ->
                            dest.outputStream().use { output ->
                                val buffer = ByteArray(1 shl 16)
                                while (true) {
                                    val n = input.read(buffer)
                                    remainingMillis() // 到期则失败（含刚好读到结尾的情况）
                                    if (n < 0) break
                                    total += n
                                    check(total <= maxBytes) { "$url is larger than $maxBytes bytes" }
                                    output.write(buffer, 0, n)
                                }
                            }
                        }
                        return
                    }
                    else -> error("GET $current failed: HTTP $code")
                }
            } catch (e: IOException) {
                remainingMillis() // 定时器断开连接时报超时，而不是底层的 IO 错误
                throw e
            } finally {
                kill.cancel()
                conn.disconnect()
            }
        }
        error("too many redirects: $url")
    } finally {
        watchdog.cancel()
    }
}

val fetchLibmpv = tasks.register("fetchLibmpv") {
    description = "Downloads the self-built libmpv ($libmpvTag), verifies its sha256 and extracts lib/<ABI>/*.so."
    inputs.file(lockFile)
    outputs.dir(jniLibsDir)
    val cacheDir = layout.buildDirectory.dir("libmpv/download")
    doLast {
        val zip = cacheDir.get().file("$libmpvTag.zip").asFile
        zip.parentFile.mkdirs()
        if (!zip.isFile || sha256(zip) != libmpvZipSha256) {
            val tmp = File(zip.parentFile, "${zip.name}.part")
            tmp.delete()
            logger.lifecycle("Downloading $libmpvZipUrl")
            try {
                download(libmpvZipUrl, tmp, maxBytes = 200L * 1024 * 1024, totalMillis = 15L * 60 * 1000)
            } catch (e: Exception) {
                tmp.delete()
                throw e
            }
            val actual = sha256(tmp)
            if (actual != libmpvZipSha256) {
                tmp.delete()
                throw GradleException("sha256 mismatch for $libmpvZipUrl: expected $libmpvZipSha256, got $actual")
            }
            zip.delete()
            check(tmp.renameTo(zip)) { "cannot move $tmp to $zip" }
        }
        // 只取 <TAG>/lib/<ABI>/<固定文件名>，输出路径由这里拼出，不使用压缩包中的路径。每个文件按实际解压字节限制大小；
        // 先解到临时目录，全部成功后才替换输出目录（失败时不留下只有部分架构的 jniLibs）。
        val maxEntryBytes = 64L * 1024 * 1024
        val staging = File(jniLibsDir.parentFile, "${jniLibsDir.name}.part")
        staging.deleteRecursively()
        try {
            ZipFile(zip).use { archive ->
                for (abi in abis) {
                    for (name in nativeLibs) {
                        val entry = archive.getEntry("$libmpvTag/lib/$abi/$name")
                            ?: throw GradleException("$libmpvTag.zip has no lib/$abi/$name")
                        val target = File(staging, "$abi/$name")
                        target.parentFile.mkdirs()
                        archive.getInputStream(entry).use { input ->
                            target.outputStream().use { output ->
                                val buffer = ByteArray(1 shl 16)
                                var total = 0L
                                while (true) {
                                    val n = input.read(buffer)
                                    if (n < 0) break
                                    total += n
                                    if (total > maxEntryBytes) {
                                        throw GradleException("lib/$abi/$name in $libmpvTag.zip is larger than $maxEntryBytes bytes")
                                    }
                                    output.write(buffer, 0, n)
                                }
                            }
                        }
                    }
                }
            }
            jniLibsDir.deleteRecursively()
            check(staging.renameTo(jniLibsDir)) { "cannot move $staging to $jniLibsDir" }
        } finally {
            staging.deleteRecursively()
        }
    }
}

android {
    namespace = "com.alexmercerind.media_kit_libs_android_video"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            manifest.srcFile(File(packageDir, "src/main/AndroidManifest.xml"))
            java.srcDir(File(packageDir, "src/main/java"))
            jniLibs.srcDir(jniLibsDir)
        }
    }
}

tasks.named("preBuild") {
    dependsOn(fetchLibmpv)
}
