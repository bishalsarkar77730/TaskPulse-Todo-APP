import 'dart:convert';

import '../models/database.dart';

const savedNotesKey = 'finance_saved_notes';
const savedNotesMost = 30;

List<String> tidyNotes(Iterable<Object?> notes) {
  final seen = <String>{}, tidy = <String>[];
  for (final note in notes) {
    if (note is! String) continue;
    final text = note.trim();
    if (text.isEmpty || !seen.add(text.toLowerCase())) continue;
    tidy.add(text);
    if (tidy.length == savedNotesMost) break;
  }
  return tidy;
}

List<String> readNotes(Object? value) {
  if (value is String) {
    try {
      value = jsonDecode(value);
    } on FormatException {
      return const [];
    }
  }
  return value is List ? tidyNotes(value) : const [];
}

bool hasNote(List<String> notes, String text) => notes.any((n) => n.toLowerCase() == text.trim().toLowerCase());

List<String> withNote(List<String> notes, String text) => tidyNotes([...notes, text]);

List<String> withoutNote(List<String> notes, String text) =>
    [for (final n in notes) if (n.toLowerCase() != text.trim().toLowerCase()) n];

List<String> applyNoteEdits(List<String> notes, Iterable<Object?> edits) {
  var result = tidyNotes(notes);
  for (final edit in edits) {
    if (edit is! Map) continue;
    final text = edit['text'];
    if (text is! String) continue;
    result = switch (edit['op']) {
      'add' => withNote(result, text),
      'remove' => withoutNote(result, text),
      _ => result,
    };
  }
  return result;
}

String? noteForPayee(String? payee, List<String> notes) {
  final name = payee?.trim().toLowerCase() ?? '';
  if (name.length < 3) return null;
  for (final note in notes) {
    final text = note.toLowerCase();
    if (text.length >= 3 && (name.contains(text) || text.contains(name))) return note;
  }
  return null;
}

class SavedNotes {
  const SavedNotes(this.db);
  final AppDatabase db;

  List<String> get all => readNotes(db.setting(savedNotesKey));
  bool get full => all.length >= savedNotesMost;

  Future<void> _save(List<String> notes) => db.setSetting(savedNotesKey, notes);

  Future<bool> add(String text) async {
    final notes = all;
    if (text.trim().isEmpty || hasNote(notes, text) || notes.length >= savedNotesMost) return false;
    await _save(withNote(notes, text));
    return true;
  }

  Future<void> remove(String text) => _save(withoutNote(all, text));

  Future<void> apply(Iterable<Object?> edits) async {
    final before = all, after = applyNoteEdits(before, edits);
    if (jsonEncode(before) != jsonEncode(after)) await _save(after);
  }
}
