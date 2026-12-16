package io.github.bishalsarkar77730.taskpulse

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/** Work mode in the quick settings: turns the last used mode on and off. */
class WorkTile : TileService() {
    companion object {
        fun refresh(context: Context) = try {
            requestListeningState(context, ComponentName(context, WorkTile::class.java))
        } catch (_: RuntimeException) { // not added
        }
    }

    override fun onCreate() {
        super.onCreate()
        WorkStore.init(this)
    }

    override fun onStartListening() = show()

    override fun onClick() {
        if (WorkStore.active() != null) afterUnlock { WorkStore.stop() }
        else if (!start()) afterUnlock(::openApp)
        show()
    }

    private fun afterUnlock(action: () -> Unit) = if (isLocked) unlockAndRun(action) else action()

    /** False if it has to be set up in the app first. */
    private fun start(): Boolean {
        val mode = WorkStore.rules.modes.find { it.id == WorkStore.lastMode } ?: return false
        return WorkChannel.isReady(this, mode) && WorkStore.start(mode.id)
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun openApp() {
        val intent = LaunchAction.intent(this, "work_mode")
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(PendingIntent.getActivity(this, 1, intent, PendingIntent.FLAG_IMMUTABLE))
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }

    private fun show() {
        val tile = qsTile ?: return
        val active = WorkStore.active()
        val name = active?.mode?.name ?: WorkStore.rules.modes.find { it.id == WorkStore.lastMode }?.name
        val status = active?.let { "Until ${WorkStore.time(it.end)}" } ?: name
        tile.state = if (active != null) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        if (Build.VERSION.SDK_INT >= 29) {
            tile.label = if (active != null) name else "Work mode"
            tile.subtitle = status
        } else {
            tile.label = if (active != null) "$name, $status" else "Work mode"
        }
        tile.updateTile()
    }
}
