package io.github.tsumugi.tsumugi

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** 音频焦点与耳机拔出事件（architecture §6.4.8），所有操作都在主线程。 */
internal class AudioFocus(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "io.github.tsumugi/media_session")
    private val audio = context.getSystemService(AudioManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var listener: AudioManager.OnAudioFocusChangeListener? = null
    private var request: AudioFocusRequest? = null
    private var temporarilyLost = false
    private var receiverRegistered = false
    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (receiverRegistered && intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                emit("becomingNoisy")
            }
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "audio.activate" -> {
                    activate()
                    result.success(null)
                }
                "audio.deactivate" -> {
                    deactivate()
                    result.success(null)
                }
                "audio.debugState" -> result.success(
                    mapOf("hasFocus" to (listener != null && !temporarilyLost)),
                )
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun activate() {
        if (!receiverRegistered) {
            val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.registerReceiver(noisyReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                context.registerReceiver(noisyReceiver, filter)
            }
            receiverRegistered = true
        }
        if (listener != null) return

        val next = object : AudioManager.OnAudioFocusChangeListener {
            override fun onAudioFocusChange(change: Int) {
                if (listener === this) handleFocusChange(change)
            }
        }
        listener = next
        val response = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val focusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                        .build(),
                )
                .setWillPauseWhenDucked(false)
                .setOnAudioFocusChangeListener(next, main)
                .build()
            request = focusRequest
            audio.requestAudioFocus(focusRequest)
        } else {
            audio.requestAudioFocus(next, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        }
        if (response != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            listener = null
            request = null
            Log.w("Tsumugi", "audio focus request failed: $response")
        }
    }

    private fun handleFocusChange(change: Int) {
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                abandonFocus()
                emit("interruptionBegan")
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                if (temporarilyLost) return
                temporarilyLost = true
                emit("interruptionBegan")
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                if (!temporarilyLost) return
                temporarilyLost = false
                emit("interruptionEnded", shouldResume = true)
            }
            // AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK 由系统处理。
        }
    }

    private fun emit(type: String, shouldResume: Boolean? = null) {
        val event = mutableMapOf<String, Any>("type" to type)
        if (shouldResume != null) event["shouldResume"] = shouldResume
        channel.invokeMethod("audio.event", event)
    }

    @Suppress("DEPRECATION")
    private fun abandonFocus() {
        val previous = listener ?: return
        listener = null
        temporarilyLost = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            request?.let { audio.abandonAudioFocusRequest(it) }
            request = null
        } else {
            audio.abandonAudioFocus(previous)
        }
    }

    private fun deactivate() {
        abandonFocus()
        if (receiverRegistered) {
            context.unregisterReceiver(noisyReceiver)
            receiverRegistered = false
        }
    }

    fun dispose() {
        deactivate()
        channel.setMethodCallHandler(null)
    }
}
