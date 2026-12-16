package io.github.bishalsarkar77730.taskpulse

import java.text.Normalizer
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale

const val MINUTE = 60_000L

data class Person(val name: String, val phones: List<String> = emptyList())

data class Schedule(val days: Set<Int>, val from: Int, val to: Int)

data class Mode(
    val id: String,
    val name: String,
    val minutes: Int = 60,
    val until: Int? = null,
    val apps: Set<String> = emptySet(),
    val people: List<Person> = emptyList(),
    val schedules: List<Schedule> = emptyList(),
    val urgentWords: List<String> = emptyList(),
    val repeated: Boolean = false,
    val quietCalls: Boolean = false,
    val blocks: Boolean = false,
    val blockApps: Set<String>? = null,
    val breaks: Boolean = false,
    val work: Int = 25,
    val rest: Int = 5,
) {
    val blocked get() = if (blocks) blockApps ?: apps else emptySet()
}

data class Session(
    val modeId: String,
    val startedAt: Long,
    val endsAt: Long,
    val task: Map<String, String>? = null,
)

data class Cycle(val start: Long, val from: Long, val worked: Long)

data class Rules(
    val modes: List<Mode>,
    val session: Session? = null,
    val skipUntil: Long = 0,
    val cycle: Cycle? = null,
)

data class Phase(val resting: Boolean, val until: Long)

data class Active(
    val mode: Mode,
    val start: Long,
    val end: Long,
    val scheduled: Boolean,
    val cycleFrom: Long = start,
    val workedBefore: Long = 0,
    val task: Map<String, String>? = null,
) {
    private val work get() = mode.work * MINUTE
    private val round get() = work + mode.rest * MINUTE

    fun phase(t: Long): Phase {
        if (!mode.breaks) return Phase(false, end)
        if (t < cycleFrom) return Phase(true, minOf(cycleFrom, end))
        val began = t - (t - cycleFrom) % round
        val resting = t >= began + work
        return Phase(resting, minOf(if (resting) began + round else began + work, end))
    }

    fun share(t: Long) = ((t - start).toFloat() / (end - start)).coerceIn(0f, 1f)

    fun worked(t: Long): Long {
        if (!mode.breaks) return t - start
        val passed = maxOf(0, t - cycleFrom)
        return workedBefore + passed / round * work + minOf(passed % round, work)
    }
}

fun activeAt(rules: Rules, t: Long, zone: ZoneId): Active? {
    rules.session?.let { s ->
        val mode = rules.modes.find { it.id == s.modeId }
        if (mode != null && t >= s.startedAt && t < s.endsAt) {
            return Active(mode, s.startedAt, s.endsAt, false, task = s.task).with(rules.cycle)
        }
    }
    if (t < rules.skipUntil) return null
    val today = Instant.ofEpochMilli(t).atZone(zone).toLocalDate()
    for (mode in rules.modes) for (schedule in mode.schedules) for (day in listOf(today, today.minusDays(1))) {
        val (start, end) = schedule.on(day, zone) ?: continue
        if (t in start until end) return Active(mode, start, end, true).with(rules.cycle)
    }
    return null
}

private fun Active.with(cycle: Cycle?) =
    if (cycle?.start == start) copy(cycleFrom = cycle.from, workedBefore = cycle.worked) else this

private fun LocalDate.at(minute: Int, zone: ZoneId) =
    atTime(minute / 60, minute % 60).atZone(zone).toInstant().toEpochMilli()

private fun Schedule.on(day: LocalDate, zone: ZoneId): Pair<Long, Long>? =
    if (day.dayOfWeek.value - 1 !in days) null
    else day.at(from, zone) to (if (to <= from) day.plusDays(1) else day).at(to, zone)

fun nextBlockChange(rules: Rules, t: Long, zone: ZoneId): Long? {
    val times = mutableListOf(rules.skipUntil)
    activeAt(rules, t, zone)?.let { times += it.end }
    rules.session?.let { times += it.startedAt }
    val today = Instant.ofEpochMilli(t).atZone(zone).toLocalDate()
    for (mode in rules.modes) for (schedule in mode.schedules) for (i in 0L..7L) {
        schedule.on(today.plusDays(i), zone)?.let { times += it.first }
    }
    return times.filter { it > t }.minOrNull()
}

