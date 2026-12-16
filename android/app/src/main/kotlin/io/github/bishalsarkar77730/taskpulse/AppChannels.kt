package io.github.bishalsarkar77730.taskpulse

import android.app.Activity
import android.content.Context
import io.flutter.plugin.common.BinaryMessenger

/** The engine's channels. Some can do more while the app is on screen. */
class AppChannels(context: Context, messenger: BinaryMessenger) {
    private val work = WorkChannel(context, messenger)
    private val privacy = PrivacyChannel(context, messenger)
    private val widgets = WidgetChannel(context, messenger)

    fun attach(activity: MainActivity) {
        work.activity = activity
        privacy.activity = activity
        activity.work = work
    }

    fun detach() {
        (work.activity as? MainActivity)?.work = null
        work.activity = null
        privacy.activity = null
    }

    fun close() {
        detach()
        work.close()
        widgets.close()
    }
}
