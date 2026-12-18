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

  static double _header(BuildContext context) => MediaQuery.textScalerOf(context).scale(12) + 12;

  static double heightFor(BuildContext context, {required double cell}) =>
      _header(context) + _weeks * max(cell, MediaQuery.textScalerOf(context).scale(15) + 26);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final roomy = size.maxWidth / 7 >= 64, first = firstDay(month);
      final header = context.text.bodySmall?.copyWith(fontSize: 12, color: context.colors.muted);
      return Column(
        children: [
          SizedBox(
            height: _header(context),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  for (final name in weekdayShort)
                    Expanded(
                      child: Text(roomy ? name : name[0], textAlign: TextAlign.center, style: header),
                    ),
                ],
              ),
            ),
          ),
          for (var week = 0; week < _weeks; week++)
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(child: _day(context, addDays(first, week * 7 + i), roomy: roomy)),
                ],
              ),
            ),
        ],
      );
    },
  );

  Widget _day(BuildContext context, DateTime day, {required bool roomy}) {
    final c = context.colors, status = statuses[dateKey(day)] ?? DayStatus.empty;
    final isSelected = day == selected, isToday = day == dateOnly(DateTime.now());
    final inMonth = day.month == month.month, missed = status.state == DayState.missed;
    final hasMoney = inMonth && money.contains(dateKey(day));
    final color = isToday
        ? c.accent
        : !inMonth
        ? c.faint
        : missed
        ? c.negative
        : c.text;
    return Padding(
      padding: const EdgeInsets.all(1.5),
      child: Semantics(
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
        child: Material(
          color: isSelected ? c.accentSoft : (inMonth ? c.surface : Colors.transparent),
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(8)),
            side: BorderSide(
              color: isSelected ? c.accent : (inMonth ? c.line : Colors.transparent),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onSelect(day),
            child: Padding(
              padding: EdgeInsets.fromLTRB(roomy ? 10 : 5, 5, roomy ? 10 : 5, 7),
              child: Column(
                children: [
                  Expanded(
                    child: Row(
                      mainAxisAlignment: roomy ? MainAxisAlignment.spaceBetween : MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${day.day}',
                              style: context.text.bodyMedium?.copyWith(
                                color: color,
                                fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        if (hasMoney)
                          Padding(
                            padding: const EdgeInsets.only(left: 2, top: 2),
                            child: Icon(Icons.payments_outlined, size: 11, color: c.warning),
                          ),
                        if (roomy && status.total > 0 && inMonth)
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${status.done}/${status.total}',
                                style: context.text.bodySmall?.copyWith(
                                  fontSize: 12,
                                  color: missed ? c.negative : c.muted,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (status.total > 0 && inMonth)
                    LinearProgressIndicator(
                      value: status.share,
                      minHeight: 4,
                      backgroundColor: c.lineStrong,
                      color: switch (status.state) {
                        DayState.completed => c.positive,
                        DayState.missed => c.negative,
                        _ => c.accent,
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
