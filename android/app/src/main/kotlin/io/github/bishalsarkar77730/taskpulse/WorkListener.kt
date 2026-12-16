package io.github.bishalsarkar77730.taskpulse

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.annotation.RequiresApi

@RequiresApi(26)
class WorkListener : NotificationListenerService() {
    companion object {
        var instance: WorkListener? = null
            private set

        const val LOOK_AGAIN = 15_000L
        val canReturnEarly get() = Build.VERSION.SDK_INT >= 30

        fun component(context: Context) = ComponentName(context, WorkListener::class.java)

        fun isAllowed(context: Context): Boolean =
            Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners").orEmpty()
                .split(':').any { ComponentName.unflattenFromString(it) == component(context) }
    }

    private val handler = Handler(Looper.getMainLooper())
    private val repeats = Repeats()
    private val pauser by lazy { AppPauser(this) }

    private val inspected = HashMap<String, Long>()
    private val passed = HashMap<String, Long>()
    private val heldUntil = HashMap<String, Long>()
    private val heldGroups = HashSet<String>()
    private var lastHold = 0L

    private var looking = false
    private val lookAgain = Runnable { review() }
    private val tick = Runnable { WorkStore.tickIfDue() }

    override fun onCreate() {
        super.onCreate()
        SpendStore.init(this)
        WorkStore.init(this)
    }

    override fun onListenerConnected() {
        instance = this
        snoozed().filter { WorkStore.isWaiting(it.key) }.forEach { heldGroups += it.groupKey }
        WorkStore.tick()
        (active() + snoozed()).forEach(::listen)
        val since = WorkStore.active()?.start ?: return
        active().filter { it.postTime >= since }.forEach(::consider)
    }

    override fun onListenerDisconnected() = close()

    override fun onDestroy() {
        close()
        super.onDestroy()
    }

    private fun close() {
        if (instance === this) instance = null
        handler.removeCallbacksAndMessages(null)
        pauser.stop()
        WorkStore.onChange?.invoke()
    }

