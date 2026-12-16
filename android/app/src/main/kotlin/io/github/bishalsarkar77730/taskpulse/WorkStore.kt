package io.github.bishalsarkar77730.taskpulse

import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.JSONUtil
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.time.ZoneId
import java.util.Date
import java.util.Locale

/**
 * Work mode's settings and state, shared by the app, the services and the
 * tile, all in one process and on the main thread. Kept in private
 * preferences, so that it works without the app being open.
 */
@SuppressLint("StaticFieldLeak") // the application's context
object WorkStore {
    private lateinit var app: Context
    private val prefs by lazy { app.getSharedPreferences("work_mode", Context.MODE_PRIVATE) }

    var rules = Rules(presets())
        private set
    var lastMode = "work"
        private set

    /** The user's last start or stop, for the computer. */
    private var change: Map<String, Any?>? = null

    private var run: Run? = null
    private var seen = 0L

    /** What was held since [run] began: a fingerprint of each notification -> its app. */
    private var held = mapOf<String, String>()

    /** Fingerprints of held notifications that haven't come back, of earlier runs too. */
    var waiting = setOf<String>()
        private set
    private var summary: Map<String, Any?>? = null
    private var history = listOf<Map<String, Any?>>()

    /** The last announced block and whether it was a break. */
    private var announced = ""
    private var nextChange: Long? = null

    /** What ended during the current [update]. */
    private var justDone: Map<String, Any?>? = null

    /** The computer ended it and shows the summary itself. */
    private var endedElsewhere = false
    private var endedEarly = false

    /** Tells the open app to read [state] again. */
    var onChange: (() -> Unit)? = null

    /** The app is on screen: no notifications needed. */
    var visible = false
        set(value) {
            field = value
            if (value) cancelNotice()
        }

    val zone: ZoneId get() = ZoneId.systemDefault()
    fun active(now: Long = System.currentTimeMillis()) = activeAt(rules, now, zone)

    fun init(context: Context) {
        if (::app.isInitialized) return
        app = context.applicationContext
        try {
            prefs.getString("state", null)?.let(::load)
        } catch (e: Exception) {
            Log.w("WorkMode", "Unreadable state, starting anew: ${e.javaClass.simpleName}")
        }
        tick()
    }

    @Suppress("UNCHECKED_CAST")
    private fun load(text: String) {
        val m = JSONUtil.unwrap(JSONObject(text)) as Map<String, Any?>
        rules = Rules(
            (m["modes"] as List<*>).map(::modeOf).ifEmpty { presets() },
            sessionOf(m["session"]), (m["skipUntil"] as Number).toLong(), cycleOf(m["cycle"]),
        )
        lastMode = m["lastMode"] as String
        change = m["change"] as? Map<String, Any?>
        run = runOf(m["run"])
        seen = (m["seen"] as Number).toLong()
        held = m["held"] as? Map<String, String> ?: emptyMap()
        waiting = (m["waiting"] as? List<String>).orEmpty().toSet()
        summary = m["summary"] as? Map<String, Any?>
        history = (m["history"] as? List<Map<String, Any?>>).orEmpty()
        announced = m["announced"] as? String ?: ""
    }

    private fun save() {
        val state = mapOf(
            "modes" to rules.modes.map { it.toMap() }, "session" to rules.session?.toMap(),
            "skipUntil" to rules.skipUntil, "cycle" to rules.cycle?.toMap(), "lastMode" to lastMode,
            "change" to change, "run" to run?.toMap(), "seen" to seen, "held" to held,
            "waiting" to waiting.toList(), "summary" to summary, "history" to history, "announced" to announced,
        )
        prefs.edit().putString("state", JSONUtil.wrap(state).toString()).apply()
    }

    // ── keeping up with time ─────────────────────────────────────────────

    /** Cheap: does something only when a block or break has begun or ended. */
    fun tickIfDue() {
        if (nextChange?.let { System.currentTimeMillis() >= it } == true) tick()
    }

    fun tick() = update {}

