package io.github.bishalsarkar77730.taskpulse

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.widget.Button
import android.widget.TextView
import android.widget.Toast

class EndActivity : Activity() {
    companion object {
        private const val HOLD = 4000L

        fun intent(context: Context): Intent = Intent(context, EndActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)

        fun ask(context: Context) = try {
            context.startActivity(intent(context))
        } catch (_: RuntimeException) {
            WorkStore.stop()
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private val ring by lazy { findViewById<RingView>(R.id.screen_ring) }
    private val end by lazy { findViewById<Button>(R.id.screen_quiet) }
    private val moves = Build.VERSION.SDK_INT < 26 || ValueAnimator.areAnimatorsEnabled()
    private var heldSince = 0L
    private var ticks = 0
    private var refill: ValueAnimator? = null
    private var leaving = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WorkStore.init(this)
        val active = WorkStore.active() ?: return finish()
        if (endsAtOnce(active, System.currentTimeMillis())) return stop()
        try {
            build()
            show()
        } catch (e: Exception) {
            Log.w("WorkMode", "No end screen: ${e.javaClass.simpleName}")
            stop()
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun build() {
        setContentView(R.layout.work_screen)
        keepClear(findViewById(R.id.screen_root))
        onBack(::finish)
        findViewById<Button>(R.id.screen_main).run {
            text = "Keep going"
            setOnClickListener { keepGoing() }
        }
        end.text = "Hold to end"
        end.contentDescription = "End early"
        end.setOnClickListener { confirm() }
        end.setOnTouchListener { view, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    view.isPressed = true
                    view.parent.requestDisallowInterceptTouchEvent(true)
                    hold()
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    view.isPressed = false
                    letGo()
                }
            }
            true
        }
    }

    private fun show() {
        main.removeCallbacksAndMessages(null)
        val now = System.currentTimeMillis()
        val active = WorkStore.active(now) ?: return finish()
        findViewById<TextView>(R.id.screen_title).text = "End ${active.mode.name} now?"
        findViewById<TextView>(R.id.screen_big).text = duration(active.end - now + MINUTE - 1)
        findViewById<TextView>(R.id.screen_small).text = "left"
        findViewById<TextView>(R.id.screen_details).text =
            stakes(active, now, WorkStore.streak, active.mode.blocked.map(WorkStore::label)).joinToString("\n")
        if (heldSince == 0L && refill?.isRunning != true) ring.share = active.share(now)
        main.postDelayed(::show, 1000)
    }

    private fun done() = WorkStore.active()?.share(System.currentTimeMillis()) ?: 0f

    private val drain = object : Runnable {
        override fun run() {
            if (heldSince == 0L) return
            val passed = SystemClock.uptimeMillis() - heldSince
            if (passed >= HOLD) {
                end.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                return stop()
            }
            if (passed / 500 > ticks) {
                ticks++
                end.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            }
            end.text = "Keep holding, ${(HOLD - passed + 999) / 1000}"
            if (moves) ring.share = done() * (1 - passed.toFloat() / HOLD)
            ring.postOnAnimation(this)
        }
    }

    private fun hold() {
        if (leaving) return
        refill?.cancel()
        heldSince = SystemClock.uptimeMillis()
        ticks = 0
        drain.run()
    }

    private fun letGo() {
        if (heldSince == 0L) return
        heldSince = 0
        end.text = "Hold to end"
        if (!moves) return
        refill = ValueAnimator.ofFloat(ring.share, done()).apply {
            duration = 400
            addUpdateListener { ring.share = it.animatedValue as Float }
            start()
        }
    }

    private fun confirm() {
        AlertDialog.Builder(this).setTitle("End early?")
            .setPositiveButton("End now") { _, _ -> stop() }
            .setNegativeButton("Keep going") { _, _ -> finish() }.show()
    }

    private fun keepGoing() {
        if (leaving) return
        leaving = true
        main.removeCallbacksAndMessages(null)
        findViewById<TextView>(R.id.screen_title).text = "Good. On you go."
        if (moves) ring.animate().scaleX(1.06f).scaleY(1.06f).setDuration(180).withEndAction {
            ring.animate().scaleX(1f).scaleY(1f).setDuration(260)
        }
        main.postDelayed(::finish, 900)
    }

    private fun stop() {
        heldSince = 0
        val name = WorkStore.active()?.mode?.name
        WorkStore.stop()
        if (name != null) Toast.makeText(this, "$name is off", Toast.LENGTH_SHORT).show()
        finish()
    }

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) finish()
    }

    override fun onDestroy() {
        heldSince = 0
        refill?.cancel()
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }
}
