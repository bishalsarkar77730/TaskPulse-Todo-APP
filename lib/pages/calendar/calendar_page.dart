/// The month at a glance, and the tasks of the chosen day.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/tasks.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../today/add_task_sheet.dart';
import '../today/task_list.dart';
import '../../widgets/refresh.dart';
import 'month_grid.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, this.date});

  /// The day to open on; today if not given.
  final DateTime? date;

  /// Where the day's tasks move beside the month.
  static const wide = 680.0;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime _day = dateOnly(widget.date ?? DateTime.now());
  late DateTime _month = DateTime(_day.year, _day.month);
  late final _pages = PageController(initialPage: _pageOf(_day));
  final _gridKey = GlobalKey(); // keeps its place when the layout changes

  static int _pageOf(DateTime date) => date.year * 12 + date.month - 1;
  static DateTime _monthAt(int page) => DateTime(page ~/ 12, page % 12 + 1);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _select(DateTime day) {
    setState(() => _day = day);
    final page = _pageOf(day), distance = (page - _pageOf(_month)).abs();
    if (distance == 1) {
      _turnTo(page);
    } else if (distance > 1) {
      _pages.jumpToPage(page);
    }
  }

  void _turnTo(int page) =>
      _pages.animateToPage(page, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);

  void _onMonth(int page) => setState(() {
        _month = _monthAt(page);
        if (_pageOf(_day) == page) return;
        final now = dateOnly(DateTime.now());
        _day = _pageOf(now) == page ? now : _month; // never list a day that isn't on screen
      });

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), tasks = TaskController(db);
    final statuses = tasks.statuses(), month = tasks.monthSummary(_month, statuses);
    final date = dateKey(_day), list = tasks.day(date);
    final passed = date.compareTo(today()) < 0;
    final narrow = MediaQuery.sizeOf(context).width < 400;
    final muted = context.text.bodySmall?.copyWith(color: context.colors.muted);

    Widget grid(double height) => SizedBox(
          height: height,
          child: PageView.builder(
            key: _gridKey,
            controller: _pages,
            onPageChanged: _onMonth,
            itemCount: 3000 * 12,
            itemBuilder: (_, page) =>
                MonthGrid(month: _monthAt(page), selected: _day, statuses: statuses, onSelect: _select),
          ),
        );
    final summary = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Text(
        month.total == 0
            ? 'Nothing planned this month'
            : '${month.done} of ${month.total} done this month'
                '${month.daysDone == 0 ? '' : ' · ${month.daysDone} ${month.daysDone == 1 ? 'day' : 'days'} fully done'}',
        style: muted,
      ),
    );
    final status = statuses[date] ?? DayStatus.empty;
    final day = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          header: true,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(friendlyDate(_day), style: context.text.titleMedium),
              if (status.total > 0) Text('${status.done} of ${status.total} done', style: muted),
            ],
          ),
        ),
        const SizedBox(height: 10),
        TaskList(
          date: date,
          tasks: list,
          empty: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(passed ? 'Nothing was planned for this day.' : 'Nothing planned for this day yet.',
                textAlign: TextAlign.center, style: TextStyle(color: context.colors.muted)),
          ),
        ),
      ]),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(DateFormat(narrow ? 'MMM yyyy' : 'MMMM yyyy').format(_month),
            semanticsLabel: DateFormat('MMMM yyyy').format(_month)),
        actions: [
          IconButton(
            tooltip: 'Previous month',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _turnTo(_pageOf(_month) - 1),
          ),
          IconButton(
            tooltip: 'Next month',
            icon: const Icon(Icons.chevron_right),
            onPressed: () => _turnTo(_pageOf(_month) + 1),
          ),
          IconButton(
            tooltip: 'Go to today',
            icon: const Icon(Icons.today_outlined),
            onPressed: () => _select(dateOnly(DateTime.now())),
          ),
        ],
      ),
      // As on the desktop, days that have passed take no new tasks.
      floatingActionButton: passed
          ? null
          : FloatingActionButton(
              heroTag: null,
              tooltip: 'Add task',
              onPressed: () => showAddTask(context, _day),
              child: const Icon(Icons.add),
            ),
      body: LayoutBuilder(builder: (context, size) {
        final smallest = MonthGrid.heightFor(context, cell: 46);
        const padding = EdgeInsets.fromLTRB(8, 4, 8, 96);
        if (size.maxWidth < CalendarPage.wide) {
          return PullToRefresh(
            child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: padding,
                children: [grid(smallest), summary, const SizedBox(height: 20), day]),
          );
        }
        final height = min(size.maxHeight - 60, MonthGrid.heightFor(context, cell: 96));
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
              grid(max(smallest, height)),
              summary,
            ]),
          ),
          const VerticalDivider(width: 1),
          SizedBox(
            width: size.maxWidth * .4,
            child: ListView(padding: padding.copyWith(top: 12), children: [day]),
          ),
        ]);
      }),
    );
  }
}
