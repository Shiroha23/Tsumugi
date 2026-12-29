package io.github.tsumugi.tsumugi

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.OrientationEventListener

/**
 * 手机竖起来时回调一次（architecture §5.2「移动端全屏」）。
 *
 * 界面方向被锁定时系统不会报告转动，所以直接看传感器：偏离竖直不超过 30° 并保持 500 ms。
 */
class UprightWatcher(context: Context, private val onUpright: () -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private var upright = false
    private val settled = Runnable {
        stop()
        onUpright()
    }

    // 只在角度变化时回调；平放时为 ORIENTATION_UNKNOWN。
    private val listener = object : OrientationEventListener(context) {
        override fun onOrientationChanged(degrees: Int) {
            val now = degrees != ORIENTATION_UNKNOWN && (degrees <= 30 || degrees >= 330)
            if (now == upright) return
            upright = now
            main.removeCallbacks(settled)
            if (now) main.postDelayed(settled, 500)
        }
    }

    fun start() {
        stop()
        listener.enable()
    }

    fun stop() {
        listener.disable()
        main.removeCallbacks(settled)
        upright = false
    }
}
