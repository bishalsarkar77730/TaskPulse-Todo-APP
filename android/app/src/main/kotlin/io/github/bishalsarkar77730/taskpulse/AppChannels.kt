package io.github.bishalsarkar77730.taskpulse

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger

class AppChannels(context: Context, messenger: BinaryMessenger) {
    private val work = WorkChannel(context, messenger)
    private val privacy = PrivacyChannel(context, messenger)
    private val widgets = WidgetChannel(context, messenger)
    private val spending = SpendChannel(context, messenger)
    private val sms = SmsChannel(context, messenger)
    private val voice = VoiceChannel(context, messenger)
    private val money = MoneyWidgetChannel(context, messenger)
    private val pdf = PdfChannel(messenger)

    fun attach(activity: MainActivity) {
        work.activity = activity
        privacy.activity = activity
        sms.activity = activity
        voice.activity = activity
        activity.work = work
        activity.sms = sms
    }

    fun detach() {
        (work.activity as? MainActivity)?.work = null
        (sms.activity as? MainActivity)?.sms = null
        work.activity = null
        privacy.activity = null
        sms.activity = null
        voice.activity = null
    }

    fun close() {
        detach()
        work.close()
        widgets.close()
        spending.close()
        sms.close()
        voice.close()
        money.close()
        pdf.close()
    }
}
