package pl.realsites.wakeup

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView

/**
 * The screen of a ringing alarm, over the lock screen: pure black, a dim hourglass and one quiet line. A tap anywhere
 * silences the alarm; it closes by itself when the ring ends (`RingService.onDestroy`). No other control, no vibration.
 */
class RingActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (Build.VERSION.SDK_INT >= 27) { setShowWhenLocked(true); setTurnScreenOn(true) }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        // dark room: the lowest brightness that still lights the screen, whatever the phone is set to
        window.attributes = window.attributes.apply { screenBrightness = 0.01f }
        window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_FULLSCREEN or
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_LAYOUT_STABLE
        current = this
        if (!Player.isRinging) { finish(); return } // it ended before the screen came up

        val dp = resources.displayMetrics.density
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            alpha = 0f
            addView(ImageView(context).apply {
                setImageResource(R.drawable.ic_hourglass)
                alpha = .22f
                layoutParams = LinearLayout.LayoutParams((96 * dp).toInt(), (96 * dp).toInt())
            })
            addView(TextView(context).apply {
                text = "Dotknij, aby wyciszyć"
                setTextColor(Color.WHITE)
                alpha = .7f
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
                letterSpacing = .06f
                gravity = Gravity.CENTER
                maxLines = 1
                setPadding(0, (4 * dp).toInt(), 0, 0)
            })
            animate().alpha(1f).setDuration(1500).start() // it rises slowly: nothing flashes at night
        }
        setContentView(FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            isClickable = true
            setOnClickListener { silence() }
            addView(column, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.CENTER))
        })
    }

    private fun silence() {
        startService(Intent(this, RingService::class.java).setAction(RingService.ACTION_STOP))
        finish()
    }

    @Deprecated("nothing to dismiss: back also silences")
    override fun onBackPressed() = silence()

    override fun onDestroy() {
        if (current === this) current = null
        super.onDestroy()
    }

    companion object {
        @Volatile var current: RingActivity? = null
    }
}
