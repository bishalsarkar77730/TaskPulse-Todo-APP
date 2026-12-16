package io.github.bishalsarkar77730.taskpulse

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId

private const val CHAT = "com.chat"
private const val MAIL = "com.mail"
private val kolkata = ZoneId.of("Asia/Kolkata")
private val berlin = ZoneId.of("Europe/Berlin")

/** 2026-12-16 is a Wednesday. */
private fun at(time: String, zone: ZoneId = kolkata) =
    LocalDateTime.parse(if ('T' in time) time else "2026-12-16T$time").atZone(zone).toInstant().toEpochMilli()

private fun minutes(h: Int, m: Int = 0) = h * 60 + m
private val everyDay = (0..6).toSet()

class WorkRulesTest {
    private val work = Mode("work", "Work", apps = setOf(CHAT), people = listOf(Person("Asha Roy", listOf("+91 98300 12345"))))
    private val session = Session("work", at("14:30"), at("15:30"))
    private val on = Rules(listOf(work), session)
    private val now = at("15:00")

    private fun held(notice: Notice, rules: Rules = on, t: Long = now) = holdUntil(rules, t, kolkata, notice)
    private fun from(sender: String?, group: Boolean = false, title: String? = null, text: String? = null) =
        Notice(CHAT, group = group, title = title, messages = listOf(Message(sender, text)))

    private fun with(change: Mode.() -> Mode) = on.copy(modes = listOf(work.change()))

    // ── which apps and when ──────────────────────────────────────────────

    @Test fun `holds selected apps until the end, others not`() {
        assertEquals(at("15:30"), held(from("Ravi")))
        assertNull(held(Notice(MAIL, title = "Ravi")))
    }

    @Test fun `holds nothing before, after or without a session`() {
        assertNull(held(from("Ravi"), t = at("14:29")))
        assertNull(held(from("Ravi"), t = at("15:30")))
        assertNull(held(from("Ravi"), on.copy(session = null)))
        assertNull(held(from("Ravi"), on.copy(session = session.copy(modeId = "gone"))))
    }

    @Test fun `never holds ongoing ones, alarms and calls`() {
        assertNull(held(Notice(CHAT, ongoing = true)))
        assertNull(held(Notice(CHAT, alarm = true)))
        assertNull(held(Notice(CHAT, call = true)))
    }

    // ── people ───────────────────────────────────────────────────────────

    @Test fun `lets chosen people through`() {
        assertNull(held(from("Asha Roy")))
        assertNull(held(from("  asha\u00A0 ROY \uD83C\uDF38")))
        assertNotNull(held(from("Asha")))
        assertNotNull(held(from("~Asha Roy"))) // a stranger who calls themselves that
    }

    @Test fun `without messages the title counts`() {
        assertNull(held(Notice(CHAT, title = "Asha Roy (3 messages)")))
        assertNull(held(Notice(CHAT, title = "Family: Asha Roy")))
        assertNotNull(held(Notice(CHAT, title = "Ravi")))
    }

    @Test fun `in a group only the sender counts`() {
        assertNull(held(from("Asha Roy", group = true, title = "Family")))
        assertNotNull(held(from("Ravi", group = true, title = "Asha Roy")))
        assertNotNull(held(from("Ravi", group = true, title = "Asha Roy: Ravi")))
    }

    @Test fun `any new message of a chosen person counts`() {
        val messages = listOf(Message("Asha Roy"), Message("Ravi"))
        assertNull(held(Notice(CHAT, group = true, messages = messages)))
    }

    @Test fun `compares names in any script`() {
        assertEquals(plainName("José"), plainName("JOSE\u0301"))
        assertEquals("আশা", plainName("\u2068আশা\u2069 \u2764\uFE0F"))
        assertEquals("हिन्दी", plainName("हिन्दी"))
        assertEquals("asha (2nd floor)", titleNames("Asha (2nd floor)").single())
        assertTrue("asha" in titleNames("Asha (12)"))
        assertEquals("\uD83C\uDF38", plainName("\uD83C\uDF38")) // nothing else to compare
        assertFalse(plainName("\uD83C\uDF38") == plainName("\uD83C\uDF3A"))
    }

    // ── urgent ───────────────────────────────────────────────────────────

    @Test fun `urgent words match whole words only`() {
        val urgent = with { copy(urgentWords = listOf("Urgent", "call me", "জরুরি")) }
        assertNull(held(from("Ravi", text = "This is URGENT!"), urgent))
        assertNull(held(from("Ravi", text = "please call  me, now"), urgent))
        assertNull(held(from("Ravi", text = "খুব জরুরি।"), urgent))
        assertNull(held(Notice(CHAT, text = "urgent: build failed"), urgent))
        assertNotNull(held(from("Ravi", text = "not urgently"), urgent))
        assertNotNull(held(from("Ravi", text = "recall me"), urgent))
        assertNotNull(held(from("Ravi", text = "urgent")))
        assertFalse(hasWord("anything", listOf("!", "\uD83D\uDD25")))
    }