    fun refresh() {
        handler.removeCallbacks(tick)
        val now = System.currentTimeMillis()
        nextChange(WorkStore.rules, now, WorkStore.zone)?.let { handler.postDelayed(tick, it - now + 50) }
        pauser.refresh()
        if (WorkStore.waiting.isNotEmpty()) {
            look(0)
        } else if (WorkStore.active() == null) {
            inspected.clear()
            passed.clear()
            heldUntil.clear()
            heldGroups.clear()
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        WorkStore.tickIfDue()
        listen(sbn)
        consider(sbn)
    }

    private fun listen(sbn: StatusBarNotification) {
        if (!SpendStore.isActive || sbn.packageName == packageName) return
        if (sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val isBank = SpendStore.isBank(sbn.packageName) ?: return
        val messages = messages(sbn)
        for (message in messages) {
            val text = message.getCharSequence("text")?.toString() ?: continue
            val at = message.getLong("time")
            SpendStore.hear(sbn.packageName, "$at", at, message.getCharSequence("sender")?.toString(), text, true)
        }
        if (messages.isNotEmpty()) return
        val extras = sbn.notification.extras
        val text = extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: extras.getCharSequence(Notification.EXTRA_TEXT)
        SpendStore.hear(
            sbn.packageName, "#${sbn.key.hashCode()}", sbn.postTime, extras.getCharSequence(Notification.EXTRA_TITLE)?.toString(), "${text ?: ""}", isBank,
        )
    }

    private fun consider(sbn: StatusBarNotification) {
        val mode = WorkStore.active()?.mode ?: return
        if (sbn.packageName == packageName || sbn.packageName !in mode.apps || isAutoGroup(sbn.notification)) return
        if (sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return considerSummary(sbn, false)
        val notice = notice(sbn, mode)
        val newest = newest(sbn)
        inspected[sbn.key] = newest
        if (passed[sbn.key]?.let { newest <= it } == true) return
        decide(notice)?.let { hold(sbn, it, true) }
    }

    private fun decide(notice: Notice) =
        holdUntil(WorkStore.rules, System.currentTimeMillis(), WorkStore.zone, notice)

    private fun considerSummary(sbn: StatusBarNotification, waited: Boolean) {
        val mode = WorkStore.active()?.mode ?: return
        if (active().any { it.groupKey == sbn.groupKey && it.key != sbn.key && !WorkStore.isWaiting(it.key) }) return
        val hasHeld = sbn.groupKey in heldGroups
        if (!hasHeld && !waited) {
            handler.postDelayed({ considerSummary(sbn, true) }, 400)
            return
        }
        decide(notice(sbn, mode))?.let { hold(sbn, it, !hasHeld) }
    }

    private fun hold(sbn: StatusBarNotification, until: Long, counted: Boolean) {
        val left = until - System.currentTimeMillis()
        if (left < 1000 || Build.VERSION.SDK_INT < 26) return
        try {
            snoozeNotification(sbn.key, left)
        } catch (_: SecurityException) {
            return
        }
        lastHold = System.currentTimeMillis()
        heldUntil[sbn.key] = until
        if (sbn.isGroup) heldGroups += sbn.groupKey
        WorkStore.hold(sbn.key, sbn.packageName, counted)
        if (!looking) look(LOOK_AGAIN)
        if (sbn.isGroup && sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY == 0) {
            handler.postDelayed({
                active().find { it.groupKey == sbn.groupKey && it.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0 }
                    ?.let(::consider)
            }, 400)
        }
    }

    private fun look(delay: Long) {
        looking = true
        handler.removeCallbacks(lookAgain)
        handler.postDelayed(lookAgain, delay)
    }

    private fun review() {
        looking = false
        val all = snoozed().filter { WorkStore.isWaiting(it.key) }
        all.forEach(::listen)
        if (System.currentTimeMillis() - lastHold > 2000) WorkStore.keepWaiting(all.map { it.key })
        val now = System.currentTimeMillis()
        val active = WorkStore.active(now)
        val phase = active?.phase(now)
        if (canReturnEarly) {
            for (sbn in all) {
                val summary = sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0
                if (active == null || phase!!.resting) {
                    snoozeSafely(sbn.key, 1)
                } else if (!summary) {
                    val hold = decide(notice(sbn, active.mode, inspected[sbn.key]))
                    inspected[sbn.key] = newest(sbn)
                    if (hold == null) {
                        passed[sbn.key] = newest(sbn)
                        snoozeSafely(sbn.key, 1)
                    } else if (heldUntil[sbn.key]?.let { it < hold } == true) {
                        heldUntil[sbn.key] = hold
                        snoozeSafely(sbn.key, hold - now)
                    }
                }
            }
        }
        if (WorkStore.waiting.isNotEmpty()) look(LOOK_AGAIN)
    }

    private fun snoozeSafely(key: String, duration: Long) = try {
        snoozeNotification(key, duration)
    } catch (_: SecurityException) {
    }

    private fun active() = try {
        activeNotifications.orEmpty().toList()
    } catch (_: RuntimeException) {
        emptyList()
    }

    private fun snoozed() = try {
        if (Build.VERSION.SDK_INT < 26) emptyList() else snoozedNotifications.orEmpty().toList()
    } catch (_: RuntimeException) {
        emptyList()
    }

    private fun isAutoGroup(n: Notification) = n.flags and 0x400 != 0 || n.group == "ranker_group"

    private fun messages(sbn: StatusBarNotification): List<Bundle> {
        @Suppress("DEPRECATION")
        val all = sbn.notification.extras.getParcelableArray(Notification.EXTRA_MESSAGES).orEmpty()
        return all.filterIsInstance<Bundle>().filter { it.getCharSequence("sender") != null }
    }

    private fun newest(sbn: StatusBarNotification): Long =
        messages(sbn).maxOfOrNull { it.getLong("time") } ?: sbn.notification.`when`.takeIf { it > 0 } ?: sbn.postTime

    private fun notice(sbn: StatusBarNotification, mode: Mode, after: Long? = null): Notice {
        val n = sbn.notification
        val extras = n.extras
        val readText = mode.urgentWords.isNotEmpty()
        val bundles = messages(sbn).sortedBy { it.getLong("time") }
        val messages = bundles.map {
            Message(it.getCharSequence("sender").toString(), if (readText) it.getCharSequence("text")?.toString() else null, it.getLong("time"))
        }
        val last = messages.lastOrNull()
        val conversation = extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)?.toString()
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()
        val person = last?.sender ?: title?.takeIf { n.category == Notification.CATEGORY_MESSAGE || n.category == Notification.CATEGORY_EMAIL }
        return Notice(
            app = sbn.packageName,
            ongoing = !sbn.isClearable || n.flags and Notification.FLAG_FOREGROUND_SERVICE != 0,
            alarm = n.category == Notification.CATEGORY_ALARM,
            call = n.category == Notification.CATEGORY_CALL || n.fullScreenIntent != null ||
                extras.getString(Notification.EXTRA_TEMPLATE)?.endsWith("CallStyle") == true,
            group = extras.getBoolean("android.isGroupConversation") ||
                (last != null && !conversation.isNullOrBlank() && plainName(conversation) != plainName(last.sender.orEmpty())),
            title = title,
            text = if (readText) listOfNotNull(
                extras.getCharSequence(Notification.EXTRA_TEXT), extras.getCharSequence(Notification.EXTRA_BIG_TEXT),
            ).joinToString("\n") else null,
            messages = if (after == null) listOfNotNull(last) else messages.filter { it.time > after },
            repeated = mode.repeated && person != null && repeats.add(
                "${sbn.packageName}/${plainName(person)}",
                if (last == null) listOf(newest(sbn)) else messages.filter { it.sender == last.sender }.map { it.time },
            ),
        )
    }
}
