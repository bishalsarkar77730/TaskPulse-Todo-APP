package io.github.bishalsarkar77730.taskpulse

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.CountDownTimer
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/** "Instagram is paused until 3:30 PM", shown over the app. */
class PausedActivity : Activity() {
    companion object {
        private const val APP = "app"
        private const val UNTIL = "until"
        private const val WAIT = 10_000L

        /** Allowed from the background by "Display over other apps". */
        fun show(context: Context, pkg: String, until: Long) = context.startActivity(
            Intent(context, PausedActivity::class.java).putExtra(APP, pkg).putExtra(UNTIL, until)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION),
        )
    }

    private var wait: CountDownTimer? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val pkg = intent.getStringExtra(APP) ?: return finish()
        WorkStore.init(this)
        val dark = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        // The app's palette: lib/core/theme.dart.
        fun shade(light: Long, night: Long) = (if (dark) night else light).toInt()
        val page = shade(0xFFF6F5F2, 0xFF191816)
        val ink = shade(0xFF1E1D1B, 0xFFECE9E4)
        val muted = shade(0xFF66625B, 0xFFA29D95)
        fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

        fun text(content: String, size: Float, color: Int) = TextView(this).apply {
            text = content
            textSize = size
            setTextColor(color)
            gravity = Gravity.CENTER
        }

        fun button(content: String, color: Int, fill: Int) = Button(this).apply {
            text = content
            isAllCaps = false
            textSize = 16f
            setTextColor(color)
            minHeight = dp(52)
            stateListAnimator = null
            background = GradientDrawable().apply {
                cornerRadius = dp(8).toFloat()
                setColor(fill)
            }
        }

        fun below(top: Int) = LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(top) }

        val open = button("", muted, 0).apply {
            isEnabled = false
            setOnClickListener {
                AppPauser.allow(pkg)
                finish()
            }
        }
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(32), dp(64), dp(32), dp(48))
            addView(text("${WorkStore.label(pkg)} is paused until ${WorkStore.time(intent.getLongExtra(UNTIL, 0))}", 24f, ink))
            addView(text("${WorkStore.active()?.mode?.name ?: "Work mode"} is on.", 16f, muted), below(8))
            addView(
                button("Go back", shade(0xFFFFFFFF, 0xFF1A1312), shade(0xFFB85432, 0xFFE07B54)).apply { setOnClickListener { goHome() } },
                below(32),
            )
            addView(open, below(8))
        }
        setContentView(ScrollView(this).apply {
            isFillViewport = true
            setBackgroundColor(page)
            addView(column, LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        })
        @Suppress("DEPRECATION")
        window.apply {
            statusBarColor = page
            navigationBarColor = page
            if (!dark && Build.VERSION.SDK_INT >= 26) {
                decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
            }
        }
        wait = object : CountDownTimer(WAIT, 1000) {
            override fun onTick(left: Long) {
                open.text = "Open anyway in ${(left + 999) / 1000} s"
            }

            override fun onFinish() {
                open.text = "Open anyway for 5 minutes"
                open.isEnabled = true
                open.setTextColor(ink)
            }
        }.start()
    }

    private fun goHome() {
        startActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        finish()
    }

    @Deprecated("The back button leads home, not into the paused app")
    override fun onBackPressed() = goHome()

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) finish()
    }

    override fun onDestroy() {
        wait?.cancel()
        super.onDestroy()
    }
}
