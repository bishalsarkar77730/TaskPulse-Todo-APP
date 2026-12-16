package io.github.bishalsarkar77730.taskpulse

import android.Manifest
import android.app.role.RoleManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.telecom.Call
import android.telecom.CallScreeningService
import android.telephony.PhoneNumberUtils
import android.telephony.TelephonyManager
import androidx.annotation.RequiresApi

/**
 * Silences phone calls of people who weren't chosen. The call isn't rejected:
 * it keeps arriving without a sound and shows up as missed. Android asks this
 * service about saved contacts only if the app may read contacts.
 */
@RequiresApi(29)
class WorkCalls : CallScreeningService() {
    companion object {
        private val callers = Callers()

        fun hasRole(context: Context) =
            context.getSystemService(RoleManager::class.java)?.isRoleHeld(RoleManager.ROLE_CALL_SCREENING) == true
    }

    override fun onScreenCall(details: Call.Details) {
        WorkStore.init(this)
        val response = CallResponse.Builder()
        if (details.callDirection == Call.Details.DIRECTION_INCOMING) {
            response.setSilenceCall(isUnwanted(details.handle?.schemeSpecificPart))
        }
        respondToCall(details, response.build())
    }

    private fun isUnwanted(number: String?): Boolean {
        val phone = getSystemService(TelephonyManager::class.java)
        val country = phone?.networkCountryIso?.ifEmpty { phone.simCountryIso }.orEmpty().uppercase()
        val same = { a: String, b: String ->
            @Suppress("DEPRECATION")
            if (Build.VERSION.SDK_INT >= 31) PhoneNumberUtils.areSamePhoneNumber(a, b, country)
            else PhoneNumberUtils.compare(a, b)
        }
        val emergency = !number.isNullOrEmpty() && try {
            phone?.isEmergencyNumber(number) == true
        } catch (_: RuntimeException) { // telephony isn't ready
            @Suppress("DEPRECATION")
            PhoneNumberUtils.isEmergencyNumber(number)
        }
        val now = System.currentTimeMillis()
        val before = callers.rangBefore(number, now, same)
        return shouldSilenceCall(WorkStore.rules, now, WorkStore.zone, number, emergency, before, same)
    }
}