    private fun update(change: (now: Long) -> Unit) {
        val now = System.currentTimeMillis()
        justDone = null
        follow(now)
        change(now)
        follow(now)
        endedElsewhere = false
        endedEarly = false
        announce(now)
        save()
        nextChange = nextChange(rules, now, zone)
        setAlarm()
        WorkListener.instance?.refresh()
        WorkTile.refresh(app)
        WorkWidget.refresh(app)
        onChange?.invoke()
    }

    private fun follow(now: Long) {
        val settled = settle(rules, run, if (seen == 0L) now else seen, now, zone)
        for (done in settled.finished) record(done)
        if (settled.finished.isNotEmpty() || run == null) held = emptyMap()
        run = settled.run
        seen = now
        rules.session?.let { if (it.endsAt <= now) rules = rules.copy(session = null) }
    }

    private fun record(done: Run) {
        if (done.until - done.from < MINUTE) return
        val entry = mapOf(
            "start" to done.from, "end" to done.until, "mode" to done.name,
            "minutes" to done.worked / MINUTE, "held" to held.size,
        )
        history = (listOf(entry) + history).take(30)
        if (endedElsewhere) return
        summary = entry + mapOf("apps" to counts(), "task" to done.task, "early" to endedEarly)
        justDone = summary
    }

    /** Held notifications per app, by the app's name. */
    private fun counts(): Map<String, Int> = held.values.groupingBy(::label).eachCount()

    fun label(pkg: String): String = try {
        app.packageManager.run { getApplicationLabel(getApplicationInfo(pkg, 0)).toString() }
    } catch (_: Exception) {
        pkg
    }

    /** A quiet notification when a break begins or ends and when it is over, if the app isn't open. */
    private fun announce(now: Long) {
        val active = active(now)
        val phase = active?.phase(now)
        val current = if (active == null) "" else "${active.start}:${phase!!.resting}"
        if (current == announced) return
        val before = announced
        announced = current
        if (visible) return
        val begun = before.substringBefore(':') != current.substringBefore(':')
        if (active != null && !begun && active.mode.breaks) {
            if (phase!!.resting) notice("Break until ${time(phase.until)}", "Held notifications are coming back.")
            else notice("Back to ${active.mode.name}", "Until ${time(phase.until)}.")
        } else if (begun && before.isNotEmpty()) {
            val done = justDone ?: return
            if ((done["end"] as Number).toLong() < now - 12 * 60 * MINUTE) return
            val apps = (done["apps"] as Map<*, *>).entries.joinToString { "${it.key} ${it.value}" }
            val focused = duration((done["minutes"] as Number).toLong() * MINUTE)
            notice("${done["mode"]} is over", "$focused focused." + if (apps.isEmpty()) "" else " Held: $apps.")
        }
    }

    // ── what the user does ───────────────────────────────────────────────

    fun saveModes(modes: List<Mode>) {
        require(modes.isNotEmpty() && modes.size <= 50 && modes.map { it.id }.toSet().size == modes.size) { "bad modes" }
        update {
            rules = rules.copy(modes = modes)
            if (modes.none { it.id == lastMode }) lastMode = modes.first().id
        }
    }

    /** [by] is "phone" for the user, "computer" for a state from there. False if its end time has passed. */
    fun start(
        modeId: String, task: Map<String, String>? = null, by: String = "phone",
        startedAt: Long? = null, endsAt: Long? = null, changedAt: Long? = null,
    ): Boolean {
        val mode = requireNotNull(rules.modes.find { it.id == modeId }) { "no such mode" }
        val now = System.currentTimeMillis()
        val end = endsAt ?: endFor(mode, now, zone) ?: return false
        require(end > now && end <= now + 25 * 60 * MINUTE) { "bad end" }
        update {
            lastMode = modeId
            rules = rules.copy(session = Session(modeId, minOf(startedAt ?: now, now), end, task), cycle = null)
            note(true, changedAt ?: now, by)
        }
        return true
    }

    fun choose(modeId: String) = update {
        require(rules.modes.any { it.id == modeId }) { "no such mode" }
        lastMode = modeId
    }

