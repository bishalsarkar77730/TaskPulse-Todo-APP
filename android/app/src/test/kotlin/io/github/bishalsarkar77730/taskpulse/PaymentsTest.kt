package io.github.bishalsarkar77730.taskpulse

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PaymentsTest {
    private val now = 1_800_000_000_000L
    private val gpay = "com.google.android.apps.nbu.paisa.user"
    private val phonePe = "com.phonepe.app"
    private val sms = "com.google.android.apps.messaging"
    private val pin = "org.npci.upi.security.pinactivitycomponent.GetCredential"
    private val second = 1000L
    private var ids = 0

    private fun payments() = Payments().apply {
        user = "u"
        set(true, setOf(gpay, phonePe), now - 60 * MINUTE)
    }

    private fun Payments.heard(app: String, amount: Double, at: Long = now, stamp: String = "k", payee: String? = null) =
        hear(Heard(app, stamp, at, amount, payee), at, "p${ids++}")

    private fun Payments.visit(withPin: Boolean, at: Long = now): Long {
        opened(gpay, "Main", at)
        if (withPin) opened(gpay, pin, at + 10 * second)
        opened(gpay, "Main", at + 20 * second)
        opened("launcher", null, at + 30 * second)
        return at + 30 * second
    }

    @Test fun `the form comes a moment later, and stays until it is filled in`() {
        val p = payments()
        assertTrue(p.heard(gpay, 250.0, payee = "Ravi"))
        assertFalse(p.isDue(now + second))
        assertTrue(p.isDue(now + SETTLE))
        p.later()
        assertFalse(p.isDue(now + 60 * MINUTE))
        p.unlocked(now + 61 * MINUTE)
        assertTrue(p.isDue(now + 61 * MINUTE))
        p.later()
        p.opened("launcher", null, now + 62 * MINUTE)
        assertFalse(p.isDue(now + 62 * MINUTE))
        p.opened(gpay, "Main", now + 63 * MINUTE)
        assertTrue(p.isDue(now + 63 * MINUTE))
        p.noted(p.next!!.id, 250.0)
        assertNull(p.next)
        assertFalse(p.isDue(now + 64 * MINUTE))
    }

    @Test fun `the app, the bank's message and the bank's app are one payment`() {
        val p = payments()
        p.heard(gpay, 250.0)
        p.heard(sms, 250.0, now + 20 * second, payee = "RAVI")
        p.heard("bank", 250.0, now + 3 * MINUTE)
        assertEquals(1, p.open.size)
        assertEquals("RAVI", p.next?.payee)
    }

    @Test fun `also when it was written down before the bank's message came`() {
        val p = payments()
        p.heard(gpay, 250.0)
        p.noted(p.next!!.id, 300.0)
        p.heard(sms, 250.0, now + 5 * MINUTE)
        assertNull(p.next)
    }

    @Test fun `an updated notification is the same payment, another message another`() {
        val p = payments()
        assertTrue(p.heard(gpay, 250.0))
        assertFalse(p.heard(gpay, 250.0, now + 5 * second))
        p.heard(sms, 10.0, stamp = "1")
        p.heard(sms, 10.0, now + MINUTE, stamp = "2")
        assertEquals(listOf(250.0, 10.0, 10.0), p.open.map { it.amount })
        assertEquals(250.0, p.next?.amount)
    }

    @Test fun `the same amount much later is another payment`() {
        val p = payments()
        p.heard(gpay, 250.0)
        p.heard(sms, 250.0, now + TOGETHER + second)
        assertEquals(2, p.open.size)
    }

    @Test fun `after a restart only what is new and recent`() {
        val p = payments()
        p.hear(Heard(gpay, "k", now - RECENT - 1, 250.0, null), now, "a")
        assertNull(p.next)
        p.hear(Heard(gpay, "k", now - MINUTE, 250.0, null), now, "a")
        p.noted("a", 250.0)
        p.hear(Heard(gpay, "k", now - MINUTE, 250.0, null), now + MINUTE, "b")
        assertNull(p.next)
    }

    @Test fun `not a payment, so the bank's message about it doesn't ask again`() {
        val p = payments()
        p.heard(gpay, 250.0)
        p.dismiss(p.next!!.id)
        p.heard(sms, 250.0, now + MINUTE)
        assertNull(p.next)
    }

    @Test fun `opening an app without entering a PIN asks nothing`() {
        val p = payments()
        val left = p.visit(false)
        assertFalse(p.asks(left + 60 * MINUTE, "a"))
        assertNull(p.next)
    }

    @Test fun `a PIN and no word of a payment leads to a quiet question, once, and never to the form`() {
        val p = payments()
        val left = p.visit(true)
        assertFalse(p.asks(left + HEARD_BY - 1, "a"))
        assertTrue(p.asks(left + HEARD_BY, "a"))
        assertFalse(p.isDue(left + HEARD_BY))
        p.unlocked(left + HEARD_BY)
        p.opened(gpay, "Main", left + HEARD_BY + second)
        p.opened("launcher", null, left + HEARD_BY + 2 * second)
        assertFalse(p.isDue(left + HEARD_BY + MINUTE))
        assertNotNull(p.next)
        assertNull(p.next?.amount)
        assertFalse(p.asks(left + 2 * HEARD_BY, "b"))
        p.dismiss("a")
        assertNull(p.next)
        assertFalse(p.asks(left + 3 * HEARD_BY, "c"))
    }

    @Test fun `also when another app opened the payment app right at the PIN page`() {
        val p = payments()
        p.opened("com.android.contacts", "Contact", now)
        p.opened(phonePe, pin, now + second)
        p.opened("com.android.contacts", "Contact", now + 20 * second)
        assertTrue(p.asks(now + 20 * second + HEARD_BY, "a"))
    }

    @Test fun `never while still in a payment app`() {
        val p = payments()
        p.opened(gpay, pin, now)
        assertFalse(p.asks(now + 60 * MINUTE, "a"))
        p.opened("launcher", null, now + 60 * MINUTE)
        p.opened(phonePe, "Main", now + 60 * MINUTE + 5 * second)
        assertFalse(p.asks(now + 61 * MINUTE, "a"))
    }

    @Test fun `no question if the payment was heard of, even before the PIN page was noticed`() {
        val p = payments()
        p.heard(gpay, 250.0, now + 12 * second)
        p.noted(p.next!!.id, 250.0)
        assertFalse(p.asks(p.visit(true) + HEARD_BY, "a"))
    }

    @Test fun `a message that comes late fills in the open question`() {
        val p = payments()
        p.asks(p.visit(true) + HEARD_BY, "a")
        p.heard(sms, 250.0, now + 2 * MINUTE, payee = "Ravi")
        assertEquals(1, p.open.size)
        assertEquals("a", p.next?.id)
        assertEquals(250.0, p.next?.amount)
        assertTrue(p.isDue(now + 2 * MINUTE + SETTLE))
    }

    @Test fun `a payment goes before a question, and an ignored question ends`() {
        val p = payments()
        val left = p.visit(true)
        p.asks(left + HEARD_BY, "a")
        p.hear(Heard(sms, "x", left + 12 * MINUTE, 40.0, null), left + 12 * MINUTE, "b")
        assertEquals("b", p.next?.id)
        p.noted("b", 40.0)
        assertEquals("a", p.next?.id)
        p.unlocked(left + 40 * MINUTE)
        assertNull(p.next)
    }

    @Test fun `already noted by hand with the same amount, it isn't asked twice`() {
        val p = payments()
        p.asks(p.visit(true) + HEARD_BY, "a")
        p.noted("a", 250.0)
        p.heard(sms, 250.0, now + 2 * MINUTE)
        assertNull(p.next)
        p.heard(sms, 99.0, now + 3 * MINUTE, stamp = "other")
        assertEquals(99.0, p.next?.amount)
    }

    @Test fun `said no, but it was a payment after all`() {
        val p = payments()
        p.asks(p.visit(true) + HEARD_BY, "a")
        p.dismiss("a")
        p.heard(sms, 250.0, now + 2 * MINUTE)
        assertEquals(250.0, p.next?.amount)
    }

    @Test fun `the PIN page, whatever app it is in`() {
        assertTrue(isPinPage(pin))
        assertFalse(isPinPage("com.phonepe.app.ui.activity.Navigator_MainActivity"))
        assertFalse(isPinPage(null))
    }

    @Test fun `off until switched on`() {
        val p = Payments().apply { user = "u" }
        assertFalse(p.isActive)
        assertFalse(p.heard(gpay, 250.0))
    }

    @Test fun `switching it off ends everything, and nothing comes back`() {
        val p = payments()
        p.heard(gpay, 250.0)
        val left = p.visit(true, now + MINUTE)
        p.set(false, p.apps, left)
        assertFalse(p.isActive)
        assertNull(p.next)
        assertFalse(p.isDue(left + MINUTE))
        assertFalse(p.heard(gpay, 99.0, left + second))
        assertFalse(p.asks(left + HEARD_BY, "a"))

        p.set(true, p.apps, left + MINUTE)
        assertNull(p.next)
        p.unlocked(left + MINUTE)
        assertFalse(p.isDue(left + MINUTE))
        assertFalse(p.asks(left + 2 * MINUTE, "a"))
        assertFalse(p.hear(Heard(gpay, "k", now, 250.0, null), left + 2 * MINUTE, "b"))
        assertFalse(p.hear(Heard(gpay, "l", left + second, 99.0, null), left + 2 * MINUTE, "c"))
        assertTrue(p.heard(gpay, 40.0, left + 2 * MINUTE))
    }

    @Test fun `choosing other apps keeps what is open`() {
        val p = payments()
        p.heard(gpay, 250.0)
        p.set(true, setOf(phonePe), now)
        assertEquals(1, p.open.size)
        p.set(true, emptySet(), now)
        assertFalse(p.isActive)
    }

    @Test fun `signed out nothing is asked, and the next one doesn't see it`() {
        val p = payments()
        p.heard(gpay, 250.0)
        p.user = null
        assertNull(p.next)
        p.user = "other"
        assertNull(p.next)
        p.user = "u"
        assertEquals(250.0, p.next?.amount)
    }
}
