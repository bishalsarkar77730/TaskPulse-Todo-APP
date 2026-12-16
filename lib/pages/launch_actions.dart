/// Forms opened straight from the home screen: widgets, and a long press on
/// the app's icon.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/finance.dart';
import '../controllers/notes.dart';
import '../core/format.dart';
import '../models/database.dart';
import '../widgets/widgets.dart';
import 'money/expense_sheet.dart';
import 'notes/note_editor.dart';
import 'today/add_task_sheet.dart';
import 'work_mode/work_mode_page.dart';

class LaunchActions {
  /// What is open now. Tapping the same button again doesn't open a second one.
  final _open = <String>{};

  /// Opens on top of whatever is there, so that nothing being written is lost.
  Future<void> open(BuildContext context, String action) async {
    if (!_open.add(action)) return;
    try {
      await _show(context, action);
    } finally {
      _open.remove(action);
    }
  }

  static Future<void> _show(BuildContext context, String action) async {
    Future<void> push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    switch (action) {
      case 'add_task':
        await showAddTask(context, DateTime.now());
      case 'add_expense':
        final fin = FinanceController(
          context.read<AppDatabase>(),
          onLimitExceeded: (entry) {
            if (!context.mounted) return;
            notify(
                context,
                '${entry['category']} is over its monthly limit: ${money(entry['spent'])} of '
                '${money(entry['limit'])}, ${money(-entry['remaining'])} over.');
          },
        );
        await showExpenseSheet(context, fin, month: fin.currentMonth);
      case 'add_note':
        await push(NoteEditor(NotesController.draft()));
      case 'work_mode':
        await push(const WorkModePage());
    }
  }
}