    fun stop(by: String = "phone", changedAt: Long? = null) = update { now ->
        endedElsewhere = by == "computer"
        endedEarly = true
        val wasManual = rules.session != null
        if (wasManual) note(false, changedAt ?: now, by)
        rules = rules.copy(session = null)
        // Off means off: also the schedule, until it would have ended.
        if (by == "phone") active(now)?.let { rules = rules.copy(skipUntil = it.end) }
    }

    fun extend(minutes: Int) = update { now ->
        val session = rules.session ?: return@update
        rules = rules.copy(session = session.copy(endsAt = minOf(session.endsAt + minutes * MINUTE, now + 24 * 60 * MINUTE)))
        note(true, now, "phone")
    }

    /** Back to work now, or, with [minutes], that much later. */
    fun moveBreak(minutes: Int?) = update { now ->
        val active = active(now) ?: return@update
        val phase = active.phase(now)
        if (!phase.resting) return@update
        val from = if (minutes == null) now else phase.until + minutes * MINUTE
        rules = rules.copy(cycle = Cycle(active.start, from, active.worked(now)))
    }

    fun summarySeen() = update { summary = null }

    private fun note(on: Boolean, at: Long, by: String) {
        val session = rules.session ?: return
        change = mapOf(
            "on" to on, "mode" to rules.modes.find { it.id == session.modeId }?.name,
            "started_at" to session.startedAt, "ends_at" to session.endsAt,
            "changed_at" to at, "by" to by, "task" to session.task,
        )
    }

    // ── what the listener reports ────────────────────────────────────────

    fun hold(key: String, pkg: String, counted: Boolean) {
        val mark = mark(key)
        waiting = waiting + mark
        if (counted) held = held + (mark to pkg)
        save()
        onChange?.invoke()
    }

    fun isWaiting(key: String) = mark(key) in waiting

    /** Forgets what is no longer waiting. */
    fun keepWaiting(keys: Collection<String>) {
        val still = keys.map(::mark).toSet() intersect waiting
        if (still != waiting) {
            waiting = still
            save()
        }
    }

    /** A notification's key can contain a chat's number, so only its hash is kept. */
    private fun mark(key: String) = java.security.MessageDigest.getInstance("SHA-256")
        .digest(key.toByteArray()).take(9).joinToString("") { "%02x".format(it) }

    // ── for the app ──────────────────────────────────────────────────────

    fun state(): Map<String, Any?> {
        val active = active()
        return mapOf(
            "modes" to rules.modes.map { it.toMap() }, "lastMode" to lastMode,
            "active" to active?.let {
                mapOf(
                    "modeId" to it.mode.id, "start" to it.start, "end" to it.end, "scheduled" to it.scheduled,
                    "cycleFrom" to it.cycleFrom, "worked" to it.workedBefore, "task" to it.task,
                )
            },
            "held" to counts(), "summary" to summary, "history" to history, "change" to change,
        )
    }

    // ── alarm and notifications ──────────────────────────────────────────

    fun time(at: Long): String = SimpleDateFormat("h:mm a", Locale.US).format(Date(at))

    /** Only for the quiet notifications and the tile; may be late while the phone sleeps. */
    private fun setAlarm() {
        val alarms = app.getSystemService(AlarmManager::class.java)
        val intent = PendingIntent.getBroadcast(app, 0, Intent(app, WorkAlarm::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        when (val at = nextChange) {
            null -> alarms.cancel(intent)
            else -> alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
        }
    }

    private const val CHANNEL = "work_mode"

    private fun notice(title: String, text: String) {
        if (Build.VERSION.SDK_INT >= 26) show(title, text)
    }

    @RequiresApi(26)
    private fun show(title: String, text: String) {
        val manager = app.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "Work mode", NotificationManager.IMPORTANCE_LOW))
        val open = PendingIntent.getActivity(app, 0, Intent(app, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        manager.notify(
            CHANNEL, 1,
            Notification.Builder(app, CHANNEL).setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(title).setContentText(text).setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(open).setAutoCancel(true).build(),
        )
    }

    private fun cancelNotice() = app.getSystemService(NotificationManager::class.java).cancel(CHANNEL, 1)
}
