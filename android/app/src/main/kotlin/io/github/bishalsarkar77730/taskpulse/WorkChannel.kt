package io.github.bishalsarkar77730.taskpulse

import android.Manifest
import android.app.Activity
import android.app.StatusBarManager
import android.app.role.RoleManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.ContactsContract.Contacts
import android.provider.Settings
import android.service.notification.NotificationListenerService
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/** What lib/services/work_platform.dart asks for: state, settings screens, apps and contacts. */
class WorkChannel(private val context: Context, messenger: BinaryMessenger) {
    companion object {
        private const val PICK = 7301
        private const val ROLE = 7302
        private const val CONTACTS = 7303

        /** Holding notifications came with Android 8. */
        fun isSupported() = Build.VERSION.SDK_INT >= 26

        private fun hasAccess(context: Context) = Build.VERSION.SDK_INT >= 26 && WorkListener.isAllowed(context)

        /** Whether turning [mode] on would do something. */
        fun isReady(context: Context, mode: Mode) = hasAccess(context) &&
            (mode.apps.isNotEmpty() || mode.blocked.isNotEmpty() || mode.quietCalls)
    }

    private val channel = MethodChannel(messenger, "taskpulse/work_mode")
    private val background = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    /** Who waits for the system screen that is open. */
    private var waiting: MethodChannel.Result? = null

    /** The app on screen; null while it works in the background. */
    var activity: Activity? = null

    private fun screen() = activity ?: throw ActivityNotFoundException()

    init {
        WorkStore.init(context)
        WorkStore.onChange = { channel.invokeMethod("changed", null) }
        channel.setMethodCallHandler { call, result ->
            try {
                handle(call, result)
            } catch (e: IllegalArgumentException) {
                result.error("invalid", e.message, null)
            } catch (_: ClassCastException) {
                result.error("invalid", "wrong type", null)
            } catch (_: ActivityNotFoundException) {
                result.error("no_screen", "This phone has no such screen", null)
            }
        }
    }

    fun close() {
        WorkStore.onChange = null
        channel.setMethodCallHandler(null)
        background.shutdown()
    }

    private fun MethodCall.text(name: String): String = requireNotNull(argument<String>(name)) { "$name is missing" }
    private fun MethodCall.long(name: String) = argument<Number>(name)?.toLong()
    private fun MethodCall.minutes(range: IntRange) =
        argument<Int>("minutes")?.also { require(it in range) { "bad minutes" } }

