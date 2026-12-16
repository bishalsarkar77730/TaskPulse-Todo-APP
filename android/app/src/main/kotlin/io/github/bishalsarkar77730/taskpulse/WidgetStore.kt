package io.github.bishalsarkar77730.taskpulse

import android.annotation.SuppressLint
import android.content.Context
import io.flutter.plugin.common.JSONUtil
import org.json.JSONArray
import org.json.JSONObject
import java.time.ZoneId

/**
 * What the home screen widgets know, in private preferences: the tasks of
 * today and the next week, and ticks the app hasn't taken over. Read from the
 * list's own thread too, so every change happens under the lock.
 */
object WidgetStore {
    private fun prefs(context: Context) = context.applicationContext.getSharedPreferences("widgets", Context.MODE_PRIVATE)

    /** Background work is under way for the refresh button. In memory: it can't outlive the process. */
    @Volatile var refreshing = false

    /** When the last tick was made, to take several together. */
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

    /** Nobody is signed in: nothing of theirs stays here. */
    @Synchronized
    fun clear(context: Context) = prefs(context).edit().remove("days").remove("ticks").remove("not_synced").apply()

    @Synchronized
    fun ticks(context: Context): List<Tick> = try {
        (JSONUtil.unwrap(JSONArray(prefs(context).getString("ticks", "[]"))) as List<*>).map(::tickOf)
    } catch (_: Exception) {
        emptyList()
    }

    /** On disk before this returns: the process may end right after. */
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

    /** The last attempt didn't reach the user's database. */
    fun notSynced(context: Context) = prefs(context).getBoolean("not_synced", false)
    fun setNotSynced(context: Context, value: Boolean) = prefs(context).edit().putBoolean("not_synced", value).apply()

    /** A choice per widget, as anyone can see a home screen. */
    fun countOnly(context: Context, widget: Int) = prefs(context).getBoolean("count_only_$widget", false)
    fun setCountOnly(context: Context, widget: Int, on: Boolean) =
        prefs(context).edit().putBoolean("count_only_$widget", on).apply()
    fun forget(context: Context, widget: Int) = prefs(context).edit().remove("count_only_$widget").apply()
}
