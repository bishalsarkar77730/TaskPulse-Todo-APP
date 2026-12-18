package io.github.bishalsarkar77730.taskpulse

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.JSONUtil
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.time.ZoneId
import kotlin.math.roundToInt

data class MoneySnapshot(
    val date: String, val month: String, val today: Double, val spent: Double, val budget: Double?, val symbol: String,
)

data class MoneyView(val today: String, val month: String, val progress: Int?, val signedIn: Boolean = true)

fun moneySnapshotOf(value: Any?): MoneySnapshot? {
    val map = value as? Map<*, *> ?: return null
    fun number(key: String) = (map[key] as? Number)?.toDouble()
    return MoneySnapshot(
        date = map["date"] as? String ?: return null,
        month = map["month"] as? String ?: return null,
        today = number("today") ?: 0.0,
        spent = number("spent") ?: 0.0,
        budget = number("budget")?.takeIf { it > 0 },
        symbol = map["symbol"] as? String ?: "",
    )
}

fun moneyView(snapshot: MoneySnapshot?, date: String): MoneyView {
    if (snapshot == null) return MoneyView("Spent today", "Open TaskPulse to sign in", null, signedIn = false)
    val today = if (snapshot.date == date) snapshot.today else 0.0
    val spent = if (snapshot.month == date.take(7)) snapshot.spent else 0.0
    val budget = snapshot.budget
    val month = when {
        budget == null -> "${moneyText(snapshot.symbol, spent)} spent this month"
        spent > budget -> "${moneyText(snapshot.symbol, spent - budget)} over budget"
        else -> "${moneyText(snapshot.symbol, budget - spent)} left this month"
    }
    val progress = budget?.let { (spent / it * 100).coerceIn(0.0, 100.0).roundToInt() }
    return MoneyView("Spent today ${moneyText(snapshot.symbol, today)}", month, progress)
}

object MoneyWidgetStore {
    private fun prefs(context: Context) = context.applicationContext.getSharedPreferences("money_widget", Context.MODE_PRIVATE)

    fun snapshot(context: Context): MoneySnapshot? = try {
        prefs(context).getString("money", null)?.let { moneySnapshotOf(JSONUtil.unwrap(JSONObject(it))) }
    } catch (_: Exception) {
        null
    }

    fun save(context: Context, value: Any?) {
        val edit = prefs(context).edit()
        if (moneySnapshotOf(value) == null) edit.remove("money") else edit.putString("money", JSONUtil.wrap(value).toString())
        edit.apply()
    }
}

class MoneyWidget : AppWidgetProvider() {
    companion object {
        private const val NEW_DAY = "new_day"
        private const val FIXED = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

        fun refresh(context: Context) {
            val ids = AppWidgetManager.getInstance(context)?.getAppWidgetIds(ComponentName(context, MoneyWidget::class.java)) ?: return
            if (ids.isNotEmpty()) draw(context, ids)
        }

        private fun draw(context: Context, ids: IntArray) {
            val zone = ZoneId.systemDefault()
            val now = System.currentTimeMillis()
            val view = moneyView(MoneyWidgetStore.snapshot(context), dayAt(now, zone))
            val views = RemoteViews(context.packageName, R.layout.widget_money)
            views.setTextViewText(R.id.money_today, view.today)
            views.setTextViewText(R.id.money_month, view.month)
            views.setViewVisibility(R.id.money_bar, if (view.progress == null) View.GONE else View.VISIBLE)
            views.setProgressBar(R.id.money_bar, 100, view.progress ?: 0, false)
            views.setViewVisibility(R.id.money_add, if (view.signedIn) View.VISIBLE else View.GONE)
            views.setContentDescription(R.id.money_header, "${view.today}. ${view.month}. Open Money")
            views.setOnClickPendingIntent(android.R.id.background, open(context, 20, if (view.signedIn) "money" else null))
            views.setOnClickPendingIntent(R.id.money_add, open(context, 21, "add_expense"))
            AppWidgetManager.getInstance(context).updateAppWidget(ids, views)
            val tick = PendingIntent.getBroadcast(context, 0, Intent(context, MoneyWidget::class.java).setAction(NEW_DAY), FIXED)
            context.getSystemService(AlarmManager::class.java).setWindow(AlarmManager.RTC, nextDay(now, zone), 10 * MINUTE, tick)
        }

        private fun open(context: Context, code: Int, action: String?): PendingIntent =
            PendingIntent.getActivity(context, code, LaunchAction.intent(context, action), FIXED)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == NEW_DAY) refresh(context) else super.onReceive(context, intent)
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = draw(context, ids)
}

class MoneyWidgetChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "taskpulse/money_widget")

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "save") return@setMethodCallHandler result.notImplemented()
            MoneyWidgetStore.save(context, call.arguments)
            MoneyWidget.refresh(context)
            result.success(null)
        }
    }

    fun close() = channel.setMethodCallHandler(null)
}
