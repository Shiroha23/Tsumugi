package io.github.tsumugi.tsumugi

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** 前台服务只保留系统控件与锁；播放器、网络请求和播放状态都由 Dart 管理。 */
class PlaybackService : Service() {
    companion object {
        private const val CHANNEL_ID = "media_playback"
        private const val NOTIFICATION_ID = 1002
        private const val START = "io.github.tsumugi.playback.START"
        private const val COMMAND = "io.github.tsumugi.playback.COMMAND."
        private val actionFlags = mapOf(
            "play" to PlaybackState.ACTION_PLAY,
            "pause" to PlaybackState.ACTION_PAUSE,
            "seekTo" to PlaybackState.ACTION_SEEK_TO,
            "skipForward" to PlaybackState.ACTION_FAST_FORWARD,
            "skipBackward" to PlaybackState.ACTION_REWIND,
            "next" to PlaybackState.ACTION_SKIP_TO_NEXT,
            "previous" to PlaybackState.ACTION_SKIP_TO_PREVIOUS,
        )

        // 主线程访问。服务进入前台前也能接收 Dart 传来的状态。
        private var requested: SessionData? = null
        private var running: PlaybackService? = null
        private var unavailable = false

        internal fun handle(
            context: Context, channel: MethodChannel, call: MethodCall, result: MethodChannel.Result,
        ) {
            when (call.method) {
                "session.activate" -> result.success(activate(context, channel, call))
                "session.deactivate" -> {
                    deactivate()
                    result.success(null)
                }
                "session.updateMetadata" -> {
                    requested?.let {
                        it.title = call.argument<String>("title").orEmpty()
                        it.subtitle = call.argument<String>("subtitle").orEmpty()
                        it.durationMs = call.argument<Number>("durationMs")?.toLong() ?: 0
                        it.artwork = call.argument<ByteArray>("artwork")?.let { bytes ->
                            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                        }
                    }
                    running?.publishMetadata()
                    running?.updateNotification()
                    result.success(null)
                }
                "session.updatePlayback" -> {
                    requested?.let {
                        it.playing = call.argument<Boolean>("playing") == true
                        it.loading = call.argument<Boolean>("loading") == true
                        it.error = call.argument<String>("error")?.takeIf(String::isNotEmpty)
                        it.positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0
                        it.rate = call.argument<Number>("rate")?.toFloat() ?: 1f
                        val timestamp = call.argument<Number>("updatedAtMs")?.toLong()
                        val elapsed = SystemClock.elapsedRealtime()
                        it.updatedAt = if (timestamp == null) elapsed else
                            (elapsed + (timestamp - System.currentTimeMillis())).coerceIn(0, elapsed)
                    }
                    running?.publishPlayback()
                    running?.updateNotification()
                    result.success(null)
                }
                "session.setAvailableActions" -> {
                    requested?.actions =
                        (call.arguments as? List<*>)?.filterIsInstance<String>()?.toSet().orEmpty()
                    running?.publishPlayback()
                    running?.updateNotification()
                    result.success(null)
                }
                "session.debugState" -> if (BuildConfig.DEBUG) {
                    result.success(running?.debugState() ?: mapOf("active" to false, "serviceRunning" to false))
                } else {
                    result.notImplemented()
                }
                "session.debugCommand" -> if (BuildConfig.DEBUG) {
                    result.success(running?.debugCommand(call) ?: false)
                } else {
                    result.notImplemented()
                }
                else -> result.notImplemented()
            }
        }

        private fun activate(context: Context, channel: MethodChannel, call: MethodCall): Boolean {
            if (unavailable) return false
            if (requested != null) return true
            requested = SessionData(
                channel,
                (call.arguments as? Map<*, *>)?.entries
                    ?.associate { it.key.toString() to it.value.toString() }.orEmpty(),
            )
            val intent = Intent(context, PlaybackService::class.java).setAction(START)
            return try {
                val started = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                checkNotNull(started)
                true
            } catch (e: RuntimeException) {
                requested = null
                unavailable = true
                Log.w("Tsumugi", "playback service not started", e)
                false
            }
        }

        internal fun deactivate() {
            requested = null
            running?.let {
                it.release()
                it.stopSelf()
            }
        }
    }