fun nextChange(rules: Rules, t: Long, zone: ZoneId): Long? =
    listOfNotNull(nextBlockChange(rules, t, zone), activeAt(rules, t, zone)?.phase(t)?.until).minOrNull()

fun endFor(mode: Mode, now: Long, zone: ZoneId): Long? {
    val until = mode.until ?: return now + mode.minutes * MINUTE
    val today = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
    return listOf(today, today.plusDays(1)).map { it.at(until, zone) }
        .first { it > now }.takeIf { it - now <= 12 * 60 * MINUTE }
}

fun endsAtOnce(active: Active, t: Long) = t - active.start < MINUTE

fun isEarly(end: Long, t: Long) = end - t > MINUTE / 2

fun stakes(active: Active, t: Long, streak: Int, apps: List<String>): List<String> {
    val done = active.worked(t)
    val left = duration(active.worked(active.end) - done)
    val opening = if (active.phase(t).resting) emptyList() else apps.sorted()
    return listOfNotNull(
        if (done < MINUTE) "$left of focus to go." else "${duration(done)} of focus done, $left to go.",
        active.task?.get("text")?.let { "Working on: $it" },
        if (streak < 2) null else "It would end your run of $streak finished sessions.",
        when (opening.size) {
            0 -> null
            1 -> "${opening[0]} would open again."
            2, 3 -> "${opening.dropLast(1).joinToString()} and ${opening.last()} would open again."
            else -> "${opening.take(2).joinToString()} and ${opening.size - 2} more apps would open again."
        },
    )
}

fun countdown(milliseconds: Long): String {
    val seconds = maxOf(0, milliseconds + 999) / 1000
    return "%d:%02d:%02d".format(java.util.Locale.US, seconds / 3600, seconds / 60 % 60, seconds % 60)
}

data class Run(
    val modeId: String,
    val name: String,
    val start: Long,
    val scheduled: Boolean,
    val from: Long,
    val until: Long,
    val worked: Long = 0,
    val task: Map<String, String>? = null,
)

data class Settled(val finished: List<Run>, val run: Run?)

fun settle(rules: Rules, run: Run?, seen: Long, now: Long, zone: ZoneId): Settled {
    val finished = mutableListOf<Run>()
    var current = run
    var t = seen.coerceIn(now - 7 * 24 * 60 * MINUTE, now)
    while (true) {
        val active = activeAt(rules, t, zone)
        current?.let {
            if (active == null || it.modeId != active.mode.id || it.start != active.start || it.scheduled != active.scheduled) {
                finished += it
                current = null
            }
        }
        if (active != null && current == null) {
            current = Run(active.mode.id, active.mode.name, active.start, active.scheduled, t, t, 0, active.task)
        }
        if (t >= now) return Settled(finished, current)
        val next = minOf(now, nextBlockChange(rules, t, zone) ?: now)
        if (active != null) {
            current = current?.let { it.copy(until = next, worked = it.worked + active.worked(next) - active.worked(t)) }
        }
        t = next
    }
}

data class Message(val sender: String?, val text: String? = null, val time: Long = 0)

data class Notice(
    val app: String,
    val ongoing: Boolean = false,
    val alarm: Boolean = false,
    val call: Boolean = false,
    val group: Boolean = false,
    val title: String? = null,
    val text: String? = null,
    val messages: List<Message> = emptyList(),
    val repeated: Boolean = false,
)

fun holdUntil(rules: Rules, t: Long, zone: ZoneId, notice: Notice): Long? {
    val active = activeAt(rules, t, zone) ?: return null
    val mode = active.mode
    val phase = active.phase(t)
    if (phase.resting || notice.app !in mode.apps) return null
    if (notice.ongoing || notice.alarm || notice.call) return null
    if (mode.repeated && notice.repeated) return null
    if (isFromChosen(notice, mode.people) || isUrgent(notice, mode.urgentWords)) return null
    return phase.until
}

private fun isFromChosen(notice: Notice, people: List<Person>): Boolean {
    val chosen = people.map { plainName(it.name) }.toSet()
    if (notice.messages.any { it.sender != null && plainName(it.sender) in chosen }) return true
    return !notice.group && notice.title != null && titleNames(notice.title).any { it in chosen }
}

