import 'package:flutter/material.dart';

import '../../controllers/saved_notes.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../widgets/widgets.dart';

class SavedNotesRow extends StatelessWidget {
  const SavedNotesRow({super.key, required this.db, required this.controller});
  final AppDatabase db;
  final TextEditingController controller;

  void _fill(String text) => controller.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  Future<void> _save(BuildContext context) async {
    final text = controller.text.trim(), saved = SavedNotes(db);
    if (text.isEmpty) return notify(context, 'Type a description first, then save it.');
    if (hasNote(saved.all, text)) return notify(context, '"$text" is saved already.');
    if (saved.full) return notify(context, 'You can keep up to $savedNotesMost descriptions. Remove one first.');
    await saved.add(text);
  }

  Future<void> _remove(BuildContext context, String note) async {
    if (await confirm(
      context,
      title: 'Remove "$note"?',
      message: 'It goes from your saved descriptions. Expenses that use it stay as they are.',
      action: 'Remove',
      destructive: true,
    )) {
      await SavedNotes(db).remove(note);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([db, controller]),
    builder: (context, _) {
      final notes = SavedNotes(db).all, typed = controller.text.trim();
      final canSave = typed.isNotEmpty && !hasNote(notes, typed);
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 8,
            children: [
              for (final note in notes)
                GestureDetector(
                  onLongPress: () => _remove(context, note),
                  child: ActionChip(
                    label: Text(note),
                    labelStyle: context.text.bodySmall?.copyWith(color: context.colors.text),
                    side: BorderSide(color: context.colors.line),
                    onPressed: () => _fill(note),
                  ),
                ),
              ActionChip(
                avatar: Icon(Icons.add, size: 16, color: canSave ? context.colors.accent : context.colors.faint),
                label: const Text('Save'),
                tooltip: 'Save this description to use again',
                labelStyle: context.text.bodySmall?.copyWith(
                  color: canSave ? context.colors.text : context.colors.muted,
                ),
                side: BorderSide(color: context.colors.line),
                onPressed: () => _save(context),
              ),
            ],
          ),
        ),
      );
    },
  );
}