    @Test fun `the third message within five minutes is repeated`() {
        val repeats = Repeats()
        assertFalse(repeats.add("ravi", listOf(now)))
        assertFalse(repeats.add("ravi", listOf(now, now + MINUTE))) // the first one again
        assertFalse(repeats.add("mina", listOf(now + MINUTE)))
        assertTrue(repeats.add("ravi", listOf(now + 4 * MINUTE)))
        assertFalse(repeats.add("ravi", listOf(now + 30 * MINUTE)))
        assertFalse(repeats.add("nobody", emptyList()))

        val notice = from("Ravi").copy(repeated = true)
        assertNotNull(held(notice))
        assertNull(held(notice, with { copy(repeated = true) }))
    }

    // ── calls ────────────────────────────────────────────────────────────

    private val same = { a: String, b: String -> a.filter(Char::isDigit).takeLast(10) == b.filter(Char::isDigit).takeLast(10) }
    private fun silenced(number: String?, rules: Rules, emergency: Boolean = false, before: Boolean = false, t: Long = now) =
        shouldSilenceCall(rules, t, kolkata, number, emergency, before, same)

    @Test fun `silences calls only when asked to, and not of chosen people`() {
        val quiet = with { copy(quietCalls = true) }
        assertFalse(silenced("0330001111", on))
        assertTrue(silenced("0330001111", quiet))
        assertTrue(silenced(null, quiet))
        assertFalse(silenced("09830012345", quiet))
        assertFalse(silenced("112", quiet, emergency = true))
        assertFalse(silenced("0330001111", quiet, t = at("15:31")))
    }

    @Test fun `a second call within three minutes gets through if wanted`() {
        val callers = Callers()
        assertFalse(callers.rangBefore("0330001111", now, same))
        assertFalse(callers.rangBefore("0330002222", now + MINUTE, same))
        assertTrue(callers.rangBefore("+91 0330001111", now + 2 * MINUTE, same))
        assertFalse(callers.rangBefore("0330001111", now + 9 * MINUTE, same))
        assertFalse(callers.rangBefore(null, now, same))
        assertFalse(callers.rangBefore(null, now, same))

        assertTrue(silenced("0330001111", with { copy(quietCalls = true) }, before = true))
        assertFalse(silenced("0330001111", with { copy(quietCalls = true, repeated = true) }, before = true))
    }

    // ── paused apps ──────────────────────────────────────────────────────

    @Test fun `pauses the silenced apps, or the chosen ones`() {
        fun paused(app: String, rules: Rules, allowed: Long = 0) = pausedUntil(rules, now, kolkata, app, setOf("com.phone"), allowed)
        assertNull(paused(CHAT, on))
        assertEquals(at("15:30"), paused(CHAT, with { copy(blocks = true) }))
        val other = with { copy(blocks = true, blockApps = setOf("com.video", "com.phone")) }
        assertNull(paused(CHAT, other))
        assertNotNull(paused("com.video", other))
        assertNull(paused("com.phone", other)) // never
        assertNull(paused("com.video", other, allowed = now + 1)) // "Open anyway"
        assertNotNull(paused("com.video", other, allowed = now))
    }

    // ── schedules ────────────────────────────────────────────────────────

    private val office = Schedule(setOf(0, 1, 2, 3, 4), minutes(9), minutes(17))
    private val planned = Rules(listOf(work.copy(schedules = listOf(office))))

    @Test fun `schedules apply on their days`() {
        assertNull(activeAt(planned, at("08:59"), kolkata))
        val active = activeAt(planned, at("09:00"), kolkata)!!
        assertTrue(active.scheduled)
        assertEquals(at("17:00"), active.end)
        assertNull(activeAt(planned, at("17:00"), kolkata))
        assertNull(activeAt(planned, at("2026-12-19T10:00"), kolkata)) // Saturday
    }

    @Test fun `a window may cross midnight`() {
        val rules = Rules(listOf(work.copy(schedules = listOf(Schedule(setOf(4), minutes(22), minutes(7))))))
        assertNotNull(activeAt(rules, at("2026-12-18T23:00"), kolkata)) // Friday
        assertEquals(at("2026-12-19T07:00"), activeAt(rules, at("2026-12-19T06:59"), kolkata)?.end)
        assertNull(activeAt(rules, at("2026-12-18T06:00"), kolkata)) // Thursday's night isn't chosen
        assertNull(activeAt(rules, at("2026-12-19T23:00"), kolkata))
    }