    private fun MethodCall.by() = text("by").also { require(it == "phone" || it == "computer") { "bad source" } }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "state" -> {
                WorkStore.tickIfDue()
                return result.success(state())
            }
            "saveModes" -> WorkStore.saveModes(requireNotNull(call.argument<List<*>>("modes")).map(::modeOf))
            "choose" -> WorkStore.choose(call.text("mode"))
            "start" -> return result.success(
                WorkStore.start(
                    call.text("mode"), taskOf(call.argument<Any>("task")), call.by(),
                    call.long("startedAt"), call.long("endsAt"), call.long("changedAt"),
                ),
            )
            "stop" -> WorkStore.stop(call.by(), call.long("changedAt"))
            "extend" -> WorkStore.extend(requireNotNull(call.minutes(1..240)))
            "moveBreak" -> WorkStore.moveBreak(call.minutes(1..60))
            "summarySeen" -> WorkStore.summarySeen()
            "apps" -> return inBackground(result, ::apps)
            "phones" -> {
                val names = call.argument<List<*>>("names").orEmpty().filterIsInstance<String>().take(500)
                return inBackground(result) { names.associateWith(::phonesOf) }
            }
            "pickContact" -> return ask(result) {
                screen().startActivityForResult(Intent(Intent.ACTION_PICK, Contacts.CONTENT_URI), PICK)
            }
            "askCalls" -> return askCalls(result)
            "askContacts" -> return ask(result) {
                screen().requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), CONTACTS)
            }
            "addTile" -> return if (Build.VERSION.SDK_INT >= 33) addTile(result) else result.success("unavailable")
            "open" -> open(call.text("screen"))
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun granted(permission: String) = context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun state(): Map<String, Any?> {
        var connected = false
        val access = hasAccess(context)
        if (Build.VERSION.SDK_INT >= 26 && access) {
            connected = WorkListener.instance != null
            // Some phones stop the service; ask for it again.
            if (!connected) NotificationListenerService.requestRebind(WorkListener.component(context))
        }
        return WorkStore.state() + mapOf(
            "supported" to isSupported(),
            "version" to Build.VERSION.SDK_INT,
            "access" to access,
            "connected" to connected,
            "returnsEarly" to (connected && Build.VERSION.SDK_INT >= 30),
            "role" to (Build.VERSION.SDK_INT >= 29 && WorkCalls.hasRole(context)),
            "contacts" to granted(Manifest.permission.READ_CONTACTS),
            "usage" to AppPauser.hasUsageAccess(context),
            "overlay" to Settings.canDrawOverlays(context),
        )
    }

    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) = background.execute {
        val done = runCatching(work)
        main.post {
            done.fold(result::success) { result.error("failed", it.javaClass.simpleName, null) }
        }
    }

    // ── apps and contacts ────────────────────────────────────────────────

    /** Apps with an icon on the home screen, TaskPulse left out. */
    private fun apps(): List<Map<String, Any?>> {
        val pm = context.packageManager
        val never = AppPauser.never(context)
        return pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
            .map { it.activityInfo.applicationInfo }.distinctBy { it.packageName }
            .filter { it.packageName != context.packageName }
            .map {
                mapOf(
                    "id" to it.packageName, "name" to pm.getApplicationLabel(it).toString(),
                    "icon" to runCatching { png(pm.getApplicationIcon(it)) }.getOrNull(),
                    "canPause" to (it.packageName !in never),
                )
            }
    }

    private fun png(icon: Drawable): ByteArray {
        val size = 96
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        icon.setBounds(0, 0, size, size)
        icon.draw(Canvas(bitmap))
        return ByteArrayOutputStream().also {
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
            bitmap.recycle()
        }.toByteArray()
    }

    /** Numbers saved under exactly this name; none without the permission. */
    private fun phonesOf(name: String) = numbers("${Phone.DISPLAY_NAME} = ?", name)

    private fun numbers(where: String, value: String): List<String> {
        if (!granted(Manifest.permission.READ_CONTACTS)) return emptyList()
        return context.contentResolver.query(Phone.CONTENT_URI, arrayOf(Phone.NUMBER), where, arrayOf(value), null)?.use {
            buildList { while (it.moveToNext()) it.getString(0)?.trim()?.take(40)?.ifEmpty { null }?.let(::add) }.distinct().take(20)
        }.orEmpty()
    }

    /** The picker gives access to the one contact the user chose. */
    private fun picked(contact: Uri): Map<String, Any?>? =
        context.contentResolver.query(contact, arrayOf(Contacts._ID, Contacts.DISPLAY_NAME), null, null, null)?.use {
            if (!it.moveToFirst()) return null
            val name = it.getString(1)?.trim()?.take(200)?.ifEmpty { null } ?: return null
            mapOf("name" to name, "phones" to numbers("${Phone.CONTACT_ID} = ?", it.getString(0)))
        }

    // ── system screens ───────────────────────────────────────────────────

    private fun ask(result: MethodChannel.Result, show: () -> Unit) {
        answer(null) // an earlier question that was left behind
        show()
        waiting = result
    }

    private fun answer(value: Any?) {
        waiting?.success(value)
        waiting = null
    }

    private fun askCalls(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 29) return result.success(false)
        val roles = context.getSystemService(RoleManager::class.java)
        if (roles?.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING) != true) return result.success(false)
        ask(result) {
            screen().startActivityForResult(roles.createRequestRoleIntent(RoleManager.ROLE_CALL_SCREENING), ROLE)
        }
    }

    /** Answers "added", "refused" or "unavailable". */
    @RequiresApi(33)
    private fun addTile(result: MethodChannel.Result) =
        context.getSystemService(StatusBarManager::class.java).requestAddTileService(
            ComponentName(context, WorkTile::class.java), "Work mode",
            Icon.createWithResource(context, R.drawable.ic_notification), context.mainExecutor,
        ) {
            result.success(
                when (it) {
                    StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED,
                    StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED,
                    -> "added"
                    StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_NOT_ADDED -> "refused"
                    else -> "unavailable"
                },
            )
        }

    private fun open(screen: String) {
        val us = Uri.fromParts("package", context.packageName, null)
        val intents = when (screen) {
            "access" -> listOfNotNull(
                if (Build.VERSION.SDK_INT >= 30) Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
                    .putExtra(Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME, WorkListener.component(context).flattenToString())
                else null,
                Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS),
            )
            "usage" -> listOf(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS, us), Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
            "overlay" -> listOf(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, us), Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION))
            "app" -> listOf(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, us))
            else -> throw IllegalArgumentException("no such screen")
        }
        // Some phones lack a screen, or keep it to themselves: try the next.
        val opened = intents.any {
            runCatching { screen().startActivity(it) }.isSuccess
        }
        if (!opened) throw ActivityNotFoundException()
    }

    fun onActivityResult(request: Int, code: Int, data: Intent?): Boolean {
        when (request) {
            PICK -> {
                val contact = data?.data
                val result = waiting ?: return true
                if (code != Activity.RESULT_OK || contact == null) return true.also { answer(null) }
                waiting = null
                inBackground(result) { picked(contact) }
            }
            ROLE -> answer(code == Activity.RESULT_OK)
            else -> return false
        }
        return true
    }

    fun onPermissionsResult(request: Int, results: IntArray): Boolean {
        if (request != CONTACTS) return false
        answer(results.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        return true
    }
}
