package io.github.bishalsarkar77730.taskpulse

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.speech.RecognizerIntent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class VoiceActivity : Activity() {
    companion object {
        private const val FROM_WIDGET = "from_widget"
        private const val LISTEN = 31

        var answer: ((String?) -> Unit)? = null
        private var heard: String? = null

        fun intent(context: Context, fromWidget: Boolean = false): Intent =
            Intent(context, VoiceActivity::class.java).putExtra(FROM_WIDGET, fromWidget)

        fun available(context: Context): Boolean =
            Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).resolveActivity(context.packageManager) != null

        fun takeHeard(): String? = heard.also { heard = null }
    }

    private var done = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null) return
        val listen = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_PROMPT, "Say a task, like \"pay electricity bill tomorrow at 6 pm\"")
            .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(listen, LISTEN)
        } catch (_: ActivityNotFoundException) {
            finishWith(null)
        } catch (_: SecurityException) {
            finishWith(null)
        }
    }

    @Deprecated("Activity result API needs AndroidX")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != LISTEN) return
        val text = if (resultCode == RESULT_OK) data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null
        finishWith(text?.trim()?.takeIf { it.isNotEmpty() })
    }

    private fun finishWith(text: String?) {
        if (done) return
        done = true
        if (intent.getBooleanExtra(FROM_WIDGET, false)) {
            if (text != null) {
                heard = text
                startActivity(LaunchAction.intent(this, "voice_task"))
            }
        } else {
            answer?.invoke(text)
            answer = null
        }
        finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }

    override fun onDestroy() {
        if (isFinishing) finishWith(null)
        super.onDestroy()
    }
}

class VoiceChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "taskpulse/voice")
    var activity: Activity? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(VoiceActivity.available(context))
                "takeHeard" -> result.success(VoiceActivity.takeHeard())
                "listen" -> {
                    if (VoiceActivity.answer != null) return@setMethodCallHandler result.error("busy", null, null)
                    VoiceActivity.answer = { text -> result.success(text) }
                    val starter = activity
                    try {
                        if (starter != null) starter.startActivity(VoiceActivity.intent(starter))
                        else context.startActivity(VoiceActivity.intent(context).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    } catch (_: ActivityNotFoundException) {
                        VoiceActivity.answer = null
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun close() {
        activity = null
        channel.setMethodCallHandler(null)
    }
}
