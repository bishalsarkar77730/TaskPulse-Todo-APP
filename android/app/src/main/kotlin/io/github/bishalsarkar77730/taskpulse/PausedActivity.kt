package io.github.bishalsarkar77730.taskpulse

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.widget.Button
import android.widget.TextView

class PausedActivity : Activity() {
    companion object {
        private const val APP = "app"
        private const val READ = 3000L

        fun show(context: Context, pkg: String) = context.startActivity(
            Intent(context, PausedActivity::class.java).putExtra(APP, pkg)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION),
        )
    }

    private val main = Handler(Looper.getMainLooper())
    private lateinit var pkg: String

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pkg = intent.getStringExtra(APP) ?: return finish()
        WorkStore.init(this)
        setContentView(R.layout.work_screen)
        keepClear(findViewById(R.id.screen_root))
        onBack(::goHome)
        findViewById<Button>(R.id.screen_main).run {
            text = "Go back"
            setOnClickListener { goHome() }
        }
        findViewById<Button>(R.id.screen_quiet).run {
            text = "End Work mode early"
            setOnClickListener { EndActivity.ask(this@PausedActivity) }
        }
        show()
    }

    private fun show() {
        main.removeCallbacksAndMessages(null)
        val now = System.currentTimeMillis()
        WorkStore.tickIfDue()
        val active = WorkStore.active(now)
        val until = pausedUntil(WorkStore.rules, now, WorkStore.zone, pkg, emptySet())
        val name = WorkStore.label(pkg)
        if (active == null || until == null) return open(name, resting = active != null)
        title("$name is paused")
        planned = until
        findViewById<RingView>(R.id.screen_ring).share = active.share(now)
        findViewById<TextView>(R.id.screen_big).text = countdown(until - now)
        findViewById<TextView>(R.id.screen_small).text = "until ${WorkStore.time(until)}"
        findViewById<TextView>(R.id.screen_details).text = listOfNotNull(
            if (until < active.end) "It opens at your next break." else "It opens when ${active.mode.name} is over.",
            active.task?.get("text")?.let { "Working on: $it" },
        ).joinToString("\n")
        main.postDelayed(::show, (until - now) % 1000 + 10)
    }

    private fun title(text: String) = findViewById<TextView>(R.id.screen_title).let { if (it.text.toString() != text) it.text = text }

    private var planned = 0L

    private fun open(name: String, resting: Boolean) {
        val early = !resting && System.currentTimeMillis() < planned - 2000
        title(if (resting) "It's break time" else if (early) "Work mode is off" else "Time's up")
        if (!early) findViewById<RingView>(R.id.screen_ring).share = 1f
        findViewById<TextView>(R.id.screen_big).text = if (early) "Off" else "0:00:00"
        findViewById<TextView>(R.id.screen_small).text = ""
        findViewById<TextView>(R.id.screen_details).text = "$name is open again."
        findViewById<Button>(R.id.screen_main).run {
            text = "Open $name"
            setOnClickListener { finish() }
        }
        findViewById<Button>(R.id.screen_quiet).visibility = android.view.View.GONE
        main.postDelayed(::finish, READ)
    }

    @Deprecated("Back leads home, not into the paused app. Newer versions use onBack")
    override fun onBackPressed() = goHome()

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) finish()
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }
}
