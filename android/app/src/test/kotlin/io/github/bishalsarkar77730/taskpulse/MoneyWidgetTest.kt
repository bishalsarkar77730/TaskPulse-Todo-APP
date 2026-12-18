package io.github.bishalsarkar77730.taskpulse

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MoneyWidgetTest {
    private val snapshot = moneySnapshotOf(
        mapOf("date" to "2026-12-18", "month" to "2026-12", "today" to 500.5, "spent" to 2000.5, "budget" to 4000, "symbol" to "₹"),
    )

    @Test
    fun linesMatchThePhoneApp() {
        assertEquals(MoneyView("Spent today ₹500.50", "₹1,999.50 left this month", 50), moneyView(snapshot, "2026-12-18"))
        val over = snapshot!!.copy(budget = 1500.0)
        assertEquals(MoneyView("Spent today ₹500.50", "₹500.50 over budget", 100), moneyView(over, "2026-12-18"))
        val none = snapshot.copy(budget = null)
        assertEquals(MoneyView("Spent today ₹500.50", "₹2,000.50 spent this month", null), moneyView(none, "2026-12-18"))
    }

    @Test
    fun aNewDayOrMonthStartsAtZero() {
        assertEquals(MoneyView("Spent today ₹0", "₹1,999.50 left this month", 50), moneyView(snapshot, "2026-12-19"))
        assertEquals(MoneyView("Spent today ₹0", "₹4,000 left this month", 0), moneyView(snapshot, "2027-01-01"))
    }

    @Test
    fun signedOutOrBrokenData() {
        assertEquals(false, moneyView(null, "2026-12-18").signedIn)
        assertNull(moneySnapshotOf(mapOf("today" to 1)))
        assertNull(moneySnapshotOf(null))
        assertNull(moneySnapshotOf(mapOf("date" to "2026-12-18", "month" to "2026-12", "budget" to 0))!!.budget)
    }
}
