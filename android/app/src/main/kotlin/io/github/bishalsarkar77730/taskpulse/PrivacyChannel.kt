package io.github.bishalsarkar77730.taskpulse

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** The native half of lib/services/privacy.dart. */
class PrivacyChannel(context: Context, messenger: BinaryMessenger) {
    /** Kept, so that a new activity is protected like the one before. */
    private var blocked = false

    var activity: Activity? = null
        set(value) {
            field = value
            protect()
        }

    private fun protect() {
        val flag = WindowManager.LayoutParams.FLAG_SECURE
        activity?.window?.run { if (blocked) addFlags(flag) else clearFlags(flag) }
    }

    init {
        MethodChannel(messenger, "taskpulse/privacy").setMethodCallHandler { call, result ->
            when (call.method) {
                "blockScreenshots" -> {
                    blocked = call.arguments == true
                    protect()
                    result.success(null)
                }
                "copySecret" -> {
                    val clip = ClipData.newPlainText("", call.arguments as? String ?: "")
                    clip.description.extras = PersistableBundle().apply {
                        putBoolean("android.content.extra.IS_SENSITIVE", true)     // known to Android 13 and newer
                    }
                    (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(clip)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
