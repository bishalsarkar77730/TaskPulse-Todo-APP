package io.github.bishalsarkar77730.taskpulse

import org.junit.Assert.assertEquals
import org.junit.Test

class PdfRulesTest {
    @Test fun `rules start one gap in and stop before the edge`() {
        assertEquals(listOf(300f, 600f, 900f), ruleLines(1000f, RULE_GAP))
        assertEquals(emptyList<Float>(), ruleLines(250f, GRID_GAP))
        assertEquals(95, ruleLines(24000f, DOT_GAP).size)
    }

    @Test fun `exported PDF pages render at about 200 dpi, within limits`() {
        assertEquals(1654, exportWidth(595.3f))
        assertEquals(MAX_RENDER, exportWidth(2400f))
        assertEquals(1, exportWidth(0f))
    }
}
