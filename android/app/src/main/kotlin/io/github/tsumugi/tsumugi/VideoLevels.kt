package io.github.tsumugi.tsumugi

import android.app.Activity
import android.media.AudioManager
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/**
 * 全屏播放时上下滑动调亮度与音量（architecture §5.2「控件」），数值都是 0–1。
 * 亮度只改本应用的窗口，不动系统设置，也就不需要权限；音量是系统的媒体音量。
 */
internal class VideoLevels(private val activity: Activity) {
    private val audio = activity.getSystemService(AudioManager::class.java)
    private val stream = AudioManager.STREAM_MUSIC

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "read" -> result.success(
                when (call.arguments as? String) {
                    "brightness" -> brightness()
                    "volume" -> volume()
                    else -> null
                },
            )
            "write" -> {
                val value = call.argument<Double>("value")?.coerceIn(0.0, 1.0)
                if (value != null) {
                    when (call.argument<String>("level")) {
                        "brightness" -> setBrightness(value.toFloat())
                        "volume" -> setVolume(value)
                    }
                }
                result.success(null)
            }
            "reset" -> {
                setBrightness(WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun brightness(): Double {
        val own = activity.window.attributes.screenBrightness
        if (own >= 0) return own.toDouble()
        // 没有改过时从系统设置取；少数设备的上限不是 255，超出按最亮算。
        val system = Settings.System.getInt(
            activity.contentResolver,
            Settings.System.SCREEN_BRIGHTNESS,
            128,
        )
        return (system / 255.0).coerceIn(0.0, 1.0)
    }

    private fun setBrightness(value: Float) {
        val window = activity.window
        window.attributes = window.attributes.apply { screenBrightness = value }
    }

    /** 音量固定的设备（部分电视、车机）返回 null。 */
    private fun volume(): Double? {
        val max = audio.getStreamMaxVolume(stream)
        if (audio.isVolumeFixed || max <= 0) return null
        return audio.getStreamVolume(stream).toDouble() / max
    }

    private fun setVolume(value: Double) {
        val max = audio.getStreamMaxVolume(stream)
        // 系统音量分档：没有滑到底时至少留一档，免得显示还有音量却已静音。
        val index = if (value > 0) (value * max).roundToInt().coerceAtLeast(1) else 0
        if (index == audio.getStreamVolume(stream)) return
        try {
            // 不带 FLAG_SHOW_UI：画面上已经有提示。
            audio.setStreamVolume(stream, index, 0)
        } catch (e: SecurityException) {
            // 会改变勿扰状态而没有权限时，系统拒绝。
            Log.w("Tsumugi", "volume not changed: $e")
        }
    }
}
