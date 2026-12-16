package io.github.bishalsarkar77730.taskpulse

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint
import io.flutter.plugin.common.MethodChannel

/**
 * The process's only Flutter engine, shared by the app on screen and
 * [SyncWorker]. It runs the normal `main()`; the other side is
 * lib/services/app_host.dart. Main thread only.
 */
@SuppressLint("StaticFieldLeak") // the application's context
object EngineHost {
    private const val ID = "taskpulse"
    private const val CLOSE_WITHIN = 15_000L

    private val use = EngineUse()
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var channels: AppChannels? = null

    /** Calls made before Dart listens. Null once it does. */
    private var queue: MutableList<() -> Unit>? = null
    private var screen: MainActivity? = null
    private val giveUp = Runnable { act(use.closed()) }

    /** The app comes on screen. Its channels belong to it from [attach] on. */
    fun engineFor(activity: MainActivity): FlutterEngine {
        join(activity, activity, background = false)
        return engine!!
    }

    fun attach(activity: MainActivity) {
        screen = activity
        channels?.attach(activity)
        call("screen", true)
    }

    /** When an activity replaces another, the old one leaves after the new came. */
    fun detach(activity: MainActivity) {
        if (screen !== activity) return
        screen = null
        channels?.detach()
        call("screen", false)
    }

    fun leave(user: Any) = act(use.leave(user))

    fun join(context: Context, user: Any, background: Boolean) {
        if (use.join(user)) start(context, background)
    }

    private fun start(context: Context, background: Boolean) {
        val app = context.applicationContext
        val started = FlutterEngine(app) // also registers the plugins
        engine = started
        queue = mutableListOf()
        val messenger = started.dartExecutor.binaryMessenger
        channels = AppChannels(app, messenger)
        channel = MethodChannel(messenger, "taskpulse/host").apply {
            setMethodCallHandler { call, result ->
                if (call.method != "ready") return@setMethodCallHandler result.notImplemented()
                result.success(null)
                val calls = queue.orEmpty()
                queue = null
                calls.forEach { it() }
            }
        }
        FlutterEngineCache.getInstance().put(ID, started)
        started.navigationChannel.setInitialRoute("/")
        started.dartExecutor.executeDartEntrypoint(DartEntrypoint.createDefault(), if (background) listOf("background") else null)
    }

    /** Null is passed to [answer] if the call failed. */
    fun call(method: String, argument: Any? = null, answer: (Any?) -> Unit = {}) {
        val target = channel ?: return answer(null)
        val send = {
            target.invokeMethod(method, argument, object : MethodChannel.Result {
                override fun success(result: Any?) = answer(result)
                override fun error(code: String, message: String?, details: Any?) = answer(null)
                override fun notImplemented() = answer(null)
            })
        }
        queue?.add(send) ?: send()
    }

    private fun act(next: EngineUse.Next) {
        when (next) {
            EngineUse.Next.KEEP -> {}
            EngineUse.Next.CLOSE -> {
                val closing = engine
                main.removeCallbacks(giveUp)
                main.postDelayed(giveUp, CLOSE_WITHIN)
                call("close") {
                    if (engine === closing) {
                        main.removeCallbacks(giveUp)
                        act(use.closed())
                    }
                }
            }
            EngineUse.Next.DESTROY -> {
                main.removeCallbacks(giveUp)
                channels?.close()
                channel?.setMethodCallHandler(null)
                FlutterEngineCache.getInstance().remove(ID)
                val old = engine
                engine = null
                channel = null
                channels = null
                queue = null
                // Not from inside one of its own answers.
                main.post { old?.destroy() }
            }
        }
    }
}
