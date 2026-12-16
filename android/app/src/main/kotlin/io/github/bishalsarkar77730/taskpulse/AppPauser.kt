package io.github.bishalsarkar77730.taskpulse

import android.Manifest
import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.provider.Settings
import android.telecom.TelecomManager
import android.view.inputmethod.InputMethodManager

/**
 * Notices when a paused app is opened and shows [PausedActivity] over it.
 * Runs inside the connected [WorkListener], so it needs no service of its own,
 * and looks once a second only while the screen is on and a mode that pauses
 * apps is active.
 */
class AppPauser(private val context: Context) {
    companion object {
        private const val EVERY = 1000L
        private val allowedUntil = HashMap<String, Long>()

        fun allow(pkg: String) {
            allowedUntil[pkg] = System.currentTimeMillis() + 5 * MINUTE
        }

        fun hasUsageAccess(context: Context): Boolean {
            val ops = context.getSystemService(AppOpsManager::class.java)
            @Suppress("DEPRECATION")
            val mode = ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
            if (mode != AppOpsManager.MODE_DEFAULT) return mode == AppOpsManager.MODE_ALLOWED
            return context.checkSelfPermission(Manifest.permission.PACKAGE_USAGE_STATS) == PackageManager.PERMISSION_GRANTED
        }

        fun isAllowed(context: Context) = hasUsageAccess(context) && Settings.canDrawOverlays(context)

        /** Apps that are never paused: TaskPulse, phone and emergency, settings, home screen, keyboards, the system. */
        fun never(context: Context): Set<String> {
            val pm = context.packageManager
            fun handlers(intent: Intent) = pm.queryIntentActivities(intent, 0).map { it.activityInfo.packageName }
            return buildSet {
                add(context.packageName)
                addAll(system)
                context.getSystemService(TelecomManager::class.java)?.run {
                    defaultDialerPackage?.let(::add)
                    if (Build.VERSION.SDK_INT >= 29) systemDialerPackage?.let(::add)
                }
                addAll(handlers(Intent(Settings.ACTION_SETTINGS)))
                addAll(handlers(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)))
                context.getSystemService(InputMethodManager::class.java)?.enabledInputMethodList?.forEach { add(it.packageName) }
            }
        }

        private val system = listOf(
            "android", "com.android.systemui", "com.android.phone", "com.android.server.telecom", "com.android.dialer",
            "com.android.incallui", "com.samsung.android.incallui", "com.android.emergency",
            "com.google.android.apps.safetyhub", "com.sec.android.app.safetyassurance",
            "com.android.permissioncontroller", "com.google.android.permissioncontroller",
            "com.android.packageinstaller", "com.google.android.packageinstaller",
        )
    }

    private val handler = Handler(Looper.getMainLooper())
    private val usage by lazy { context.getSystemService(UsageStatsManager::class.java) }
    private var never = emptySet<String>()
    private var watching = false
    private var front: String? = null
    private var lookedAt = 0L
    private var shownAt = 0L

    private val screen = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) {
            WorkStore.tickIfDue()
            run()
        }
    }
    private val look = Runnable { look() }

    /** Waits for the screen while any mode may pause apps; looks only while one does. */
    fun refresh() {
        val needed = isAllowed(context) && (WorkStore.active()?.mode?.blocks == true ||
            WorkStore.rules.modes.any { it.blocks && it.schedules.isNotEmpty() })
        if (!needed) return stop()
        if (!watching) {
            watching = true
            context.registerReceiver(screen, IntentFilter(Intent.ACTION_SCREEN_ON).apply { addAction(Intent.ACTION_SCREEN_OFF) })
        }
        never = never(context)
        run()
    }

    fun stop() {
        handler.removeCallbacks(look)
        if (watching) context.unregisterReceiver(screen)
        watching = false
        front = null
    }

    private fun run() {
        handler.removeCallbacks(look)
        val now = System.currentTimeMillis()
        val active = WorkStore.active(now)
        val on = active != null && active.mode.blocks && !active.phase(now).resting &&
            context.getSystemService(PowerManager::class.java).isInteractive
        if (on) handler.post(look) else front = null
    }

    private fun look() {
        val now = System.currentTimeMillis()
        handler.postDelayed(look, EVERY)
        readFront(now)
        val pkg = front ?: return
        val until = pausedUntil(WorkStore.rules, now, WorkStore.zone, pkg, never, allowedUntil[pkg] ?: 0) ?: return
        if (now - shownAt < 2500) return // it is on its way
        shownAt = now
        PausedActivity.show(context, pkg, until)
    }

    /** Only the name of the app that came to the front last. */
    private fun readFront(now: Long) {
        // At first look back: the app may have been open for long.
        val from = if (front == null) now - 2 * 60 * MINUTE else lookedAt - 2000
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
            if (event.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND) front = event.packageName
        }
    }
}
