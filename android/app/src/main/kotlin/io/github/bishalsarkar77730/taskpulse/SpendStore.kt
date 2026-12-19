package io.github.bishalsarkar77730.taskpulse

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.os.Build
import android.provider.Telephony
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.JSONUtil
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

@SuppressLint("StaticFieldLeak")
object SpendStore {
    private const val CHANNEL = "spending"
    private const val OPEN = 1
    private val bankName = Regex("""bank|\byono\b|imobile""", RegexOption.IGNORE_CASE)

    private lateinit var app: Context
    private val prefs by lazy { app.getSharedPreferences("spending", Context.MODE_PRIVATE) }
    private val payments = Payments()

    val on get() = payments.on
    val apps get() = payments.apps
    val isActive get() = payments.isActive
    val next get() = payments.next
    val mustNote get() = payments.mustNote

    var form: SpendForm? = null
        private set(value) {
            field = value
            payments.user = value?.user
        }
    var ops = listOf<SpendOp>()
        private set
    var noteEdits = listOf<NoteEdit>()
        private set

    fun init(context: Context) {
        if (::app.isInitialized) return
        app = context.applicationContext
        payments.on = prefs.getBoolean("on", false)
        payments.apps = prefs.getStringSet("apps", null).orEmpty().toSet()
        payments.since = prefs.getLong("since", 0)
        payments.all = read { list("payments").map(::paymentOf) }.orEmpty()
        form = read { prefs.getString("form", null)?.let { spendFormOf(JSONUtil.unwrap(JSONObject(it))) } }
        ops = read { list("ops").map(::spendOpOf) }.orEmpty()
        noteEdits = read { list("note_edits").map(::noteEditOf) }.orEmpty()
    }

    private fun <T> read(value: () -> T): T? = try {
        value()
    } catch (_: Exception) {
        null
    }

    private fun list(key: String) = JSONUtil.unwrap(JSONArray(prefs.getString(key, "[]"))) as List<*>
    private fun text(list: List<Map<String, Any?>>) = JSONUtil.wrap(list).toString()
    private fun id() = UUID.randomUUID().toString()

    fun set(on: Boolean, apps: Set<String>) {
        payments.set(on, apps, System.currentTimeMillis())
        prefs.edit().putBoolean("on", on).putStringSet("apps", apps).putLong("since", payments.since).apply()
        changed()
        watch()
    }

    fun save(form: SpendForm?) {
        val before = isActive
        this.form = form
        prefs.edit().putString("form", form?.let { JSONUtil.wrap(it.toMap()).toString() }).apply()
        if (before == isActive) return
        announce()
        SpendActivity.refresh()
        watch()
    }

    private fun watch() {
        if (Build.VERSION.SDK_INT >= 26) WorkListener.instance?.refresh()
    }

    private fun changed() {
        prefs.edit().putString("payments", text(payments.all.map { it.toMap() })).apply()
        announce()
        SpendActivity.refresh()
    }

    fun isBank(pkg: String): Boolean? = when {
        !isActive -> null
        pkg in apps -> false
        pkg == Telephony.Sms.getDefaultSmsPackage(app) || bankName.containsMatchIn(pkg) || bankName.containsMatchIn(WorkStore.label(pkg)) -> true
        else -> null
    }

    fun hear(pkg: String, stamp: String, at: Long, title: String?, text: String, fromBank: Boolean) {
        val now = System.currentTimeMillis()
        if (at < payments.since || now - at > RECENT) return
        val paid = paidIn(title, text.take(1000), fromBank) ?: return
        if (!payments.hear(Heard(pkg, stamp, at, paid.amount, paid.payee), now, id())) return
        changed()
        watch()
    }

    fun opened(pkg: String, screen: String?, at: Long) = payments.opened(pkg, screen, at)
    fun later() = payments.later()

    fun unlocked() {
        payments.unlocked(System.currentTimeMillis() + 1000)
        announce()
    }

    fun isDue(now: Long): Boolean {
        if (payments.asks(now, id())) changed()
        return payments.isDue(now)
    }

    @SuppressLint("ApplySharedPref")
    fun note(payment: Payment, op: SpendOp) {
        keep(ops + op)
        SyncWorker.afterTick(app)
        payments.noted(payment.id, op.amount)
        if (op.kind == EXPENSE) form?.let { save(it.copy(category = op.category, account = op.account)) }
        changed()
    }

    fun dismiss(payment: Payment) {
        payments.dismiss(payment.id)
        changed()
    }

    @SuppressLint("ApplySharedPref")
    private fun keep(next: List<SpendOp>) {
        ops = next
        prefs.edit().putString("ops", text(ops.map { it.toMap() })).commit()
    }

