package io.github.bishalsarkar77730.taskpulse

const val SAVED_NOTES_MOST = 30
const val ADD_NOTE = "add"
const val REMOVE_NOTE = "remove"

data class NoteEdit(val id: String, val user: String, val op: String, val text: String)

fun tidyNotes(notes: List<String>): List<String> {
    val seen = mutableSetOf<String>()
    return notes.map { it.trim() }.filter { it.isNotEmpty() && seen.add(it.lowercase()) }.take(SAVED_NOTES_MOST)
}

fun hasNote(notes: List<String>, text: String) = notes.any { it.equals(text.trim(), ignoreCase = true) }

fun withNote(notes: List<String>, text: String) = tidyNotes(notes + text)

fun withoutNote(notes: List<String>, text: String) = notes.filterNot { it.equals(text.trim(), ignoreCase = true) }

fun savedNoteFor(payee: String?, notes: List<String>): String? {
    val name = payee?.trim()?.lowercase().orEmpty()
    if (name.length < 3) return null
    return notes.firstOrNull { note ->
        val text = note.lowercase()
        text.length >= 3 && (name.contains(text) || text.contains(name))
    }
}

fun noteHint(kind: String, category: String, payee: String, notes: List<String>): Pair<String, Boolean> {
    if (kind == LENT) return "Name" to false
    val saved = savedNoteFor(payee, notes)
    return when {
        saved != null -> saved to true
        category == GENERAL -> "What was it for?" to false
        payee.isNotEmpty() -> payee to true
        else -> "Optional" to false
    }
}

@Suppress("UNCHECKED_CAST")
fun noteEditOf(value: Any?): NoteEdit {
    val map = value as? Map<String, Any?> ?: throw IllegalArgumentException("not a map")
    return NoteEdit(
        map["id"] as? String ?: throw IllegalArgumentException("no id"),
        map["user"] as? String ?: throw IllegalArgumentException("no user"),
        map["op"] as? String ?: throw IllegalArgumentException("no op"),
        map["text"] as? String ?: throw IllegalArgumentException("no text"),
    )
}

fun NoteEdit.toMap() = mapOf("id" to id, "user" to user, "op" to op, "text" to text)
