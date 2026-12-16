package io.github.bishalsarkar77730.taskpulse

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.graphics.Paint
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService

/** The rows of the Today widget. */
class WidgetTasks : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent) = Rows(applicationContext)

    class Rows(private val context: Context) : RemoteViewsFactory {
        private var today = TodayView(Today.SIGNED_OUT, "")

        override fun onCreate() {}
        override fun onDestroy() {}
        override fun onDataSetChanged() {
            today = WidgetStore.today(context)
        }

        override fun getCount() = today.tasks.size
        override fun getViewTypeCount() = 2
        override fun getItemId(position: Int) = today.tasks.getOrNull(position)?.id.hashCode().toLong()
        override fun hasStableIds() = true
        override fun getLoadingView(): RemoteViews? = null

        override fun getViewAt(position: Int): RemoteViews {
            val views = RemoteViews(context.packageName, if (today.tasks.getOrNull(position)?.done == true) R.layout.widget_task_done else R.layout.widget_task)
            val task = today.tasks.getOrNull(position) ?: return views
            views.setTextViewText(R.id.widget_text, task.text)
            if (task.done) views.setInt(R.id.widget_text, "setPaintFlags", Paint.STRIKE_THRU_TEXT_FLAG or Paint.ANTI_ALIAS_FLAG)
            views.setTextViewText(R.id.widget_time, task.time.orEmpty())
            views.setViewVisibility(R.id.widget_time, if (task.time == null) View.GONE else View.VISIBLE)
            views.setContentDescription(R.id.widget_box, if (task.done) "${task.text}, done. Untick" else "Tick off ${task.text}")
            views.setOnClickFillInIntent(R.id.widget_box, WidgetTapActivity.tick(today.date, task))
            views.setOnClickFillInIntent(R.id.widget_row, Intent())
            return views
        }
    }
}

/**
 * Where a tap on a row goes: it ticks the task, or opens the app. Shows
 * nothing itself. Only an activity can do both, and a list has one target.
 */
class WidgetTapActivity : Activity() {
    companion object {
        fun tick(date: String, task: WidgetTask): Intent =
            Intent().putExtra("date", date).putExtra("id", task.id).putExtra("done", !task.done)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val date = intent.getStringExtra("date")
        val id = intent.getStringExtra("id")
        if (date == null || id == null) {
            startActivity(LaunchAction.intent(this))
        } else {
            WidgetStore.add(this, Tick(date, id, intent.getBooleanExtra("done", true), System.currentTimeMillis()))
            TodayWidget.refresh(this)
            SyncWorker.afterTick(this)
        }
        finish()
    }
}

/** Asked when the Today widget is added, and later through the widget's own settings. */
class TodayWidgetSetup : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val result = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
        setResult(RESULT_CANCELED, result)
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) return finish()
        setContentView(R.layout.widget_today_setup)
        val choice = findViewById<android.widget.CompoundButton>(R.id.widget_count_only)
        choice.isChecked = WidgetStore.countOnly(this, id)
        findViewById<View>(R.id.widget_save).setOnClickListener {
            WidgetStore.setCountOnly(this, id, choice.isChecked)
            TodayWidget.refresh(this)
            setResult(RESULT_OK, result)
            finish()
        }
    }
}
