package io.github.bishalsarkar77730.taskpulse

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

// The home screen widgets. Colours come from resources, so that light and dark
// follow the phone.

private const val FIXED = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

private fun open(context: Context, action: String? = null): PendingIntent =
    PendingIntent.getActivity(context, 10, LaunchAction.intent(context, action), FIXED)

private fun tell(context: Context, widget: Class<*>, action: String): PendingIntent =
    PendingIntent.getBroadcast(context, 0, Intent(context, widget).setAction(action), FIXED)

private fun idsOf(context: Context, widget: Class<*>): IntArray =
    AppWidgetManager.getInstance(context)?.getAppWidgetIds(ComponentName(context, widget)) ?: IntArray(0)

/** Today's tasks, or only how many are done. */
class TodayWidget : AppWidgetProvider() {
    companion object {
        private const val REFRESH = "refresh"
        private val heading = DateTimeFormatter.ofPattern("EEE d MMM", Locale.ENGLISH)

        fun refresh(context: Context) {
            val ids = idsOf(context, TodayWidget::class.java)
            if (ids.isNotEmpty()) draw(context, ids)
        }

        private fun draw(context: Context, ids: IntArray) {
            val manager = AppWidgetManager.getInstance(context)
            val today = WidgetStore.today(context)
            for (id in ids) {
                // The height a launcher promises in portrait; small ones get no list.
                val height = manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
                val small = height in 1 until 120
                val countOnly = WidgetStore.countOnly(context, id)
                manager.updateAppWidget(id, views(context, id, today, small, countOnly))
            }
            @Suppress("DEPRECATION") // its replacement needs Android 12
            manager.notifyAppWidgetViewDataChanged(ids, R.id.widget_tasks)
            atMidnight(context)
        }

        private fun views(context: Context, id: Int, today: TodayView, small: Boolean, countOnly: Boolean): RemoteViews {
            val views = RemoteViews(context.packageName, if (small || countOnly) R.layout.widget_today_count else R.layout.widget_today)
            val message = when (today.kind) {
                Today.TASKS -> "${today.done} of ${today.total} done"
                Today.EMPTY -> "Nothing planned for today"
                Today.SIGNED_OUT -> "Open TaskPulse to sign in"
                Today.OUTDATED -> "Open TaskPulse to see today"
            }
            views.setTextViewText(R.id.widget_date, LocalDate.parse(today.date).format(heading))
            val waiting = today.kind == Today.TASKS && WidgetStore.notSynced(context)
            views.setTextViewText(R.id.widget_count, if (waiting) "$message, not synced yet" else message)
            views.setOnClickPendingIntent(R.id.widget_header, open(context))
            val signedIn = today.kind != Today.SIGNED_OUT
            views.setViewVisibility(R.id.widget_add, if (signedIn) View.VISIBLE else View.GONE)
            views.setOnClickPendingIntent(R.id.widget_add, open(context, "add_task"))
            val busy = WidgetStore.refreshing
            views.setViewVisibility(R.id.widget_refresh, if (signedIn && !busy) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_refreshing, if (signedIn && busy) View.VISIBLE else View.GONE)
            views.setOnClickPendingIntent(R.id.widget_refresh, tell(context, TodayWidget::class.java, REFRESH))
            if (!small && !countOnly) {
                val list = Intent(context, WidgetTasks::class.java).putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
                list.data = Uri.parse(list.toUri(Intent.URI_INTENT_SCHEME)) // or all widgets would share one
                @Suppress("DEPRECATION")
                views.setRemoteAdapter(R.id.widget_tasks, list)
                // Each row fills in its task, so this one has to be mutable.
                val mutable = if (android.os.Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
                views.setPendingIntentTemplate(
                    R.id.widget_tasks,
                    PendingIntent.getActivity(context, 11, Intent(context, WidgetTapActivity::class.java), mutable or PendingIntent.FLAG_UPDATE_CURRENT),
                )
            }
            return views
        }

        /** Not before the phone is used again: nobody looks while it sleeps. */
        private fun atMidnight(context: Context) {
            val at = nextDay(System.currentTimeMillis(), ZoneId.systemDefault())
            context.getSystemService(AlarmManager::class.java)
                .setWindow(AlarmManager.RTC, at, 10 * MINUTE, tell(context, TodayWidget::class.java, "new_day"))
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            REFRESH -> SyncWorker.refresh(context)
            "new_day" -> refresh(context)
            else -> super.onReceive(context, intent)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = draw(context, ids)
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) =
        draw(context, intArrayOf(id))

    override fun onDeleted(context: Context, ids: IntArray) = ids.forEach { WidgetStore.forget(context, it) }
}

/** Buttons that open a form straight away. */
class QuickAddWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val views = RemoteViews(context.packageName, R.layout.widget_quick_add)
        views.setOnClickPendingIntent(R.id.widget_task, open(context, "add_task"))
        views.setOnClickPendingIntent(R.id.widget_expense, open(context, "add_expense"))
        views.setOnClickPendingIntent(R.id.widget_note, open(context, "add_note"))
        manager.updateAppWidget(ids, views)
    }
}

/** Turns the last used mode on and off. */
class WorkWidget : AppWidgetProvider() {
    companion object {
        private const val TOGGLE = "toggle"

        /** [WorkStore] calls this at every change. Says until when, as a countdown would go stale. */
        fun refresh(context: Context) {
            val ids = idsOf(context, WorkWidget::class.java)
            if (ids.isNotEmpty()) AppWidgetManager.getInstance(context).updateAppWidget(ids, views(context))
        }

        private fun views(context: Context): RemoteViews {
            val now = System.currentTimeMillis()
            val active = WorkStore.active(now)
            val views = RemoteViews(context.packageName, if (active != null) R.layout.widget_work_on else R.layout.widget_work_off)
            val last = WorkStore.rules.modes.find { it.id == WorkStore.lastMode }
            val name: String
            val status: String
            var tap = tell(context, WorkWidget::class.java, TOGGLE)
            if (active != null) {
                val phase = active.phase(now)
                name = active.mode.name
                status = if (phase.resting) "Break until ${WorkStore.time(phase.until)}" else "Until ${WorkStore.time(active.end)}"
            } else {
                name = last?.name ?: "Work mode"
                if (last != null && WorkChannel.isReady(context, last) && endFor(last, now, WorkStore.zone) != null) {
                    status = "Off"
                } else {
                    // Android lets a tap open the app only directly, not through a broadcast.
                    status = "Set up in TaskPulse"
                    tap = open(context, "work_mode")
                }
            }
            views.setTextViewText(R.id.widget_name, name)
            views.setTextViewText(R.id.widget_status, status)
            views.setContentDescription(android.R.id.background, when {
                active != null -> "$name is on, $status. Turn off"
                status == "Off" -> "Work mode is off. Turn on $name"
                else -> "Work mode. $status"
            })
            views.setOnClickPendingIntent(android.R.id.background, tap)
            return views
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        WorkStore.init(context)
        if (intent.action != TOGGLE) return super.onReceive(context, intent)
        val last = WorkStore.rules.modes.find { it.id == WorkStore.lastMode }
        if (WorkStore.active() != null) WorkStore.stop()
        else if (last != null && WorkChannel.isReady(context, last)) WorkStore.start(last.id)
        refresh(context)
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = refresh(context)
}