    @Test fun `follows the clock when it changes`() {
        val rules = Rules(listOf(work.copy(schedules = listOf(Schedule(everyDay, minutes(22), minutes(7))))))
        // The night of 28 to 29 March 2026 is an hour shorter in Berlin.
        val active = activeAt(rules, at("2026-03-29T04:00", berlin), berlin)!!
        assertEquals(at("2026-03-29T07:00", berlin), active.end)
        assertEquals(8 * 60 * MINUTE, active.end - active.start)
        // A window that begins in the missing hour.
        val gap = Rules(listOf(work.copy(schedules = listOf(Schedule(everyDay, minutes(2, 30), minutes(5))))))
        assertNotNull(activeAt(gap, at("2026-03-29T04:00", berlin), berlin))
        // In another time zone the same moment may be outside.
        assertNotNull(activeAt(planned, at("09:30"), kolkata))
        assertNull(activeAt(planned, at("09:30"), berlin))
    }

    @Test fun `a started session wins, then the first mode`() {
        val study = Mode("study", "Study", schedules = listOf(Schedule(everyDay, minutes(8), minutes(20))))
        val rules = planned.copy(modes = planned.modes + study, session = Session("study", at("10:00"), at("10:30")))
        assertEquals("study", activeAt(rules, at("08:30"), kolkata)?.mode?.id)
        assertEquals("work", activeAt(rules, at("09:30"), kolkata)?.mode?.id)
        activeAt(rules, at("10:15"), kolkata)!!.let { assertEquals("study" to false, it.mode.id to it.scheduled) }
        assertEquals("work", activeAt(rules, at("10:30"), kolkata)?.mode?.id)
    }

    @Test fun `a schedule turned off early stays off until its end`() {
        val rules = planned.copy(skipUntil = at("17:00"))
        assertNull(activeAt(rules, at("12:00"), kolkata))
        assertNotNull(activeAt(rules, at("2026-12-17T09:00"), kolkata))
        assertNotNull(activeAt(rules.copy(session = Session("work", at("12:00"), at("13:00"))), at("12:30"), kolkata))
    }

    @Test fun `finds the next change`() {
        assertEquals(at("09:00"), nextChange(planned, at("07:00"), kolkata))
        assertEquals(at("17:00"), nextChange(planned, at("09:00"), kolkata))
        assertEquals(at("2026-12-21T09:00"), nextChange(planned, at("2026-12-18T17:00"), kolkata))
        assertNull(nextChange(on.copy(session = null), now, kolkata))
    }

    @Test fun `ends after the minutes, or at the time`() {
        assertEquals(at("16:00"), endFor(work, now, kolkata))
        assertEquals(at("18:00"), endFor(work.copy(until = minutes(18)), now, kolkata))
        assertEquals(at("2026-12-17T07:00"), endFor(work.copy(until = minutes(7)), at("22:30"), kolkata))
        assertNull(endFor(work.copy(until = minutes(14)), now, kolkata))
    }

    // ── breaks ───────────────────────────────────────────────────────────

    private val withBreaks = Rules(listOf(work.copy(breaks = true)), Session("work", at("14:00"), at("15:40")))

    @Test fun `holds until the next break, and nothing during it`() {
        assertEquals(at("14:25"), held(from("Ravi"), withBreaks, at("14:10")))
        assertNull(held(from("Ravi"), withBreaks, at("14:25")))
        assertEquals(at("14:55"), held(from("Ravi"), withBreaks, at("14:30")))
        assertEquals(at("15:40"), held(from("Ravi"), withBreaks, at("15:35"))) // the end comes first
        val all = withBreaks.copy(modes = listOf(work.copy(breaks = true, quietCalls = true, blocks = true)))
        assertFalse(silenced("1", all, t = at("14:27")))
        assertNull(pausedUntil(all, at("14:27"), kolkata, CHAT, emptySet()))
    }

    @Test fun `counts work without breaks`() {
        val active = activeAt(withBreaks, at("14:00"), kolkata)!!
        assertEquals(25 * MINUTE, active.worked(at("14:28")))
        assertEquals(27 * MINUTE, active.worked(at("14:32")))
        assertEquals(85 * MINUTE, active.worked(at("15:40")))
    }

