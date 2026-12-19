import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/warm_up.dart';
import '../core/theme.dart';
import '../models/database.dart';
import '../models/sync.dart';
import '../widgets/pause_hidden.dart';
import '../widgets/refresh.dart';
import '../widgets/widgets.dart';
import 'calendar/calendar_page.dart';
import 'dashboard/dashboard_page.dart';
import 'goals/goals_page.dart';
import 'habits/habits_page.dart';
import 'money/money_page.dart';
import 'money/summary_page.dart';
import 'notes/notes_page.dart';
import 'passwords/passwords_page.dart';
import 'reminders/reminders_page.dart';
import 'search/search_page.dart';
import 'settings/settings_page.dart';
import 'today/today_page.dart';
import 'today/weekly_review_page.dart';
import 'work_mode/work_mode_page.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  static const wide = 720.0;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static const _tabs = [
    (label: 'Today', icon: Icons.check_circle_outline, selected: Icons.check_circle, page: TodayPage()),
    (label: 'Calendar', icon: Icons.calendar_month_outlined, selected: Icons.calendar_month, page: CalendarPage()),
    (
      label: 'Money',
      icon: Icons.account_balance_wallet_outlined,
      selected: Icons.account_balance_wallet,
      page: MoneyPage(),
    ),
    (label: 'Notes', icon: Icons.sticky_note_2_outlined, selected: Icons.sticky_note_2, page: NotesPage()),
    (label: 'More', icon: Icons.menu, selected: Icons.menu, page: MorePage()),
  ];

  int _index = 0;
  final _opened = {0};

  late final _db = context.read<AppDatabase>();
  late final _work = warmUp(_db).iterator;
  late Timer _pause = Timer(const Duration(milliseconds: 300), _warmUp);
  late final _review = AppLifecycleListener(onResume: () => openWeeklyReviewWhenDue(context, resumed: true));

  @override
  void initState() {
    super.initState();
    _pause;
    _review;
    WidgetsBinding.instance.addPostFrameCallback((_) => openWeeklyReviewWhenDue(context));
    WidgetsBinding.instance.addPostFrameCallback((_) => openMonthSummaryWhenDue(context));
  }

  @override
  void dispose() {
    _review.dispose();
    _pause.cancel();
    super.dispose();
  }

  void _warmUp() {
    final watch = Stopwatch()..start();
    while (_db.userId != null && _work.moveNext()) {
      if (watch.elapsedMilliseconds < 3) continue;
      _pause = Timer(const Duration(milliseconds: 4), _warmUp);
      return;
    }
  }

  void _go(int index) => setState(() {
    _index = index;
    _opened.add(index);
  });

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= Shell.wide;
    final body = IndexedStack(
      index: _index,
      children: [
        for (final (i, tab) in _tabs.indexed)
          _opened.contains(i)
              ? TickerMode(
                  enabled: i == _index,
                  child: PauseHidden(child: tab.page),
                )
              : const SizedBox(),
      ],
    );
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(0);
      },
      child: Scaffold(
        extendBody: !wide,
        body: wide
            ? Row(
                children: [
                  NavigationRail(
                    selectedIndex: _index,
                    onDestinationSelected: _go,
                    labelType: NavigationRailLabelType.all,
                    groupAlignment: -0.85,
                    destinations: [
                      for (final tab in _tabs)
                        NavigationRailDestination(
                          icon: Icon(tab.icon),
                          selectedIcon: Icon(tab.selected),
                          label: Text(tab.label),
                        ),
                    ],
                  ),
                  VerticalDivider(width: 1, color: context.colors.stroke),
                  Expanded(child: body),
                ],
              )
            : Builder(
                builder: (context) {
                  final query = MediaQuery.of(context);
                  return MediaQuery(
                    data: query.copyWith(viewPadding: query.viewPadding.copyWith(bottom: query.padding.bottom)),
                    child: body,
                  );
                },
              ),
        bottomNavigationBar: wide
            ? null
            : GlassNavigationBar(
                child: NavigationBar(
                  selectedIndex: _index,
                  onDestinationSelected: _go,
                  animationDuration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 180),
                  destinations: [
                    for (final tab in _tabs)
                      NavigationDestination(icon: Icon(tab.icon), selectedIcon: Icon(tab.selected), label: tab.label),
                  ],
                ),
              ),
      ),
    );
  }
}

void openPage(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PauseHidden(child: page)));

class MorePage extends StatelessWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AppDatabase>().auth;
    final c = context.colors;
    Widget icon(IconData data) => SoftIcon(data, size: 36, background: c.fill, color: c.text2, iconSize: 19);
    Widget row(IconData data, String title, Widget page) => ListTile(
      leading: icon(data),
      title: Text(title),
      trailing: Icon(Icons.chevron_right, size: 20, color: c.text3),
      onTap: () => openPage(context, page),
    );
    return Scaffold(
      body: PageBody(
        bar: GlassAppBar(
          title: const Text('More'),
          actions: [
            const RefreshButton(),
            IconButton(
              tooltip: 'Search',
              icon: const Icon(Icons.search),
              onPressed: () => openPage(context, const SearchPage()),
            ),
          ],
        ),
        children: [
          RowGroup(
            children: [
              row(Icons.insights_outlined, 'Dashboard', const DashboardPage()),
              row(Icons.lock_outline, 'Passwords', const PasswordsPage()),
              row(Icons.notifications_none, 'Reminders', const RemindersPage()),
              row(Icons.repeat, 'Habits', const HabitsPage()),
              row(Icons.flag_outlined, 'Goals', const GoalsPage()),
              row(Icons.do_not_disturb_on_outlined, 'Work mode', const WorkModePage()),
            ],
          ),
          const SizedBox(height: Space.xxl),
          RowGroup(
            children: [
              ListTile(
                leading: icon(Icons.settings_outlined),
                title: const Text('Settings'),
                subtitle: Text('${auth.name} · ${syncLabel(context.watch<SyncService>().state)}'),
                trailing: Icon(Icons.chevron_right, size: 20, color: c.text3),
                onTap: () => openPage(context, const SettingsPage()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String syncLabel(SyncState state) => switch (state) {
  SyncState.none => 'On this phone only',
  SyncState.off => 'Sync off',
  SyncState.connecting => 'Connecting…',
  SyncState.synced => 'Synced',
  SyncState.unreachable => 'Waiting for your database',
  SyncState.failed => 'Sync needs attention',
};
