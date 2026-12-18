package io.github.bishalsarkar77730.taskpulse

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class SmsChannel(private val context: Context, messenger: BinaryMessenger) {
    companion object {
        private const val ASK = 7311
        private const val MOST = 400
        private val money = Regex("""₹|\brs\.?|\binr\b|\brupees\b|debited\s+by""", RegexOption.IGNORE_CASE)
    }

    private val channel = MethodChannel(messenger, "taskpulse/sms")
    private val background = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var waiting: MethodChannel.Result? = null

    var activity: Activity? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "allowed" -> result.success(allowed())
                "ask" -> ask(result)
                "read" -> {
                    val since = (call.argument<Number>("since") ?: 0).toLong()
                    if (!allowed()) return@setMethodCallHandler result.success(emptyList<Any>())
                    background.execute {
                        val messages = runCatching { read(since) }.getOrDefault(emptyList())
                        main.post { result.success(messages) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        background.shutdown()
        waiting?.success(false)
        waiting = null
    }

    private fun allowed() = context.checkSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED

    private fun ask(result: MethodChannel.Result) {
        if (allowed()) return result.success(true)
        val screen = activity ?: return result.success(false)
        waiting?.success(false)
        waiting = result
        screen.requestPermissions(arrayOf(Manifest.permission.READ_SMS), ASK)
    }

    fun onPermissionsResult(request: Int, results: IntArray): Boolean {
        if (request != ASK) return false
        waiting?.success(results.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        waiting = null
        return true
    }

    private fun read(since: Long): List<Map<String, Any?>> {
        val found = mutableListOf<Map<String, Any?>>()
        context.contentResolver.query(
            Uri.parse("content://sms/inbox"),
            arrayOf("_id", "address", "body", "date"),
            "date >= ?",
            arrayOf(since.toString()),
            "date DESC",
        )?.use { rows ->
            val id = rows.getColumnIndexOrThrow("_id")
            val address = rows.getColumnIndexOrThrow("address")
            val body = rows.getColumnIndexOrThrow("body")
            val date = rows.getColumnIndexOrThrow("date")
            while (rows.moveToNext() && found.size < MOST) {
                val text = rows.getString(body) ?: continue
                if (text.length > 1000 || !money.containsMatchIn(text)) continue
                found += mapOf(
                    "id" to rows.getLong(id).toString(),
                    "address" to rows.getString(address),
                    "body" to text,
                    "date" to rows.getLong(date),
                )
            }
        }
        return found
    }
}
