package io.github.bishalsarkar77730.taskpulse

import android.annotation.SuppressLint
import android.content.Context
import io.flutter.plugin.common.JSONUtil
import org.json.JSONArray
import org.json.JSONObject
import java.time.ZoneId

object WidgetStore {
    private fun prefs(context: Context) = context.applicationContext.getSharedPreferences("widgets", Context.MODE_PRIVATE)

    @Volatile var refreshing = false

    @Volatile var lastTick = 0L

    @Synchronized
    fun today(context: Context, now: Long = System.currentTimeMillis()): TodayView =
        todayView(snapshot(context), ticks(context), now, ZoneId.systemDefault())

    private fun snapshot(context: Context): Snapshot? = try {
        prefs(context).getString("days", null)?.let { snapshotOf(JSONUtil.unwrap(JSONObject(it))) }
    } catch (_: Exception) {
        null
    }

    @Synchronized
    fun saveSnapshot(context: Context, snapshot: Snapshot) =
        prefs(context).edit().putString("days", JSONUtil.wrap(snapshot.toMap()).toString()).apply()

    @Synchronized
    fun clear(context: Context) = prefs(context).edit().remove("days").remove("ticks").remove("not_synced").apply()

    @Synchronized
    fun ticks(context: Context): List<Tick> = try {
        (JSONUtil.unwrap(JSONArray(prefs(context).getString("ticks", "[]"))) as List<*>).map(::tickOf)
    } catch (_: Exception) {
        emptyList()
    }

    @SuppressLint("ApplySharedPref")
    private fun save(context: Context, ticks: List<Tick>) {
        prefs(context).edit().putString("ticks", JSONUtil.wrap(ticks.map { it.toMap() }).toString()).commit()
    }

    @Synchronized
    fun add(context: Context, tick: Tick) {
        lastTick = System.currentTimeMillis()
        save(context, addTick(ticks(context), tick))
    }

    @Synchronized
    fun taken(context: Context, taken: List<Tick>) = save(context, withoutTaken(ticks(context), taken))

    fun notSynced(context: Context) = prefs(context).getBoolean("not_synced", false)
    fun setNotSynced(context: Context, value: Boolean) = prefs(context).edit().putBoolean("not_synced", value).apply()

    fun countOnly(context: Context, widget: Int) = prefs(context).getBoolean("count_only_$widget", false)
    fun setCountOnly(context: Context, widget: Int, on: Boolean) =
        prefs(context).edit().putBoolean("count_only_$widget", on).apply()
    fun forget(context: Context, widget: Int) = prefs(context).edit().remove("count_only_$widget").apply()
}
