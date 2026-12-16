package io.github.bishalsarkar77730.taskpulse

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class WorkAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        WorkStore.init(context)
        WorkStore.tick()
        TodayWidget.refresh(context)
    }
}
