package io.github.bishalsarkar77730.taskpulse

import android.content.Context
import android.os.Build
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume

class SyncWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    companion object {
        private const val REASON = "reason"
        private const val TOGETHER = 2000L
        private const val LIMIT = 60_000L

        private val online = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()

        fun afterTick(context: Context) = now(context, Reason.TICK, ExistingWorkPolicy.APPEND_OR_REPLACE)

        fun refresh(context: Context) {
            WidgetStore.refreshing = true
            TodayWidget.refresh(context)
            now(context, Reason.REFRESH, ExistingWorkPolicy.REPLACE)
        }

        private fun now(context: Context, reason: Reason, policy: ExistingWorkPolicy) {
            val request = OneTimeWorkRequestBuilder<SyncWorker>().setInputData(workDataOf(REASON to reason.name))
            if (Build.VERSION.SDK_INT >= 31) request.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
            WorkManager.getInstance(context).enqueueUniqueWork("sync_${reason.name}", policy, request.build())
        }

        private fun later(context: Context) {
            val request = OneTimeWorkRequestBuilder<SyncWorker>().setConstraints(online)
                .setInputData(workDataOf(REASON to Reason.LATER.name)).build()
            WorkManager.getInstance(context).enqueueUniqueWork("sync_LATER", ExistingWorkPolicy.REPLACE, request)
        }

        fun checkRegularly(context: Context, on: Boolean) {
            val manager = WorkManager.getInstance(context)
            if (!on) {
                manager.cancelUniqueWork("sync_CHECK")
                return
            }
            val request = PeriodicWorkRequestBuilder<SyncWorker>(15, TimeUnit.MINUTES).setConstraints(online)
                .setInputData(workDataOf(REASON to Reason.CHECK.name)).build()
            manager.enqueueUniquePeriodicWork("sync_CHECK", ExistingPeriodicWorkPolicy.KEEP, request)
        }
    }

    override suspend fun doWork(): Result = withContext(Dispatchers.Main) {
        val context = applicationContext
        val reason = Reason.valueOf(inputData.getString(REASON) ?: Reason.CHECK.name)
        if (reason == Reason.TICK) {
            delay((WidgetStore.lastTick + TOGETHER - System.currentTimeMillis()).coerceIn(0, TOGETHER))
            SpendStore.init(context)
            if (WidgetStore.ticks(context).isEmpty() && SpendStore.ops.isEmpty()) return@withContext Result.success()
        }
        val user = Any()
        val answer = try {
            EngineHost.join(context, user, background = true)
            withTimeoutOrNull(LIMIT) { run(reason) }
        } finally {
            EngineHost.leave(user)
            if (reason == Reason.REFRESH) WidgetStore.refreshing = false
            TodayWidget.refresh(context)
        }
        val waiting = answer?.get("waiting") == true
        if (answer != null) WidgetStore.setNotSynced(context, waiting)
        TodayWidget.refresh(context)
        when (afterRun(reason, answer != null, waiting, runAttemptCount)) {
            After.RETRY -> Result.retry()
            After.SYNC_LATER -> Result.success().also { later(context) }
            After.DONE -> Result.success()
        }
    }

    private suspend fun run(reason: Reason): Map<*, *>? = suspendCancellableCoroutine { waiting ->
        EngineHost.call("run", reason == Reason.REFRESH) { if (waiting.isActive) waiting.resume(it as? Map<*, *>) }
    }
}
