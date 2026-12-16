package io.github.bishalsarkar77730.taskpulse

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger

class AppChannels(context: Context, messenger: BinaryMessenger) {
    private val work = WorkChannel(context, messenger)
    private val privacy = PrivacyChannel(context, messenger)
    private val widgets = WidgetChannel(context, messenger)
    private val spending = SpendChannel(context, messenger)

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
        spending.close()
    }
}
