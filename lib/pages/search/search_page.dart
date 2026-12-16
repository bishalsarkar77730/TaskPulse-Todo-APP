import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/search.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../widgets/widgets.dart';
import '../calendar/calendar_page.dart';
import '../goals/goals_page.dart';
import '../habits/habits_page.dart';
import '../money/money_page.dart';
import '../notes/notes_page.dart';
import '../passwords/passwords_page.dart';
import '../reminders/reminders_page.dart';
import '../shell.dart' show openPage;

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _field = TextEditingController();
  Timer? _wait;
  String _query = '', _shown = '';
  List<SearchHit>? _hits;
  var _runs = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.watch<AppDatabase>();
    _run();
  }

  Future<void> _run() async {
    final db = context.read<AppDatabase>(), query = _query, run = ++_runs;
    bool wanted() => mounted && run == _runs && db.userId != null;
    if (db.userId == null || query.length < RecordSearch.minLength) return;
    final hits = await gather(RecordSearch(db).scan(query), limit: RecordSearch.limit, wanted: wanted);
    if (hits == null || !wanted()) return;
    setState(() {
      _hits = hits;
      _shown = query;
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _typed(String _) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 200), _search);
  }

  void _search() {
    _wait?.cancel();
    final query = _field.text.trim();
    if (query == _query) return;
    setState(() => _query = query);
    _run();
  }

  void _open(SearchHit hit) {
    FocusScope.of(context).unfocus();
    if (hit.kind == SearchKind.note) return openNote(context, hit.id);
    openPage(context, switch (hit.kind) {
      SearchKind.task => CalendarPage(date: DateTime.tryParse(hit.id)),
      SearchKind.goal => const GoalsPage(),
      SearchKind.habit => const HabitsPage(),
      SearchKind.reminder => const RemindersPage(),
      SearchKind.password => const PasswordsPage(),
      _ => const MoneyPage(),
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: TextField(
        controller: _field,
        autofocus: true,
        textInputAction: TextInputAction.search,
        style: context.text.bodyLarge,
        decoration: const InputDecoration(
          hintText: 'Search everything',
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(vertical: 12),
        ),
        onChanged: _typed,
        onSubmitted: (_) => _search(),
      ),
      actions: [
        ListenableBuilder(
          listenable: _field,
          builder: (_, _) => _field.text.isEmpty
              ? const SizedBox(width: 16)
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _field.clear();
                    _search();
                  },
                ),
        ),
      ],
      bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider()),
    ),
    body: _results(context.read<AppDatabase>()),
  );

  Widget _results(AppDatabase db) {
    if (db.userId == null) return const SizedBox();
    if (_query.length < RecordSearch.minLength) {
      return const PageBody(
        children: [
          EmptyState(
            icon: Icons.search,
            title: 'Find anything by its text',
            message:
                'Tasks, notes, goals, habits, reminders, money and the names of saved passwords. '
                'Type at least ${RecordSearch.minLength} characters.',
          ),
        ],
      );
    }
    final hits = _hits;
    if (hits == null) return const PageBody(children: []);
    if (hits.isEmpty) {
      return PageBody(
        children: [EmptyState(icon: Icons.search_off, title: 'No results', message: 'Nothing contains "$_shown".')],
      );
    }
    return PageBody(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        for (final kind in SearchKind.values)
          if (hits.where((h) => h.kind == kind).toList() case final group when group.isNotEmpty) ...[
            SectionTitle(kind.title),
            LazyRows(
              count: group.length,
              row: (context, i) => ListTile(
                title: Text(group[i].label, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: group[i].detail.isEmpty
                    ? null
                    : Text(
                        group[i].detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: context.colors.muted),
                      ),
                trailing: Icon(Icons.chevron_right, size: 20, color: context.colors.faint),
                onTap: () => _open(group[i]),
              ),
            ),
          ],
        if (hits.length == RecordSearch.limit)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              'Only the first ${RecordSearch.limit} results are shown. Type more to narrow it down.',
              style: TextStyle(color: context.colors.muted),
            ),
          ),
      ],
    );
  }
}
