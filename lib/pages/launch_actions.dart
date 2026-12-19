import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/finance.dart';
import '../controllers/notes.dart';
import '../core/format.dart';
import '../models/database.dart';
import '../services/voice_input.dart';
import '../widgets/widgets.dart';
import 'money/expense_sheet.dart';
import 'money/money_page.dart';
import 'notes/note_editor.dart';
import 'notes/notes_page.dart' show openScratchpad;
import 'today/add_task_sheet.dart';
import 'work_mode/work_mode_page.dart';

class LaunchActions {
  final _open = <String>{};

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
      case 'voice_task':
        final heard = await VoiceInput.takeHeard();
        if (context.mounted) await showAddTask(context, DateTime.now(), heard: heard ?? '');
      case 'add_expense':
        final fin = FinanceController(
          context.read<AppDatabase>(),
          onLimitExceeded: (entry) {
            if (!context.mounted) return;
            notify(
              context,
              '${entry['category']} is over its monthly limit: ${money(entry['spent'])} of '
              '${money(entry['limit'])}, ${money(-entry['remaining'])} over.',
            );
          },
        );
        await showExpenseSheet(context, fin, month: fin.currentMonth);
      case 'add_note':
        await push(NoteEditor(NotesController.draft()));
      case 'scratchpad':
        await openScratchpad(context);
      case 'money':
        await push(const MoneyPage());
      case 'money_expenses':
        await push(const MoneyPage(tab: MoneyPage.expenses));
      case 'money_plans':
        await push(const MoneyPage(tab: MoneyPage.plans));
      case 'money_loans':
        await push(const MoneyPage(tab: MoneyPage.loans));
      case 'work_mode':
        await push(const WorkModePage());
    }
  }
}
