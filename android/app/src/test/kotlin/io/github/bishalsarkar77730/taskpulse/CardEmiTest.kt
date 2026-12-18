package io.github.bishalsarkar77730.taskpulse

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CardEmiTest {
    @Test fun `no-cost EMI splits the price evenly`() {
        assertEquals(EmiPlan(2000.0, 24000.0, 0.0), emiPlan(24000.0, 12, 0.0))
        assertEquals("₹2,000 × 12 months · total ₹24,000 (no interest)", emiLine("₹", emiPlan(24000.0, 12, 0.0), 12))
    }

    @Test fun `EMI with interest follows the bank formula`() {
        val plan = emiPlan(24000.0, 12, 13.0)
        assertEquals(2143.61, plan.monthly, 0.0)
        assertEquals(25723.32, plan.total, 0.0)
        assertEquals(1723.32, plan.interest, 0.001)
        assertEquals("₹2,143.61 × 12 months · total ₹25,723.32 (₹1,723.32 interest)", emiLine("₹", plan, 12))
    }

    @Test fun `tenure, rate and fee are checked`() {
        assertEquals(EMI_TENURES, listOf(3, 6, 9, 12, 18, 24))
        assertEquals(36, monthsOf(" 36 "))
        assertNull(monthsOf("0"))
        assertNull(monthsOf("61"))
        assertEquals(0.0, rateOf("")!!, 0.0)
        assertEquals(13.5, rateOf("13,5")!!, 0.0)
        assertNull(rateOf("101"))
        assertNull(rateOf("abc"))
        assertEquals(0.0, feeOf("")!!, 0.0)
        assertEquals(0.0, feeOf("0")!!, 0.0)
        assertEquals(199.0, feeOf("199")!!, 0.0)
        assertNull(feeOf("-5"))
    }

    @Test fun `the form says which accounts are cards`() {
        val form = spendFormOf(
            mapOf(
                "user" to "u", "symbol" to "₹", "accounts" to listOf("Cash", "HDFC card"), "account" to "Cash",
                "categories" to listOf("Food"), "category" to "Food", "items" to emptyList<Any>(), "cards" to listOf("HDFC card"),
            ),
        )
        assertEquals(listOf("HDFC card"), form.cards)
        assertEquals(form, spendFormOf(form.toMap()))
        assertEquals(emptyList<String>(), spendFormOf(form.toMap() - "cards").cards)
    }

    @Test fun `the EMI choice comes back with the payment`() {
        val op = SpendOp("p1", "u", 5L, 24000.0, "Shopping", "HDFC card", "Phone", emiMonths = 12, emiRate = 13.0, emiFee = 199.0)
        val map = op.toMap()
        assertEquals(12, map["emi_months"])
        assertEquals(13.0, map["emi_rate"])
        assertEquals(199.0, map["emi_fee"])
        assertEquals(op, spendOpOf(map))
        val full = spendOpOf(map - "emi_months" - "emi_rate" - "emi_fee")
        assertEquals(0, full.emiMonths)
        assertEquals(0.0, full.emiRate, 0.0)
        assertEquals(0.0, full.emiFee, 0.0)
    }
}
