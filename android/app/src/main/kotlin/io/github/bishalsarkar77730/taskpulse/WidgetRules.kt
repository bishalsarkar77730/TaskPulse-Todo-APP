package io.github.bishalsarkar77730.taskpulse

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

// What the Today widget shows and how its ticks travel. Pure functions, like
// WorkRules.kt. Only the app writes to its encrypted store: a tick made on the
// home screen is kept here until the app says it has taken it over.

/** [time] is ready to show. Subtasks count as items too, as in the app. */
data class WidgetTask(
    val id: String, val text: String, val time: String?, val done: Boolean,
    val subtasks: Int = 0, val subtasksDone: Int = 0,
)

/** Days as `yyyy-MM-dd`: today and the next week, as the app last knew them. */
data class Snapshot(val days: Map<String, List<WidgetTask>>)

/** [at] is when it was tapped, in milliseconds. */
data class Tick(val date: String, val id: String, val done: Boolean, val at: Long)

enum class Today { TASKS, EMPTY, SIGNED_OUT, OUTDATED }

data class TodayView(val kind: Today, val date: String, val tasks: List<WidgetTask> = emptyList()) {
    val total get() = tasks.sumOf { 1 + it.subtasks }
    val done get() = tasks.sumOf { (if (it.done) 1 else 0) + it.subtasksDone }
}

fun dayAt(now: Long, zone: ZoneId): String = Instant.ofEpochMilli(now).atZone(zone).toLocalDate().toString()

/** The first moment of tomorrow. */
fun nextDay(now: Long, zone: ZoneId): Long =
    Instant.ofEpochMilli(now).atZone(zone).toLocalDate().plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()

/** Today by the clock, with what was ticked since the app last looked. */
fun todayView(snapshot: Snapshot?, ticks: List<Tick>, now: Long, zone: ZoneId): TodayView {
    val date = dayAt(now, zone)
    if (snapshot == null) return TodayView(Today.SIGNED_OUT, date)
    val tasks = snapshot.days[date] ?: return TodayView(Today.OUTDATED, date)
    if (tasks.isEmpty()) return TodayView(Today.EMPTY, date)
    return TodayView(Today.TASKS, date, tasks.map { task ->
        val tick = ticks.find { it.date == date && it.id == task.id } ?: return@map task
        // Ticking a task also ticks its subtasks, as in the app.
        task.copy(done = tick.done, subtasksDone = if (tick.done) task.subtasks else task.subtasksDone)
    })
}

/** The last tap on a task counts. */
fun addTick(ticks: List<Tick>, tick: Tick): List<Tick> =
    ticks.filterNot { it.date == tick.date && it.id == tick.id } + tick

/** Forgets what the app took over. A task tapped again meanwhile stays. */
fun withoutTaken(ticks: List<Tick>, taken: List<Tick>): List<Tick> = ticks - taken.toSet()

// ── stored form ──────────────────────────────────────────────────────────

@Suppress("UNCHECKED_CAST")
private fun Any?.map() = this as? Map<String, Any?> ?: throw IllegalArgumentException("not a map")

private fun Any?.text(max: Int) = (this as? String)?.take(max) ?: throw IllegalArgumentException("not text")
private fun Any?.int() = (this as? Number)?.toInt() ?: 0

/** Throws IllegalArgumentException, also for a day that is none. */
private fun Any?.day(): String = try {
    LocalDate.parse(text(10)).toString()
} catch (_: java.time.format.DateTimeParseException) {
    throw IllegalArgumentException("not a day")
}

fun snapshotOf(value: Any?): Snapshot = Snapshot(value.map().entries.associate { (date, tasks) ->
    date.day() to (tasks as? List<*>).orEmpty().take(200).map {
        val t = it.map()
        WidgetTask(t["id"].text(200), t["text"].text(300), t["time"] as? String, t["done"] == true, t["subtasks"].int(), t["subtasksDone"].int())
    }
})

fun Snapshot.toMap() = days.mapValues { (_, tasks) ->
    tasks.map {
        mapOf("id" to it.id, "text" to it.text, "time" to it.time, "done" to it.done,
            "subtasks" to it.subtasks, "subtasksDone" to it.subtasksDone)
    }
}

fun tickOf(value: Any?): Tick = value.map().let {
    Tick(it["date"].day(), it["id"].text(200), it["done"] == true, (it["at"] as? Number)?.toLong() ?: throw IllegalArgumentException("no time"))
}

fun Tick.toMap() = mapOf("date" to date, "id" to id, "done" to done, "at" to at)

// ── the one Flutter engine ───────────────────────────────────────────────

/**
 * Who needs the engine: the app on screen, background work. There is one
 * engine per process, so that the encrypted store is never opened twice. When
 * nobody needs it any more it first closes the store, which takes a moment;
 * whoever comes meanwhile simply uses it again.
 */
class EngineUse {
    enum class Next { KEEP, CLOSE, DESTROY }

    private val users = HashSet<Any>()
    private var closing = false

    /** Somebody came while the store was being closed, so it is open again. */
    private var reopened = false
    var running = false
        private set
    val isIdle get() = users.isEmpty()

    /** True if the engine has to be started. */
    fun join(user: Any): Boolean {
        users += user
        if (closing) reopened = true
        return !running.also { running = true }
    }

    fun leave(user: Any): Next {
        if (!users.remove(user) || users.isNotEmpty() || !running || closing) return Next.KEEP
        closing = true
        reopened = false
        return Next.CLOSE
    }

    /** The store is closed, or didn't answer in time. */
    fun closed(): Next {
        if (!closing) return Next.KEEP
        if (users.isNotEmpty()) {
            closing = false
            return Next.KEEP
        }
        if (reopened) {
            reopened = false
            return Next.CLOSE
        }
        closing = false
        running = false
        return Next.DESTROY
    }
}

// ── background work ──────────────────────────────────────────────────────

/** Why the app's engine is asked to work in the background. */
enum class Reason { TICK, REFRESH, CHECK, LATER }

enum class After { DONE, RETRY, SYNC_LATER }

/** [answered]: the store could be opened. [waiting]: a database is connected but couldn't be reached. */
fun afterRun(reason: Reason, answered: Boolean, waiting: Boolean, attempt: Int): After = when {
    !answered -> if (reason != Reason.CHECK && attempt < 3) After.RETRY else After.DONE
    !waiting || reason == Reason.CHECK -> After.DONE // the next check comes anyway
    reason == Reason.LATER -> if (attempt < 5) After.RETRY else After.DONE
    else -> After.SYNC_LATER
}
