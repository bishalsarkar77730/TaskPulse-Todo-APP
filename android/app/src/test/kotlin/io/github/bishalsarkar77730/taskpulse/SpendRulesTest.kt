package io.github.bishalsarkar77730.taskpulse

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class SpendRulesTest {
    private val now = 1_800_000_000_000L
    private val rent = SpendItem(BILL, "1", "House rent", 12000.0, emptyList())
    private val phone = SpendItem(BILL, "2", "Jio", 299.0, listOf("2026-12"))
    private val car = SpendItem(EMI, "3", "Car loan HDFC", 8500.0, emptyList())
    private val fund = SpendItem(SAVING, "4", "Mutual fund", 5000.0, emptyList())
    private val items = listOf(phone, rent, car, fund)

    @Test fun `General needs a description, the others don't`() {
        assertTrue(needsNote("General", "  "))
        assertFalse(needsNote("General", "Gift"))
        assertFalse(needsNote("Food", ""))
    }

    @Test fun `what is still to be paid this month comes first`() {
        assertEquals(listOf(rent, phone), itemsFor(items, BILL, "2026-12"))
        assertEquals(listOf(phone, rent), itemsFor(items, BILL, "2027-01"))
        assertEquals(listOf(car), itemsFor(items, EMI, "2026-12"))
    }

    @Test fun `suggests the one that fits`() {
        assertEquals(car, suggestion(items, "HDFC LTD", 8500.0, "2026-12"))
        assertEquals(rent, suggestion(items, "RENT RAVI", 12500.0, "2026-12"))
        assertEquals(rent, suggestion(items, "Ravi Kumar", 12000.0, "2026-12"))
        assertEquals(fund, suggestion(items, null, 5000.0, "2026-12"))
    }

    @Test fun `suggests nothing unless it is clear and unpaid`() {
        assertNull(suggestion(items, "Ravi Kumar", 250.0, "2026-12"))
        assertNull(suggestion(items, "Jio", 299.0, "2026-12"))
        assertEquals(phone, suggestion(items, "Jio", 299.0, "2027-01"))
        val two = listOf(rent, rent.copy(id = "9", name = "Shop rent", amount = 9000.0))
        assertNull(suggestion(two, "Rent", 100.0, "2026-12"))
        assertEquals(two[1], suggestion(two, "Rent", 9000.0, "2026-12"))
        assertNull(suggestion(listOf(rent, fund.copy(amount = 12000.0)), "Ravi", 12000.0, "2026-12"))
        assertNull(suggestion(items, null, null, "2026-12"))
        assertNull(suggestion(listOf(rent.copy(name = "A 99")), "99", 1.0, "2026-12"))
    }

    @Test fun `amounts as people type them`() {
        assertEquals(250.0, amountOf("250")!!, 0.0)
        assertEquals(1250.5, amountOf("1,250.50")!!, 0.0)
        assertEquals(12.5, amountOf("12,5")!!, 0.0)
        assertEquals(0.5, amountOf(".5")!!, 0.0)
        assertEquals(100000.0, amountOf("1,00,000")!!, 0.0)
        for (bad in listOf("", "0", "0.00", ".", "-5", "1.2.3", "0.001", "99999999999999")) assertNull(bad, amountOf(bad))
    }

    @Test fun `amounts as the app writes them`() {
        assertEquals("₹250", moneyText("₹", 250.0))
        assertEquals("AED 1,250.50", moneyText("AED ", 1250.5))
    }

    @Test fun `stored and read back`() {
        val form = SpendForm("u", "₹", listOf("SBI", "Cash"), "SBI", listOf("General", "Food"), "Food", items)
        assertEquals(form, spendFormOf(form.toMap()))
        val food = SpendOp("a", "u", now, 250.0, "Food", "SBI", "Lunch")
        val bill = SpendOp("b", "u", now, 12000.0, "", "SBI", "House rent", BILL, "1")
        for (op in listOf(food, bill)) assertEquals(op, spendOpOf(op.toMap()))
        assertEquals(listOf(food), withoutTaken(listOf(bill, food), listOf(bill)))
        for (payment in listOf(Payment("a", "u", now, null), Payment("a", "u", now, 2.5, "Ravi", listOf("x|1"), true))) {
            assertEquals(payment, paymentOf(payment.toMap()))
        }
        assertThrows(IllegalArgumentException::class.java) { spendFormOf(form.copy(accounts = emptyList()).toMap()) }
        assertThrows(IllegalArgumentException::class.java) { spendOpOf(mapOf("id" to "a")) }
    }
}

class SpendPinsTest {
    @Test fun `pinned choices come first in the order they were pinned`() {
        val options = listOf("HDFC card", "SBI", "Cash", "Paytm wallet")
        assertEquals(listOf("Cash", "SBI", "HDFC card", "Paytm wallet"), pinnedFirst(options, listOf("Cash", "SBI"), { it }))
    }

    @Test fun `pins that no longer exist are ignored and nothing is lost`() {
        val options = listOf("Food", "Travel", "Bills")
        assertEquals(listOf("Bills", "Food", "Travel"), pinnedFirst(options, listOf("Gone", "Bills"), { it }))
        assertEquals(options, pinnedFirst(options, emptyList(), { it }))
    }

    @Test fun `items are pinned by their id, not their name`() {
        val rent = SpendItem(BILL, "1", "House rent", 12000.0, emptyList())
        val phone = SpendItem(BILL, "2", "Jio", 299.0, emptyList())
        assertEquals(listOf(phone, rent), pinnedFirst(listOf(rent, phone), listOf("2"), { it.id }))
    }

    @Test fun `a long press pins, a second one unpins, and only the newest pins are kept`() {
        assertEquals(listOf("SBI"), togglePin(emptyList(), "SBI"))
        assertEquals(emptyList<String>(), togglePin(listOf("SBI"), "SBI"))
        val many = (1..PINS_MOST).map { "a$it" }
        val next = togglePin(many, "new")
        assertEquals(PINS_MOST, next.size)
        assertEquals("new", next.last())
        assertFalse("a1" in next)
    }
}