    @Test fun `a break can be skipped or extended`() {
        val skipped = withBreaks.copy(cycle = Cycle(at("14:00"), at("14:26"), 25 * MINUTE))
        activeAt(skipped, at("14:26"), kolkata)!!.let {
            assertEquals(Phase(false, at("14:51")), it.phase(at("14:26")))
            assertEquals(29 * MINUTE, it.worked(at("14:30")))
        }
        val longer = withBreaks.copy(cycle = Cycle(at("14:00"), at("14:35"), 25 * MINUTE))
        activeAt(longer, at("14:31"), kolkata)!!.let {
            assertEquals(Phase(true, at("14:35")), it.phase(at("14:31")))
            assertEquals(25 * MINUTE, it.worked(at("14:31")))
        }
        val old = withBreaks.copy(cycle = Cycle(at("09:00"), at("09:10"), 0)) // of an earlier block
        assertEquals(at("14:25"), activeAt(old, at("14:10"), kolkata)!!.phase(at("14:10")).until)
    }

    // ── the record ───────────────────────────────────────────────────────

    @Test fun `records blocks nobody was looking at`() {
        val (done, run) = settle(planned, null, at("2026-12-14T08:00"), at("10:00"), kolkata)
        assertEquals(listOf(at("2026-12-14T09:00") to at("2026-12-14T17:00"), at("2026-12-15T09:00") to at("2026-12-15T17:00")),
            done.map { it.from to it.until })
        assertEquals(at("09:00"), run?.from)
        assertEquals(60 * MINUTE, run?.worked)
    }

    @Test fun `splits a schedule around a started session, counting no time twice`() {
        val first = settle(planned, null, at("08:00"), at("11:00"), kolkata)
        val rules = planned.copy(session = Session("work", at("11:00"), at("12:00")))
        val (done, run) = settle(rules, first.run, at("11:00"), at("13:00"), kolkata)
        assertEquals(listOf(120L, 60L), done.map { it.worked / MINUTE })
        assertEquals(listOf(true, false), done.map { it.scheduled })
        assertEquals(at("12:00"), run?.from)
        assertEquals(60 * MINUTE, run?.worked)
    }

    @Test fun `ends a run when it was turned off, and leaves breaks out`() {
        val running = settle(withBreaks, null, at("14:00"), at("14:40"), kolkata).run
        val (done, run) = settle(withBreaks.copy(session = null), running, at("14:40"), at("14:40"), kolkata)
        assertNull(run)
        assertEquals(at("14:40") to 35 * MINUTE, done.single().let { it.until to it.worked })
    }

    @Test fun `survives a clock set back`() {
        val running = settle(on, null, at("14:30"), at("15:00"), kolkata).run
        val (done, run) = settle(on, running, at("15:00"), at("13:00"), kolkata)
        assertEquals(1, done.size)
        assertNull(run)
    }

    // ── stored form ──────────────────────────────────────────────────────

    @Test fun `modes survive being stored`() {
        val full = Mode(
            "a", "Deep work", 90, minutes(18), setOf(CHAT), work.people, listOf(office), listOf("urgent"),
            repeated = true, quietCalls = true, blocks = true, blockApps = setOf(MAIL), breaks = true, work = 50, rest = 10,
        )
        assertEquals(full, modeOf(full.toMap()))
        presets().forEach { assertEquals(it, modeOf(it.toMap())) }
        val run = Run("a", "A", 1, true, 2, 3, 4, mapOf("date" to "2026-12-16", "id" to "t", "text" to "Write"))
        assertEquals(run, runOf(run.toMap()))
        assertEquals(session, sessionOf(session.toMap()))
        assertEquals(Cycle(1, 2, 3), cycleOf(Cycle(1, 2, 3).toMap()))
    }

    @Test fun `phone numbers are kept only while calls are silenced`() {
        assertEquals(emptyList<String>(), modeOf(work.toMap()).people.single().phones)
        assertEquals(1, modeOf(work.copy(quietCalls = true).toMap()).people.single().phones.size)
    }

    @Test fun `refuses what makes no sense`() {
        fun refused(vararg change: Pair<String, Any?>) =
            assertThrows(IllegalArgumentException::class.java) { modeOf(work.toMap() + change) }
        refused("name" to " ")
        refused("minutes" to 0)
        refused("minutes" to "60")
        refused("until" to 1440)
        refused("apps" to listOf("../x"))
        refused("schedules" to listOf(mapOf("days" to listOf(7), "from" to 1, "to" to 2)))
        refused("schedules" to listOf(mapOf("days" to emptyList<Int>(), "from" to 1, "to" to 2)))
        refused("schedules" to listOf(mapOf("days" to listOf(1), "from" to 60, "to" to 60)))
        refused("breaks" to mapOf("work" to 1))
    }

    @Test fun `writes durations`() {
        assertEquals(listOf("0 min", "45 min", "1 h", "1 h 30 min"), listOf(0L, 45, 60, 90).map { duration(it * MINUTE) })
    }
}
