package io.github.bishalsarkar77730.taskpulse

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId

class WidgetRulesTest {
    private val kolkata = ZoneId.of("Asia/Kolkata")
    private val newYork = ZoneId.of("America/New_York")
    private fun at(time: String, zone: ZoneId = kolkata) = LocalDateTime.parse(time).atZone(zone).toInstant().toEpochMilli()

    private val call = WidgetTask("a", "Call Ravi", "3:30 PM", false, subtasks = 2, subtasksDone = 1)
    private val water = WidgetTask("b", "Water the plants", null, true)
    private val snapshot = Snapshot(mapOf("2026-12-16" to listOf(call, water), "2026-12-17" to emptyList()))
    private val now = at("2026-12-16T15:00")

    private fun view(at: Long = now, ticks: List<Tick> = emptyList(), zone: ZoneId = kolkata, of: Snapshot? = snapshot) =
        todayView(of, ticks, at, zone)

    // ── the day ──────────────────────────────────────────────────────────

    @Test fun `counts subtasks as the app does`() = assertEquals(2 to 4, view().let { it.done to it.total })

    @Test fun `follows the clock past midnight`() {
        assertEquals(Today.TASKS, view(at("2026-12-16T23:59")).kind)
        assertEquals(Today.EMPTY, view(at("2026-12-17T00:00")).kind)
        assertEquals(Today.OUTDATED, view(at("2026-12-18T00:00")).kind)
        assertEquals(Today.SIGNED_OUT, view(of = null).kind)
    }

    @Test fun `follows the time zone`() {
        val early = at("2026-12-17T02:00")
        assertEquals("2026-12-17", view(early).date)
        assertEquals("2026-12-16", view(early, zone = newYork).date)
    }

    @Test fun `the next day starts at midnight, also when clocks change`() {
        assertEquals(at("2026-12-17T00:00"), nextDay(now, kolkata))
        assertEquals(at("2026-11-02T00:00", newYork), nextDay(at("2026-11-01T00:30", newYork), newYork))
    }

    // ── ticks ────────────────────────────────────────────────────────────

    private val tick = Tick("2026-12-16", "a", true, now)

    @Test fun `a tick shows at once, with the subtasks`() {
        val ticked = view(ticks = listOf(tick))
        assertEquals(4, ticked.done)
        assertTrue(ticked.tasks.first().done)
        val unticked = view(ticks = listOf(Tick("2026-12-16", "b", false, now)))
        assertEquals(1, unticked.done)
    }

    @Test fun `a tick belongs to its day`() =
        assertEquals(2, view(ticks = listOf(tick.copy(date = "2026-12-15"))).done)

    @Test fun `the last tap counts`() {
        val again = tick.copy(done = false, at = now + 500)
        assertEquals(listOf(again), addTick(listOf(tick), again))
        assertEquals(2, addTick(listOf(tick), tick.copy(id = "b")).size)
    }

    @Test fun `a tick made while the app took over another stays`() {
        val again = tick.copy(done = false, at = now + 500)
        assertEquals(emptyList<Tick>(), withoutTaken(listOf(tick), listOf(tick)))
        assertEquals(listOf(again), withoutTaken(listOf(again), listOf(tick)))
    }

    @Test fun `stored and read back`() {
        assertEquals(snapshot, snapshotOf(snapshot.toMap()))
        assertEquals(tick, tickOf(tick.toMap()))
        assertThrows(IllegalArgumentException::class.java) { snapshotOf(mapOf("tomorrow" to emptyList<Any>())) }
        assertThrows(IllegalArgumentException::class.java) { snapshotOf("text") }
        assertThrows(IllegalArgumentException::class.java) { tickOf(mapOf("date" to "2026-12-16", "id" to "a")) }
    }

    // ── the engine ───────────────────────────────────────────────────────

    private val use = EngineUse()

    @Test fun `started once, closed after the last one left`() {
        assertTrue(use.join("worker"))
        assertFalse(use.join("app"))
        assertEquals(EngineUse.Next.KEEP, use.leave("worker"))
        assertEquals(EngineUse.Next.CLOSE, use.leave("app"))
        assertEquals(EngineUse.Next.DESTROY, use.closed())
        assertTrue(use.join("app"))
    }

    @Test fun `swiping the app away doesn't stop background work`() {
        use.join("app")
        use.join("worker")
        assertEquals(EngineUse.Next.KEEP, use.leave("app"))
        assertTrue(use.running)
    }

    @Test fun `opened while closing, it is kept`() {
        use.join("worker")
        use.leave("worker")
        assertFalse(use.join("app"))
        assertEquals(EngineUse.Next.KEEP, use.closed())
        assertEquals(EngineUse.Next.CLOSE, use.leave("app"))
        assertEquals(EngineUse.Next.DESTROY, use.closed())
    }

    @Test fun `used shortly while closing, the store is closed again first`() {
        use.join("worker")
        use.leave("worker")
        use.join("other")
        assertEquals(EngineUse.Next.KEEP, use.leave("other"))
        assertEquals(EngineUse.Next.CLOSE, use.closed())
        assertEquals(EngineUse.Next.DESTROY, use.closed())
    }

    @Test fun `leaving twice, or a late answer, changes nothing`() {
        use.join("app")
        use.leave("app")
        assertEquals(EngineUse.Next.KEEP, use.leave("app"))
        use.closed()
        assertEquals(EngineUse.Next.KEEP, use.closed())
    }

    // ── afterwards ───────────────────────────────────────────────────────

    @Test fun `what follows a run`() {
        assertEquals(After.DONE, afterRun(Reason.TICK, answered = true, waiting = false, attempt = 0))
        assertEquals(After.SYNC_LATER, afterRun(Reason.TICK, answered = true, waiting = true, attempt = 0))
        assertEquals(After.SYNC_LATER, afterRun(Reason.REFRESH, answered = true, waiting = true, attempt = 0))
        assertEquals(After.RETRY, afterRun(Reason.TICK, answered = false, waiting = false, attempt = 0))
        assertEquals(After.DONE, afterRun(Reason.TICK, answered = false, waiting = false, attempt = 3))
        assertEquals(After.DONE, afterRun(Reason.CHECK, answered = false, waiting = true, attempt = 0))
        assertEquals(After.RETRY, afterRun(Reason.LATER, answered = true, waiting = true, attempt = 0))
        assertEquals(After.DONE, afterRun(Reason.LATER, answered = true, waiting = true, attempt = 5))
    }
}
