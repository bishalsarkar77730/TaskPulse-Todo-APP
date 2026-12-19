import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/tasks.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../reminders/special_dates.dart';
import '../today/add_task_sheet.dart';
import '../today/task_list.dart';
import '../../widgets/refresh.dart';
import '../../widgets/widgets.dart';
import 'money_days.dart';
import 'month_grid.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, this.date});
  final DateTime? date;
  static const wide = 680.0;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime _day = dateOnly(widget.date ?? DateTime.now());
  late DateTime _month = DateTime(_day.year, _day.month);
  late final _pages = PageController(initialPage: _pageOf(_day));
  final _gridKey = GlobalKey();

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
    _day = _pageOf(now) == page ? now : _month;
  });

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), tasks = TaskController(db);
    final month = db.cached(('month', _month), () {
      final days = tasks.statusesBetween(_month, DateTime(_month.year, _month.month + 1, 0));
      return tasks.monthSummary(_month, days);
    });
    final date = dateKey(_day), list = tasks.day(date);
    final passed = date.compareTo(today()) < 0;
    final narrow = MediaQuery.sizeOf(context).width < 400;
    final c = context.colors;
    final muted = context.text.bodySmall?.copyWith(color: c.text2);

    Widget grid(double height) => SizedBox(
      height: height,
      child: PageView.builder(
        key: _gridKey,
        controller: _pages,
        onPageChanged: _onMonth,
        itemCount: 3000 * 12,
        itemBuilder: (_, page) {
          final month = _monthAt(page);
          return MonthGrid(
            month: month,
            selected: _day,
            statuses: db.cached((
              'grid',
              month,
            ), () => tasks.statusesBetween(MonthGrid.firstDay(month), MonthGrid.lastDay(month))),
            money: moneyEventsFor(db, month).keys.toSet(),
            onSelect: _select,
          );
        },
      ),
    );
    final summary = Text(
      month.total == 0
          ? 'Nothing planned this month'
          : '${month.done} of ${month.total} done this month'
                '${month.daysDone == 0 ? '' : ' · ${month.daysDone} ${month.daysDone == 1 ? 'day' : 'days'} fully done'}',
      style: muted,
    );
    final previous = IconButton(
      tooltip: 'Previous month',
      icon: const Icon(Icons.chevron_left),
      onPressed: () => _turnTo(_pageOf(_month) - 1),
    );
    final next = IconButton(
      tooltip: 'Next month',
      icon: const Icon(Icons.chevron_right),
      onPressed: () => _turnTo(_pageOf(_month) + 1),
    );
    Widget panel(double height) => GlassSurface(
      radius: const BorderRadius.all(Radius.circular(Radii.panel + 2)),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: LayoutBuilder(
        builder: (context, size) {
          final cramped = size.maxWidth < MediaQuery.textScalerOf(context).scale(300);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (cramped) ...[
                    previous,
                    const Spacer(),
                    next,
                  ] else ...[
                    const SizedBox(width: 8),
                    Expanded(child: summary),
                    previous,
                    next,
                  ],
                ],
              ),
              grid(height),
              if (cramped) Padding(padding: const EdgeInsets.fromLTRB(8, 8, 8, 4), child: summary),
            ],
          );
        },
      ),
    );
    final status = TaskController.statusOf(date, list);
    final relative = friendlyDate(_day);
    const inset = EdgeInsets.symmetric(horizontal: 4);
    final day = [
      Padding(
        padding: inset,
        child: Semantics(
          header: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(relative, style: context.text.headlineSmall),
                    if (const ['Today', 'Tomorrow', 'Yesterday'].contains(relative)) ...[
                      const SizedBox(height: 2),
                      Text(DateFormat('EEEE, d MMMM').format(_day), style: muted),
                    ],
                  ],
                ),
              ),
              if (status.total > 0) ...[
                const SizedBox(width: 12),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text('${status.done} of ${status.total} done', style: muted, textAlign: TextAlign.end),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: Space.lg),
      SpecialDatesDay(_day, padding: inset),
      MoneyDayList(_day, padding: inset),
      if (list.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 4, Space.sm),
          child: Text('Tasks', style: context.text.labelMedium?.copyWith(color: c.faint)),
        ),
      taskRows(
        context,
        date: date,
        tasks: list,
        empty: Padding(
          padding: const EdgeInsets.symmetric(vertical: 28),
          child: Text(
            passed ? 'Nothing was planned for this day.' : 'Nothing planned for this day yet.',
            textAlign: TextAlign.center,
            style: TextStyle(color: c.text2),
          ),
        ),
      ),
    ];

    final title = DateFormat(narrow ? 'MMM' : 'MMMM').format(_month);
    return Scaffold(
      appBar: GlassAppBar(
        title: Text.rich(
          TextSpan(
            text: title,
            children: [
              TextSpan(
                text: ' ${_month.year}',
                style: TextStyle(color: c.text3, fontWeight: FontWeight.w400),
              ),
            ],
          ),
          semanticsLabel: DateFormat('MMMM yyyy').format(_month),
        ),
        actions: [
          const ShowMoneyButton(),
          IconButton(
            tooltip: 'Go to today',
            icon: const Icon(Icons.today_outlined),
            onPressed: () => _select(dateOnly(DateTime.now())),
          ),
        ],
      ),
      floatingActionButton: passed
          ? null
          : FloatingActionButton(
              heroTag: null,
              tooltip: 'Add task',
              onPressed: () => showAddTask(context, _day),
              child: const Icon(Icons.add),
            ),
      body: LayoutBuilder(
        builder: (context, size) {
          final smallest = MonthGrid.heightFor(context, cell: 48);
          const padding = EdgeInsets.fromLTRB(Space.page - 4, 4, Space.page - 4, 96);
          if (size.maxWidth < CalendarPage.wide) {
            return PullToRefresh(
              child: LazyList(
                padding: padding,
                children: [
                  panel(smallest),
                  const SizedBox(height: Space.xxl),
                  ...day,
                ],
              ),
            );
          }
          final height = min(size.maxHeight - 120, MonthGrid.heightFor(context, cell: 96));
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(Space.page, 4, Space.page, 16),
                  children: [panel(max(smallest, height))],
                ),
              ),
              SizedBox(
                width: size.maxWidth * .4,
                child: LazyList(padding: padding.copyWith(top: 12, left: 4), children: day),
              ),
            ],
          );
        },
      ),
    );
  }
}
