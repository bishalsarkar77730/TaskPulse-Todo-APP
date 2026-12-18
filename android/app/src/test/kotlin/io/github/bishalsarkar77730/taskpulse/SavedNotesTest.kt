package io.github.bishalsarkar77730.taskpulse

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class SavedNotesTest {
    @Test fun `the list is trimmed, unique without case and at most 30 long`() {
        assertEquals(listOf("Lunch", "Rent"), tidyNotes(listOf(" Lunch ", "lunch", "", "Rent", "LUNCH")))
        assertEquals(SAVED_NOTES_MOST, tidyNotes((1..40).map { "Note $it" }).size)
    }

    @Test fun `adds at the end, removes without case, and a full list takes no more`() {
        assertEquals(listOf("Lunch", "Rent"), withNote(listOf("Lunch"), " Rent "))
        assertEquals(listOf("Lunch"), withNote(listOf("Lunch"), "LUNCH"))
        assertEquals(listOf("Rent"), withoutNote(listOf("Lunch", "Rent"), "lunch"))
        assertTrue(hasNote(listOf("Lunch"), " lunch "))
        assertFalse(hasNote(listOf("Lunch"), "Rent"))
        val full = (1..SAVED_NOTES_MOST).map { "Note $it" }
        assertEquals(full, withNote(full, "One more"))
    }

    @Test fun `a payee finds the saved note it matches`() {
        val notes = listOf("Swiggy dinner", "Rent", "Petrol")
        assertEquals("Swiggy dinner", savedNoteFor("SWIGGY", notes))
        assertEquals("Petrol", savedNoteFor("HP PETROL PUMP", notes))
        assertNull(savedNoteFor("Amazon", notes))
        assertNull(savedNoteFor("ab", notes))
        assertNull(savedNoteFor(null, notes))
    }

    @Test fun `the hint is a suggestion only when it is a payee or a saved note`() {
        val notes = listOf("Swiggy dinner")
        assertEquals("Name" to false, noteHint(LENT, "Food", "Ravi", notes))
        assertEquals("Swiggy dinner" to true, noteHint(EXPENSE, GENERAL, "SWIGGY", notes))
        assertEquals("What was it for?" to false, noteHint(EXPENSE, GENERAL, "Ravi Kumar", notes))
        assertEquals("Ravi Kumar" to true, noteHint(EXPENSE, "Food", "Ravi Kumar", notes))
        assertEquals("Optional" to false, noteHint(EXPENSE, "Food", "", notes))
    }

    @Test fun `edits and forms keep their notes on the way through`() {
        val edit = NoteEdit("1", "user-1", ADD_NOTE, "Lunch")
        assertEquals(edit, noteEditOf(edit.toMap()))
        assertThrows(IllegalArgumentException::class.java) { noteEditOf(mapOf("op" to ADD_NOTE)) }
        val form = SpendForm("user-1", "₹", listOf("SBI"), "SBI", listOf("Food"), "Food", notes = listOf("Lunch", "Rent"))
        assertEquals(form, spendFormOf(form.toMap()))
        val old = form.toMap() - "notes"
        assertEquals(emptyList<String>(), spendFormOf(old).notes)
        assertEquals(listOf("Lunch"), spendFormOf(form.toMap() + ("notes" to listOf(" Lunch ", "lunch", 3))).notes)
    }
}