    fun taken(taken: List<SpendOp>) = keep(withoutTaken(ops, taken))

    @SuppressLint("ApplySharedPref")
    fun editNote(op: String, note: String): List<String> {
        val form = form ?: return emptyList()
        val notes = if (op == ADD_NOTE) withNote(form.notes, note) else withoutNote(form.notes, note)
        noteEdits = noteEdits + NoteEdit(id(), form.user, op, note.trim())
        prefs.edit().putString("note_edits", text(noteEdits.map { it.toMap() })).commit()
        save(form.copy(notes = notes))
        SyncWorker.afterTick(app)
        return notes
    }

    fun pins(group: String): List<String> = read { list("pins_$group").map { "$it" } }.orEmpty()

    fun pin(group: String, key: String): Boolean {
        val next = togglePin(pins(group), key)
        prefs.edit().putString("pins_$group", JSONArray(next).toString()).apply()
        return key in next
    }

    fun pinTipShown(): Boolean {
        if (prefs.getBoolean("pin_tip", false)) return true
        prefs.edit().putBoolean("pin_tip", true).apply()
        return false
    }

    fun notesTaken(taken: List<NoteEdit>) {
        val done = taken.map { it.id }.toSet()
        noteEdits = noteEdits.filterNot { it.id in done }
        prefs.edit().putString("note_edits", text(noteEdits.map { it.toMap() })).apply()
    }

    private fun post(id: Int, build: Notification.Builder.() -> Unit) {
        if (Build.VERSION.SDK_INT < 26) return
        val manager = app.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Payments to note", NotificationManager.IMPORTANCE_DEFAULT).apply { setSound(null, null) },
        )
        val notification = Notification.Builder(app, CHANNEL).setSmallIcon(R.drawable.ic_notification)
            .setVisibility(Notification.VISIBILITY_PRIVATE).apply(build).build()
        manager.notify(CHANNEL, id, notification)
    }

    private fun announce() {
        val payment = payments.next
        if (payment == null) return app.getSystemService(NotificationManager::class.java).cancel(CHANNEL, OPEN)
        val more = payments.open.size - 1
        post(OPEN) {
            setContentTitle(title(payment))
            setContentText(
                when {
                    !mustNote -> "Tap to write it down. Only checked your balance? Ignore this."
                    more == 0 -> "Tap to write it down."
                    else -> "Tap to write it down, and $more more."
                },
            )
            setContentIntent(PendingIntent.getActivity(app, 12, SpendActivity.intent(app), PendingIntent.FLAG_IMMUTABLE))
            setOngoing(mustNote)
            if (!mustNote) setTimeoutAfter(REMEMBERED)
            setOnlyAlertOnce(true)
        }
    }

    fun title(payment: Payment): String {
        val amount = payment.amount ?: return "Did you just pay?"
        return listOfNotNull("You paid ${moneyText(form?.symbol.orEmpty(), amount)}", payment.payee?.let { "to $it" }).joinToString(" ")
    }

    fun limit(id: String, text: String) = post(id.hashCode()) {
        setContentTitle("Over the limit")
        setContentText(text)
        style = Notification.BigTextStyle().bigText(text)
        setContentIntent(PendingIntent.getActivity(app, 13, LaunchAction.intent(app), PendingIntent.FLAG_IMMUTABLE))
        setAutoCancel(true)
    }
}

class SpendChannel(context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "taskpulse/spending")

    init {
        SpendStore.init(context)
        WorkStore.init(context)
        channel.setMethodCallHandler { call, result ->
            try {
                var answer: Any? = null
                when (call.method) {
                    "state" -> answer = mapOf("on" to SpendStore.on, "apps" to SpendStore.apps.toList())
                    "set" -> SpendStore.set(call.argument<Boolean>("on") == true, call.argument<List<String>>("apps").orEmpty().toSet())
                    "save" -> SpendStore.save(spendFormOf(call.arguments))
                    "clear" -> SpendStore.save(null)
                    "ops" -> answer = SpendStore.ops.map { it.toMap() }
                    "taken" -> SpendStore.taken((call.arguments as? List<*>).orEmpty().map(::spendOpOf))
                    "noteEdits" -> answer = SpendStore.noteEdits.map { it.toMap() }
                    "notesTaken" -> SpendStore.notesTaken((call.arguments as? List<*>).orEmpty().map(::noteEditOf))
                    "limit" -> SpendStore.limit(requireNotNull(call.argument("id")), requireNotNull(call.argument("text")))
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(answer)
            } catch (e: IllegalArgumentException) {
                result.error("invalid", e.message, null)
            } catch (_: ClassCastException) {
                result.error("invalid", "wrong type", null)
            }
        }
    }

    fun close() = channel.setMethodCallHandler(null)
}