    /** [labels] 为通知的固定文字，由 Dart 按应用当前的语言给出。 */
    private class SessionData(val channel: MethodChannel, val labels: Map<String, String>) {
        var title = ""
        var subtitle = ""
        var durationMs = 0L
        var artwork: Bitmap? = null
        var playing = false
        var loading = true
        var error: String? = null
        var positionMs = 0L
        var rate = 1f
        var updatedAt = 0L
        var actions = emptySet<String>()
    }

    private var data: SessionData? = null
    private var session: MediaSession? = null
    private val notifications by lazy { getSystemService(NotificationManager::class.java) }
    private val wakeLock by lazy {
        getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Tsumugi:Playback")
            .apply { setReferenceCounted(false) }
    }
    @Suppress("DEPRECATION")
    private val wifiLock by lazy {
        applicationContext.getSystemService(WifiManager::class.java)
            .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "Tsumugi:Playback")
            .apply { setReferenceCounted(false) }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action != START) {
            if (action?.startsWith(COMMAND) == true) emit(action.removePrefix(COMMAND))
            if (data == null) stopSelf(startId)
            return START_NOT_STICKY
        }
        if (running === this) return START_NOT_STICKY

        val next = requested
        data = next
        try {
            if (next != null) createSession()
            // 即使启动请求已撤销，也先履行 startForegroundService 的前台义务。
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: RuntimeException) {
            unavailable = true
            requested = null
            Log.w("Tsumugi", "playback startForeground failed", e)
            release()
            next?.channel?.invokeMethod("session.unavailable", null)
            stopSelf(startId)
            return START_NOT_STICKY
        }
        if (next == null) {
            release()
            stopSelf(startId)
        } else {
            running = this
            session?.isActive = true
            publishMetadata()
            publishPlayback()
            updateNotification()
        }
        return START_NOT_STICKY
    }

    @Suppress("DEPRECATION")
    private fun createSession() {
        session = MediaSession(this, "Tsumugi").apply {
            setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS)
            setSessionActivity(openApp())
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = emit("play")
                override fun onPause() = emit("pause")
                override fun onSeekTo(pos: Long) = emit("seekTo", pos)
                override fun onFastForward() = emit("skipForward")
                override fun onRewind() = emit("skipBackward")
                override fun onSkipToNext() = emit("next")
                override fun onSkipToPrevious() = emit("previous")
            })
        }
    }

    private fun emit(type: String, positionMs: Long? = null) {
        val current = data ?: return
        if (running !== this || type !in current.actions) return
        val command = mutableMapOf<String, Any>("type" to type)
        if (positionMs != null) command["positionMs"] = positionMs
        current.channel.invokeMethod("session.command", command)
    }

    private fun publishMetadata() {
        val current = data ?: return
        session?.setMetadata(MediaMetadata.Builder().apply {
            putString(MediaMetadata.METADATA_KEY_TITLE, current.title)
            putString(MediaMetadata.METADATA_KEY_ARTIST, current.subtitle)
            putLong(MediaMetadata.METADATA_KEY_DURATION, current.durationMs)
            current.artwork?.let { putBitmap(MediaMetadata.METADATA_KEY_ART, it) }
        }.build())
    }

    private fun publishPlayback() {
        val current = data ?: return
        val actions = current.actions.fold(0L) { mask, action ->
            mask or (actionFlags[action] ?: 0L)
        }
        val toggle = if ("play" in current.actions && "pause" in current.actions) {
            PlaybackState.ACTION_PLAY_PAUSE
        } else {
            0L
        }
        val state = when {
            current.error != null -> PlaybackState.STATE_ERROR
            current.loading -> PlaybackState.STATE_BUFFERING
            current.playing -> PlaybackState.STATE_PLAYING
            else -> PlaybackState.STATE_PAUSED
        }
        val playback = PlaybackState.Builder()
            .setActions(actions or toggle)
            .setState(state, current.positionMs, if (current.playing) current.rate else 0f, current.updatedAt)
        current.error?.let { playback.setErrorMessage(it) }
        session?.setPlaybackState(playback.build())
        if (current.playing) {
            if (!wakeLock.isHeld) wakeLock.acquire()
            if (!wifiLock.isHeld) wifiLock.acquire()
        } else {
            releaseLocks()
        }
    }

    private fun openApp(): PendingIntent = PendingIntent.getActivity(
        this, NOTIFICATION_ID,
        Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    @Suppress("DEPRECATION")
    private fun buildNotification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // 渠道已存在时，再次创建只更新名称；会话已撤销时没有文字可用，保留原名。
            val channelName = data?.labels?.get("channelName")
            if (channelName != null || notifications.getNotificationChannel(CHANNEL_ID) == null) {
                notifications.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID, channelName ?: "Tsumugi", NotificationManager.IMPORTANCE_LOW,
                    ).apply { setShowBadge(false) },
                )
            }
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        val current = data
        builder.setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(current?.title?.ifEmpty { "Tsumugi" } ?: "Tsumugi")
            .setContentText(current?.error ?: if (current?.loading == true) current.labels["loading"] else current?.subtitle)
            .setContentIntent(openApp())
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
        current?.artwork?.let { builder.setLargeIcon(it) }
        val token = session?.sessionToken ?: return builder.build()
        val compact = mutableListOf<Int>()
        var index = 0
        fun add(type: String, icon: Int, inCompact: Boolean = false) {
            if (type !in current?.actions.orEmpty()) return
            val pending = PendingIntent.getService(
                this, NOTIFICATION_ID,
                Intent(this, PlaybackService::class.java).setAction(COMMAND + type),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            builder.addAction(Notification.Action.Builder(Icon.createWithResource(this, icon), current?.labels?.get(type), pending).build())
            if (inCompact) compact.add(index)
            index++
        }
        add("previous", android.R.drawable.ic_media_previous)
        add("skipBackward", android.R.drawable.ic_media_rew, inCompact = true)
        if (current?.playing == true) {
            add("pause", android.R.drawable.ic_media_pause, inCompact = true)
        } else {
            add("play", android.R.drawable.ic_media_play, inCompact = true)
        }
        add("skipForward", android.R.drawable.ic_media_ff, inCompact = true)
        add("next", android.R.drawable.ic_media_next)
        builder.setStyle(Notification.MediaStyle().setMediaSession(token)
            .setShowActionsInCompactView(*compact.toIntArray()))
        return builder.build()
    }

    private fun updateNotification() {
        notifications.notify(NOTIFICATION_ID, buildNotification())
    }

    private fun releaseLocks() {
        if (wakeLock.isHeld) wakeLock.release()
        if (wifiLock.isHeld) wifiLock.release()
    }

    private fun release() {
        if (running === this) running = null
        data = null
        session?.release()
        session = null
        releaseLocks()
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    override fun onDestroy() {
        if (running === this) requested = null
        release()
        super.onDestroy()
    }

    private fun debugState(): Map<String, Any?> {
        val controller = session?.controller
        val metadata = controller?.metadata
        val playback = controller?.playbackState
        val actions = playback?.actions ?: 0L
        return mapOf(
            "active" to (session?.isActive == true),
            "serviceRunning" to (running === this),
            "playing" to (playback?.state == PlaybackState.STATE_PLAYING),
            "actions" to actionFlags.filterValues { flag -> (actions and flag) != 0L }.keys.toList(),
            "title" to metadata?.getString(MediaMetadata.METADATA_KEY_TITLE),
            "durationMs" to metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION),
            "wakeLockHeld" to wakeLock.isHeld,
            "wifiLockHeld" to wifiLock.isHeld,
        )
    }

    private fun debugCommand(call: MethodCall): Boolean {
        val token = session?.sessionToken ?: return false
        val controls = MediaController(this, token).transportControls
        when (call.argument<String>("type")) {
            "play" -> controls.play()
            "pause" -> controls.pause()
            "seekTo" -> controls.seekTo(call.argument<Number>("positionMs")?.toLong() ?: return false)
            "skipForward" -> controls.fastForward()
            "skipBackward" -> controls.rewind()
            "next" -> controls.skipToNext()
            "previous" -> controls.skipToPrevious()
            else -> return false
        }
        return true
    }
}
