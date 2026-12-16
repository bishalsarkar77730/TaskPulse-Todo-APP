package io.github.bishalsarkar77730.taskpulse

import android.Manifest
import android.app.AppOpsManager
import android.app.KeyguardManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.provider.Settings
import android.provider.Telephony
import android.telecom.TelecomManager
import android.view.inputmethod.InputMethodManager

class AppPauser(private val context: Context) {
    companion object {
        private const val EVERY = 1000L
        private const val SELDOM = 5000L

        fun hasUsageAccess(context: Context): Boolean {
            val ops = context.getSystemService(AppOpsManager::class.java)
            @Suppress("DEPRECATION")
            val mode = ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
            if (mode != AppOpsManager.MODE_DEFAULT) return mode == AppOpsManager.MODE_ALLOWED
            return context.checkSelfPermission(Manifest.permission.PACKAGE_USAGE_STATS) == PackageManager.PERMISSION_GRANTED
        }

        fun isAllowed(context: Context) = hasUsageAccess(context) && Settings.canDrawOverlays(context)

        fun never(context: Context): Set<String> {
            val pm = context.packageManager
            fun handlers(intent: Intent) = pm.queryIntentActivities(intent, 0).map { it.activityInfo.packageName }
            return buildSet {
                add(context.packageName)
                addAll(system)
                addAll(calls(context))
                Telephony.Sms.getDefaultSmsPackage(context)?.let(::add)
                addAll(handlers(Intent(Settings.ACTION_SETTINGS)))
                addAll(handlers(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)))
                context.getSystemService(InputMethodManager::class.java)?.enabledInputMethodList?.forEach { add(it.packageName) }
            }
        }

        private fun calls(context: Context) = buildSet {
            addAll(listOf(
                "com.android.phone", "com.android.server.telecom", "com.android.dialer", "com.android.incallui",
                "com.samsung.android.incallui", "com.android.emergency", "com.android.cellbroadcastreceiver",
                "com.google.android.cellbroadcastreceiver", "com.google.android.apps.safetyhub", "com.sec.android.app.safetyassurance",
            ))
            context.getSystemService(TelecomManager::class.java)?.run {
                defaultDialerPackage?.let(::add)
                if (Build.VERSION.SDK_INT >= 29) systemDialerPackage?.let(::add)
            }
            context.packageManager.queryIntentActivities(Intent("com.android.phone.EmergencyDialer.DIAL"), 0)
                .forEach { add(it.activityInfo.packageName) }
        }

        private val system = listOf(
            "android", "com.android.systemui",
            "com.android.permissioncontroller", "com.google.android.permissioncontroller",
            "com.android.packageinstaller", "com.google.android.packageinstaller",
        )
    }

    private val handler = Handler(Looper.getMainLooper())
    private val usage by lazy { context.getSystemService(UsageStatsManager::class.java) }
    private var never = emptySet<String>()
    private var calls = emptySet<String>()
    private var watching = false
    private var front: String? = null
    private var screen: String? = null
    private var eventAt = 0L
    private var lookedAt = 0L
    private var shownAt = 0L

    private val screenChange = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) {
            WorkStore.tickIfDue()
            if (intent.action != Intent.ACTION_SCREEN_OFF && isUsed()) SpendStore.unlocked()
            run()
        }
    }
    private val look = Runnable { look() }

    fun refresh() {
        val needed = isAllowed(context) && (SpendStore.isActive || WorkStore.active()?.mode?.blocks == true ||
            WorkStore.rules.modes.any { it.blocks && it.schedules.isNotEmpty() })
        if (!needed) return stop()
        if (!watching) {
            watching = true
            context.registerReceiver(screenChange, IntentFilter(Intent.ACTION_SCREEN_ON).apply {
                addAction(Intent.ACTION_SCREEN_OFF)
                addAction(Intent.ACTION_USER_PRESENT)
            })
        }
        never = never(context)
        calls = calls(context)
        run()
    }

    fun stop() {
        handler.removeCallbacks(look)
        if (watching) context.unregisterReceiver(screenChange)
        watching = false
        front = null
        eventAt = 0
    }

    private fun run() {
        handler.removeCallbacks(look)
        if ((pauses(System.currentTimeMillis()) || SpendStore.isActive) && isUsed()) handler.post(look)
    }

    private fun pauses(now: Long) = WorkStore.active(now)?.let { it.mode.blocks && !it.phase(now).resting } == true

    private fun isUsed() = context.getSystemService(PowerManager::class.java).isInteractive &&
        !context.getSystemService(KeyguardManager::class.java).isKeyguardLocked

    private fun look() {
        val now = System.currentTimeMillis()
        readFront(now)
        showForm(now)
        handler.removeCallbacks(look)
        handler.postDelayed(look, if (SpendStore.mustNote || pauses(now)) EVERY else SELDOM)
        val pkg = front ?: return
        pausedUntil(WorkStore.rules, now, WorkStore.zone, pkg, never) ?: return
        if (now - shownAt < 2500) return
        shownAt = now
        PausedActivity.show(context, pkg)
    }

    private fun showForm(now: Long) {
        if (!SpendStore.isDue(now) || SpendActivity.isOpen) return
        val app = front ?: return
        if (pausedUntil(WorkStore.rules, now, WorkStore.zone, app, never) != null) return SpendStore.later()
        val calling = context.getSystemService(AudioManager::class.java).mode != AudioManager.MODE_NORMAL
        if (calling || app in calls || isPinPage(screen)) return
        SpendStore.later()
        context.startActivity(SpendActivity.intent(context))
    }

    private fun readFront(now: Long) {
        val first = front == null
        val from = if (first) now - 2 * 60 * MINUTE else lookedAt - 2000
        val events = try {
            usage.queryEvents(from, now)
        } catch (_: SecurityException) {
            null
        } ?: return
        lookedAt = now
        val event = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            @Suppress("DEPRECATION")
            if (event.eventType != UsageEvents.Event.MOVE_TO_FOREGROUND || event.timeStamp <= eventAt) continue
            eventAt = event.timeStamp
            front = event.packageName
            screen = event.className
            if (!first) SpendStore.opened(event.packageName, event.className, eventAt)
        }
        if (first) front?.let { SpendStore.opened(it, null, eventAt) }
    }
}
