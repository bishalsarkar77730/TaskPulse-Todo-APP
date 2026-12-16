package io.github.bishalsarkar77730.taskpulse

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/** The app on screen. Its engine is shared with background work: [EngineHost]. */
class MainActivity : FlutterActivity() {
    /** Set while this activity has the engine. */
    var work: WorkChannel? = null

    override fun provideFlutterEngine(context: Context): FlutterEngine = EngineHost.engineFor(this)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EngineHost.attach(this)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        EngineHost.detach(this)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val again = savedInstanceState != null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!again) LaunchAction.from(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        LaunchAction.from(intent)
    }

    override fun onDestroy() {
        super.onDestroy()
        // Its replacement comes at once and takes the engine over as it is.
        if (isChangingConfigurations) Handler(Looper.getMainLooper()).postDelayed({ EngineHost.leave(this) }, 2000)
        else EngineHost.leave(this)
    }

    override fun onResume() {
        super.onResume()
        WorkStore.init(this)
        WorkStore.visible = true
    }

    override fun onPause() {
        WorkStore.visible = false
        super.onPause()
    }

    @Deprecated("Flutter's activity has no newer way")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (work?.onActivityResult(requestCode, resultCode, data) != true) super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (work?.onPermissionsResult(requestCode, grantResults) != true) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }
}
