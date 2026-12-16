package io.github.bishalsarkar77730.taskpulse

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

data class WidgetTask(
    val id: String, val text: String, val time: String?, val done: Boolean,
    val subtasks: Int = 0, val subtasksDone: Int = 0,
)

data class Snapshot(val days: Map<String, List<WidgetTask>>)

data class Tick(val date: String, val id: String, val done: Boolean, val at: Long)

enum class Today { TASKS, EMPTY, SIGNED_OUT, OUTDATED }

data class TodayView(val kind: Today, val date: String, val tasks: List<WidgetTask> = emptyList()) {
    val total get() = tasks.sumOf { 1 + it.subtasks }
    val done get() = tasks.sumOf { (if (it.done) 1 else 0) + it.subtasksDone }
}

fun dayAt(now: Long, zone: ZoneId): String = Instant.ofEpochMilli(now).atZone(zone).toLocalDate().toString()

fun nextDay(now: Long, zone: ZoneId): Long =
    Instant.ofEpochMilli(now).atZone(zone).toLocalDate().plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()

fun todayView(snapshot: Snapshot?, ticks: List<Tick>, now: Long, zone: ZoneId): TodayView {
    val date = dayAt(now, zone)
    if (snapshot == null) return TodayView(Today.SIGNED_OUT, date)
    val tasks = snapshot.days[date] ?: return TodayView(Today.OUTDATED, date)
    if (tasks.isEmpty()) return TodayView(Today.EMPTY, date)
    return TodayView(Today.TASKS, date, tasks.map { task ->
        val tick = ticks.find { it.date == date && it.id == task.id } ?: return@map task
        task.copy(done = tick.done, subtasksDone = if (tick.done) task.subtasks else task.subtasksDone)
    })
}

fun addTick(ticks: List<Tick>, tick: Tick): List<Tick> =
    ticks.filterNot { it.date == tick.date && it.id == tick.id } + tick

fun withoutTaken(ticks: List<Tick>, taken: List<Tick>): List<Tick> = ticks - taken.toSet()

@Suppress("UNCHECKED_CAST")
private fun Any?.map() = this as? Map<String, Any?> ?: throw IllegalArgumentException("not a map")

private fun Any?.text(max: Int) = (this as? String)?.take(max) ?: throw IllegalArgumentException("not text")
private fun Any?.int() = (this as? Number)?.toInt() ?: 0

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

class EngineUse {
    enum class Next { KEEP, CLOSE, DESTROY }

    private val users = HashSet<Any>()
    private var closing = false

    private var reopened = false
    var running = false
        private set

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

enum class Reason { TICK, REFRESH, CHECK, LATER }

enum class After { DONE, RETRY, SYNC_LATER }

fun afterRun(reason: Reason, answered: Boolean, waiting: Boolean, attempt: Int): After = when {
    !answered -> if (reason != Reason.CHECK && attempt < 3) After.RETRY else After.DONE
    !waiting || reason == Reason.CHECK -> After.DONE
    reason == Reason.LATER -> if (attempt < 5) After.RETRY else After.DONE
    else -> After.SYNC_LATER
}
