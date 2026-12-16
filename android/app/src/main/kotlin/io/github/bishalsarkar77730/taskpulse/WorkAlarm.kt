package io.github.bishalsarkar77730.taskpulse

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** A block or break has begun or ended, the phone restarted, or its clock changed. */
class WorkAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        WorkStore.init(context)
        WorkStore.tick()
        TodayWidget.refresh(context) // another day, perhaps
    }
}
