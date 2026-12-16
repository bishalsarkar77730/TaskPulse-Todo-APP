package io.github.bishalsarkar77730.taskpulse

import android.content.Context
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Opens a form straight away, from a widget or a long press on the app's icon. */
object LaunchAction {
    private const val PREFIX = "io.github.bishalsarkar77730.taskpulse."
    private val known = setOf("add_task", "add_expense", "add_note", "work_mode")

    private var waiting: String? = null

    /** Tells the running app that there is one. */
    var onNew: (() -> Unit)? = null

    fun intent(context: Context, action: String? = null): Intent =
        Intent(context, MainActivity::class.java).setAction(if (action == null) Intent.ACTION_MAIN else PREFIX + action)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    fun from(intent: Intent) {
        waiting = intent.action?.removePrefix(PREFIX)?.takeIf { it in known } ?: return
        onNew?.invoke()
    }

    fun take(): String? = waiting.also { waiting = null }
}

/** What lib/services/home_widgets.dart asks for. */
class WidgetChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "taskpulse/widgets")

    init {
        LaunchAction.onNew = { channel.invokeMethod("launch", null) }
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "save" -> {
                        WidgetStore.saveSnapshot(context, snapshotOf(call.arguments))
                        TodayWidget.refresh(context)
                        result.success(null)
                    }
                    "clear" -> {
                        WidgetStore.clear(context)
                        TodayWidget.refresh(context)
                        result.success(null)
                    }
                    "ticks" -> result.success(WidgetStore.ticks(context).map { it.toMap() })
                    "taken" -> {
                        WidgetStore.taken(context, (call.arguments as? List<*>).orEmpty().map(::tickOf))
                        TodayWidget.refresh(context)
                        result.success(null)
                    }
                    "takeLaunchAction" -> result.success(LaunchAction.take())
                    "checkRegularly" -> {
                        SyncWorker.checkRegularly(context, call.arguments == true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: IllegalArgumentException) {
                result.error("invalid", e.message, null)
            }
        }
    }

    fun close() {
        LaunchAction.onNew = null
        channel.setMethodCallHandler(null)
    }
}
