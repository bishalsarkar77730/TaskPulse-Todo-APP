import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../controllers/tasks.dart';
import '../../core/format.dart';
import '../../core/theme.dart';

class MonthGrid extends StatelessWidget {
  const MonthGrid({
    super.key,
    required this.month,
    required this.selected,
    required this.statuses,
    required this.onSelect,
    this.money = const {},
  });
  final DateTime month;
  final DateTime selected;
  final Statuses statuses;
  final Set<String> money;
  final void Function(DateTime day) onSelect;

  static const _weeks = 6;

  static DateTime firstDay(DateTime month) => addDays(month, 1 - month.weekday);
  static DateTime lastDay(DateTime month) => addDays(firstDay(month), _weeks * 7 - 1);

  static double _header(BuildContext context) => MediaQuery.textScalerOf(context).scale(11) + 18;

  static double heightFor(BuildContext context, {required double cell}) =>
      _header(context) + _weeks * max(cell, MediaQuery.textScalerOf(context).scale(15) + 26);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final roomy = size.maxWidth / 7 >= 64, first = firstDay(month), c = context.colors;
      final header = context.text.labelSmall?.copyWith(color: c.faint, letterSpacing: 0.8);
      return Column(
        children: [
          SizedBox(
            height: _header(context),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  for (final (i, name) in weekdayShort.indexed)
                    Expanded(
                      child: Center(
                        child: Text(
                          (roomy ? name : name[0]).toUpperCase(),
                          textAlign: TextAlign.center,
                          style: i >= 5 ? header?.copyWith(color: c.text3) : header,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          for (var week = 0; week < _weeks; week++)
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (var i = 0; i < 7; i++) Expanded(child: _day(context, addDays(first, week * 7 + i)))],
              ),
            ),
        ],
      );
    },
  );

  Widget _day(BuildContext context, DateTime day) {
    final c = context.colors, status = statuses[dateKey(day)] ?? DayStatus.empty;
    final isSelected = day == selected, isToday = day == dateOnly(DateTime.now());
    final inMonth = day.month == month.month;
    final hasMoney = inMonth && money.contains(dateKey(day));
    final planned = status.total > 0 && inMonth;
    final fill = isSelected ? (isToday ? c.accent : c.text) : null;
    final color = isSelected
        ? (isToday ? c.onAccent : c.canvas)
        : isToday
        ? c.accentText
        : inMonth
        ? c.text
        : c.disabled;
    final mark = switch (status.state) {
      DayState.completed => c.positive,
      DayState.missed => c.negative,
      _ => c.text2,
    };
    return Semantics(
      button: true,
      selected: isSelected,
      label: [
        DateFormat('EEEE d MMMM').format(day),
        if (isToday) 'today',
        if (status.total > 0) '${status.done} of ${status.total} done',
        if (hasMoney) 'money due',
      ].join(', '),
      excludeSemantics: true,
      onTap: () => onSelect(day),
      child: InkWell(
        onTap: () => onSelect(day),
        borderRadius: const BorderRadius.all(Radius.circular(Radii.control)),
        child: LayoutBuilder(
          builder: (context, size) {
            final dot = min(size.maxWidth - 6, size.maxHeight - 12).clamp(24.0, 40.0);
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: dot,
                  height: dot,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: fill,
                    shape: BoxShape.circle,
                    border: isToday && !isSelected ? Border.all(color: c.accent, width: 1.5) : null,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${day.day}',
                        style: context.text.bodyMedium?.copyWith(
                          color: color,
                          fontWeight: isToday || isSelected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 4,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 3,
                    children: [
                      if (planned) _Bar(share: status.share, color: mark, track: c.stroke),
                      if (hasMoney) _Dot(c.warning),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 4,
    height: 4,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.share, required this.color, required this.track});
  final double share;
  final Color color, track;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(2),
    child: SizedBox(
      width: 22,
      height: 3,
      child: LinearProgressIndicator(value: share, minHeight: 3, backgroundColor: track, color: color),
    ),
  );
}