private val countSuffix = Regex("""\s*\(\d+( [^()\d]+)?\)\s*:?\s*$""")

fun titleNames(title: String): Set<String> {
    val short = title.replace(countSuffix, "").trim().removeSuffix(":")
    return listOf(title, short, short.substringAfterLast(": ")).map(::plainName).filter { it.isNotEmpty() }.toSet()
}

fun plainName(name: String): String {
    val text = Normalizer.normalize(name, Normalizer.Form.NFKC).lowercase(Locale.ROOT)
    val plain = buildString {
        text.codePoints().forEach { c ->
            when {
                Character.isWhitespace(c) || Character.isSpaceChar(c) -> append(' ')
                c in 0xFE00..0xFE0F || c == 0x20E3 -> {}
                Character.getType(c).toByte() in ignored -> {}
                else -> appendCodePoint(c)
            }
        }
    }.trim().replace(Regex(" +"), " ")
    return plain.ifEmpty { text.trim() }
}

private val ignored = setOf(
    Character.OTHER_SYMBOL, Character.MODIFIER_SYMBOL, Character.FORMAT, Character.CONTROL,
    Character.SURROGATE, Character.PRIVATE_USE, Character.UNASSIGNED,
)

private fun isUrgent(notice: Notice, words: List<String>): Boolean {
    if (words.isEmpty()) return false
    val texts = if (notice.messages.isEmpty()) listOf(notice.text) else notice.messages.map { it.text }
    return texts.filterNotNull().any { hasWord(it, words) }
}

fun hasWord(text: String, words: List<String>): Boolean {
    val all = " ${wordsOf(text)} "
    return words.map(::wordsOf).any { it.isNotEmpty() && " $it " in all }
}

private val notWord = Regex("""[^\p{L}\p{M}\p{N}]+""")
private fun wordsOf(text: String) =
    Normalizer.normalize(text, Normalizer.Form.NFKC).lowercase(Locale.ROOT).replace(notWord, " ").trim()

class Repeats(private val window: Long = 5 * MINUTE, private val needed: Int = 3) {
    private val times = HashMap<String, Set<Long>>()

    fun add(sender: String, at: List<Long>): Boolean {
        val all = times[sender].orEmpty() + at
        val recent = all.filter { it > all.max() - window }.toSet()
        times[sender] = recent
        if (times.size > 200) times.entries.removeAll { (_, t) -> t.max() < all.max() - window }
        return recent.size >= needed
    }
}

class Callers(private val window: Long = 3 * MINUTE) {
    private var calls = listOf<Pair<String, Long>>()

    fun rangBefore(number: String?, now: Long, same: (String, String) -> Boolean): Boolean {
        if (number.isNullOrEmpty()) return false
        calls = calls.filter { now - it.second in 0..window }
        return calls.any { same(it.first, number) }.also { calls = calls + (number to now) }
    }
}

fun shouldSilenceCall(
    rules: Rules, t: Long, zone: ZoneId,
    number: String?, emergency: Boolean, rangBefore: Boolean, same: (String, String) -> Boolean,
): Boolean {
    val active = activeAt(rules, t, zone) ?: return false
    val mode = active.mode
    if (!mode.quietCalls || emergency || active.phase(t).resting) return false
    if (mode.repeated && rangBefore) return false
    return number.isNullOrEmpty() || mode.people.none { p -> p.phones.any { same(it, number) } }
}

fun pausedUntil(
    rules: Rules, t: Long, zone: ZoneId,
    app: String, never: Set<String>,
): Long? {
    val active = activeAt(rules, t, zone) ?: return null
    val phase = active.phase(t)
    if (phase.resting || app !in active.mode.blocked || app in never) return null
    return phase.until
}

private fun Any?.int(range: IntRange): Int =
    (this as? Number)?.toInt()?.takeIf { it in range } ?: throw IllegalArgumentException("not in $range: $this")

private fun Any?.words(max: Int): List<String> = (this as? List<*>).orEmpty().map {
    (it as? String)?.trim()?.takeIf { s -> s.length in 1..max } ?: throw IllegalArgumentException("bad text")
}.distinct().also { require(it.size <= 1000) { "too many" } }

private val packageName = Regex("""[A-Za-z0-9_.]{1,255}""")
private fun Any?.apps() = words(255).onEach { require(packageName.matches(it)) { "bad app" } }.toSet()

