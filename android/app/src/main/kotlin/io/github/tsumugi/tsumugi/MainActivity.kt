package io.github.tsumugi.tsumugi

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var mediaChannel: MethodChannel? = null
    private var audioFocus: AudioFocus? = null
    private var upright: UprightWatcher? = null
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val media = MethodChannel(messenger, "io.github.tsumugi/media_session")
        mediaChannel = media
        val focus = AudioFocus(this, media)
        audioFocus = focus
        media.setMethodCallHandler { call, result ->
            when {
                call.method.startsWith("audio.") -> focus.handle(call, result)
                call.method == "session.requestNotificationPermission" -> {
                    requestNotificationPermission()
                    result.success(null)
                }
                else -> PlaybackService.handle(this, media, call, result)
            }
        }
        val posture = MethodChannel(messenger, "io.github.tsumugi/posture")
        val watcher = UprightWatcher(this) { posture.invokeMethod("upright", null) }
        upright = watcher
        posture.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    watcher.start()
                    result.success(null)
                }
                "stop" -> {
                    watcher.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        val levels = VideoLevels(this)
        MethodChannel(messenger, "io.github.tsumugi/video_levels")
            .setMethodCallHandler(levels::handle)
        // 后台下载（architecture §4.5.1，#74）：Dart 的下载队列 ↔ 前台服务 DownloadService。
        val ch = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "io.github.tsumugi/background_download",
        )
        channel = ch
        DownloadService.listener = { event ->
            main.post { channel?.invokeMethod(event, null) }
        }
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> {
                    result.success(
                        show(
                            call.argument<String>("text") ?: "",
                            call.argument<Int>("progress") ?: -1,
                            Bundle().apply {
                                DownloadService.labelKeys.forEach {
                                    putString(it, call.argument<String>(it))
                                }
                            },
                        ),
                    )
                }
                "hide" -> {
                    stopDownloadService()
                    result.success(null)
                }
                "requestNotificationPermission" -> {
                    requestNotificationPermission()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7401)
        }
    }

    private fun stopDownloadService() {
        // 同步清掉：onDestroy 在 stopService 之后才异步执行，期间的 show 不能只更新一条已无服务的通知。
        DownloadService.running = false
        stopService(Intent(this, DownloadService::class.java))
    }

    /** 启动或更新前台服务；无法启动时返回 false。 */
    private fun show(text: String, progress: Int, labels: Bundle): Boolean {
        if (DownloadService.running) {
            // 已在前台：只更新通知（从后台再次启动前台服务会被系统拒绝）。
            getSystemService(NotificationManager::class.java).notify(
                DownloadService.NOTIFICATION_ID,
                DownloadService.build(this, text, progress, labels),
            )
            return true
        }
        val intent = Intent(this, DownloadService::class.java)
            .setAction(DownloadService.ACTION_UPDATE)
            .putExtra(DownloadService.EXTRA_TEXT, text)
            .putExtra(DownloadService.EXTRA_PROGRESS, progress)
            .putExtra(DownloadService.EXTRA_LABELS, labels)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
            // 服务进入前台失败时另以 "unavailable" 事件通知。
            return true
        } catch (e: RuntimeException) {
            // Android 12+ 不允许从后台启动前台服务（ForegroundServiceStartNotAllowedException）等。
            android.util.Log.w("Tsumugi", "download service not started: $e")
            return false
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        upright?.stop()
        upright = null
        audioFocus?.dispose()
        audioFocus = null
        mediaChannel?.setMethodCallHandler(null)
        mediaChannel = null
        PlaybackService.deactivate()
        channel?.setMethodCallHandler(null)
        channel = null
        DownloadService.listener = null
        // 引擎销毁后下载随之停止：不留下空转的前台服务与通知。
        stopDownloadService()
        super.cleanUpFlutterEngine(flutterEngine)
    }

}
