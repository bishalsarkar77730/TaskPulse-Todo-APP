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

  static IconData _icon(SearchKind kind) => switch (kind) {
    SearchKind.task => Icons.check_circle_outline,
    SearchKind.note => Icons.description_outlined,
    SearchKind.goal => Icons.flag_outlined,
    SearchKind.habit => Icons.repeat,
    SearchKind.reminder => Icons.notifications_none,
    SearchKind.spend => Icons.receipt_long_outlined,
    SearchKind.password => Icons.key_outlined,
    SearchKind.bill => Icons.request_quote_outlined,
    SearchKind.saving => Icons.savings_outlined,
    SearchKind.account => Icons.account_balance_outlined,
    SearchKind.emi => Icons.credit_card_outlined,
    SearchKind.moneyGiven => Icons.handshake_outlined,
  };

  Text _marked(String text, TextStyle mark, {int maxLines = 1}) {
    final query = _shown.toLowerCase(), lower = text.toLowerCase();
    if (query.isEmpty || !lower.contains(query)) {
      return Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis);
    }
    final spans = <TextSpan>[];
    var from = 0;
    for (var at = lower.indexOf(query); at >= 0; at = lower.indexOf(query, from)) {
      if (at > from) spans.add(TextSpan(text: text.substring(from, at)));
      spans.add(TextSpan(text: text.substring(at, at + query.length), style: mark));
      from = at + query.length;
    }
    if (from < text.length) spans.add(TextSpan(text: text.substring(from)));
    return Text.rich(
      TextSpan(children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: GlassAppBar(
        large: false,
        titleSpacing: (ModalRoute.of(context)?.impliesAppBarDismissal ?? false) ? 0 : Space.page,
        title: ListenableBuilder(
          listenable: _field,
          builder: (context, _) => TextField(
            controller: _field,
            autofocus: true,
            textInputAction: TextInputAction.search,
            style: context.text.bodyLarge,
            decoration: InputDecoration(
              hintText: 'Search everything',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 11),
              prefixIcon: Icon(Icons.search, size: 20, color: c.text3),
              prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 44),
              suffixIcon: _field.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: Icon(Icons.close, size: 20, color: c.text2),
                      onPressed: () {
                        _field.clear();
                        _search();
                      },
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Radii.pill),
                borderSide: BorderSide(color: c.strokeStrong),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Radii.pill),
                borderSide: BorderSide(color: c.strokeStrong),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Radii.pill),
                borderSide: BorderSide(color: c.accent, width: 2),
              ),
            ),
            onChanged: _typed,
            onSubmitted: (_) => _search(),
          ),
        ),
        actions: const [SizedBox(width: 12)],
      ),
      body: _results(context.read<AppDatabase>()),
    );
  }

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
    final c = context.colors;
    final mark = TextStyle(color: c.accentText, fontWeight: FontWeight.w600);
    final quiet = TextStyle(color: c.text, fontWeight: FontWeight.w600);
    return PageBody(
      padding: const EdgeInsets.fromLTRB(Space.page, 4, Space.page, 32),
      children: [
        for (final kind in SearchKind.values)
          if (hits.where((h) => h.kind == kind).toList() case final group when group.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
              child: Row(
                spacing: 8,
                children: [
                  Icon(_icon(kind), size: 17, color: c.faint),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        kind.title,
                        style: context.text.labelMedium?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: .2,
                          color: c.text2,
                        ),
                      ),
                    ),
                  ),
                  ExcludeSemantics(
                    child: Text(
                      '${group.length}',
                      style: context.text.labelMedium?.copyWith(color: c.faint, fontFeatures: tabular),
                    ),
                  ),
                ],
              ),
            ),
            LazyRows(
              count: group.length,
              row: (context, i) => ListTile(
                title: _marked(group[i].label, mark, maxLines: 2),
                subtitle: group[i].detail.isEmpty ? null : _marked(group[i].detail, quiet),
                trailing: Icon(Icons.chevron_right, size: 20, color: c.faint),
                onTap: () => _open(group[i]),
              ),
            ),
          ],
        if (hits.length == RecordSearch.limit)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
            child: Text(
              'Only the first ${RecordSearch.limit} results are shown. Type more to narrow it down.',
              style: context.text.bodySmall?.copyWith(fontSize: 13, color: c.faint),
            ),
          ),
      ],
    );
  }
}