@Suppress("UNCHECKED_CAST")
private fun Any?.map(): Map<String, Any?> = this as? Map<String, Any?> ?: emptyMap()

fun modeOf(value: Any?): Mode {
    val m = value.map()
    val urgent = m["urgent"].map()
    val block = m["block"].map()
    val breaks = m["breaks"].map()
    val quietCalls = m["quietCalls"] == true
    return Mode(
        id = listOf(m["id"]).words(64).single(),
        name = listOf(m["name"]).words(60).single(),
        minutes = (m["minutes"] ?: 60).int(1..1440),
        until = m["until"]?.int(0..1439),
        apps = m["apps"].apps(),
        people = (m["people"] as? List<*>).orEmpty().map { p ->
            Person(listOf(p.map()["name"]).words(200).single(), if (quietCalls) p.map()["phones"].words(40) else emptyList())
        }.also { require(it.size <= 500) { "too many" } },
        schedules = (m["schedules"] as? List<*>).orEmpty().map { s ->
            val days = (s.map()["days"] as? List<*>).orEmpty().map { it.int(0..6) }.toSet()
            require(days.isNotEmpty()) { "no days" }
            Schedule(days, s.map()["from"].int(0..1439), s.map()["to"].int(0..1439)).also { require(it.from != it.to) { "empty" } }
        }.also { require(it.size <= 50) { "too many" } },
        urgentWords = urgent["words"].words(60),
        repeated = urgent["repeated"] == true,
        quietCalls = quietCalls,
        blocks = block["on"] == true,
        blockApps = block["apps"]?.apps(),
        breaks = breaks["on"] == true,
        work = (breaks["work"] ?: 25).int(5..240),
        rest = (breaks["rest"] ?: 5).int(1..120),
    )
}

fun Mode.toMap(): Map<String, Any?> = mapOf(
    "id" to id, "name" to name, "minutes" to minutes, "until" to until,
    "apps" to apps.toList(),
    "people" to people.map { mapOf("name" to it.name, "phones" to it.phones) },
    "schedules" to schedules.map { mapOf("days" to it.days.sorted(), "from" to it.from, "to" to it.to) },
    "urgent" to mapOf("words" to urgentWords, "repeated" to repeated),
    "quietCalls" to quietCalls,
    "block" to mapOf("on" to blocks, "apps" to blockApps?.toList()),
    "breaks" to mapOf("on" to breaks, "work" to work, "rest" to rest),
)

private fun Any?.long() = (this as Number).toLong()

fun taskOf(value: Any?): Map<String, String>? = value?.map()?.let { task ->
    listOf("date", "id", "text").associateWith { "${task[it] ?: ""}".take(500) }
}

fun sessionOf(value: Any?): Session? = value?.map()?.let {
    Session(it["modeId"] as String, it["startedAt"].long(), it["endsAt"].long(), taskOf(it["task"]))
}

fun Session.toMap() = mapOf("modeId" to modeId, "startedAt" to startedAt, "endsAt" to endsAt, "task" to task)

fun cycleOf(value: Any?): Cycle? =
    value?.map()?.let { Cycle(it["start"].long(), it["from"].long(), it["worked"].long()) }

fun Cycle.toMap() = mapOf("start" to start, "from" to from, "worked" to worked)

fun runOf(value: Any?): Run? = value?.map()?.let {
    Run(
        it["modeId"] as String, it["name"] as String, it["start"].long(), it["scheduled"] == true,
        it["from"].long(), it["until"].long(), it["worked"].long(), taskOf(it["task"]),
    )
}

fun Run.toMap() = mapOf(
    "modeId" to modeId, "name" to name, "start" to start, "scheduled" to scheduled,
    "from" to from, "until" to until, "worked" to worked, "task" to task,
)

fun presets() = listOf(Mode("work", "Work"), Mode("study", "Study", minutes = 120), Mode("sleep", "Sleep", minutes = 480))

fun duration(milliseconds: Long): String {
    val minutes = milliseconds / MINUTE
    return listOfNotNull("${minutes / 60} h".takeIf { minutes >= 60 }, "${minutes % 60} min".takeIf { minutes % 60 > 0 || minutes < 60 })
        .joinToString(" ")
}
