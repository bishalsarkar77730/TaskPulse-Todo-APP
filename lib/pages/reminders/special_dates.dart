import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/special_dates.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import '../calendar/event_chip.dart';

String _date(Json entry) =>
    DateFormat('d MMMM').format(DateTime(2024, (entry['month'] as num).toInt(), (entry['day'] as num).toInt()));

class SpecialDatesSection extends StatelessWidget {
  const SpecialDatesSection({super.key});

  @override
  Widget build(BuildContext context) {
    final dates = SpecialDatesController(context.watch<AppDatabase>()), all = dates.all();
    final muted = context.text.bodySmall?.copyWith(color: context.colors.muted);
    final today = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Birthdays & anniversaries',
          trailing: TextButton.icon(
            onPressed: () => showSpecialDateForm(context),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add'),
          ),
        ),
        if (all.isEmpty)
          Text(
            'Add a birthday or anniversary to be reminded the day before and on the day, every year.',
            style: TextStyle(color: context.colors.muted),
          )
        else
          RowGroup(
            children: [
              for (final entry in all)
                ListTile(
                  key: ValueKey(('special', entry['id'])),
                  onTap: () => showSpecialDateForm(context, entry),
                  leading: _DateBadge(entry),
                  title: Text(specialTitle(entry)),
                  subtitle: Text(
                    [
                      _date(entry),
                      if (nextOccurrence(entry, today) case final next?) ...[
                        daysLeftText(
                          (next.difference(DateTime(today.year, today.month, today.day)).inHours / 24).round(),
                        ),
                        ?milestone(entry, next),
                      ],
                    ].join(' · '),
                    style: muted,
                  ),
                ),
            ],
          ),
        if (all.isNotEmpty) ...[
          const SizedBox(height: 10),
          RowGroup(
            children: [
              SwitchListTile(
                title: const Text('Remind me'),
                subtitle: const Text('At 9:00 the day before and on the day.'),
                value: dates.reminders,
                onChanged: dates.setReminders,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _DateBadge extends StatelessWidget {
  const _DateBadge(this.entry);
  final Json entry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final date = DateTime(2024, (entry['month'] as num).toInt(), (entry['day'] as num).toInt());
    return ExcludeSemantics(
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Container(
          width: 44,
          padding: const EdgeInsets.symmetric(vertical: 5),
          decoration: BoxDecoration(
            color: c.fill,
            borderRadius: BorderRadius.circular(Radii.control),
            border: Border.all(color: c.stroke),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                DateFormat('MMM').format(date).toUpperCase(),
                style: context.text.labelSmall?.copyWith(color: c.faint, fontSize: 9.5, letterSpacing: 0.8),
              ),
              Text('${date.day}', style: context.text.titleMedium?.copyWith(height: 1.1)),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showSpecialDateForm(BuildContext context, [Json? entry]) => showFormSheet<void>(
  context,
  title: entry == null ? 'Add birthday or anniversary' : 'Edit ${specialKinds[specialKind(entry)]!.toLowerCase()}',
  builder: (_) => [_SpecialDateForm(page: context, entry: entry)],
);

class _SpecialDateForm extends StatefulWidget {
  const _SpecialDateForm({required this.page, this.entry});
  final BuildContext page;
  final Json? entry;

  @override
  State<_SpecialDateForm> createState() => _SpecialDateFormState();
}

class _SpecialDateFormState extends State<_SpecialDateForm> {
  late final _dates = SpecialDatesController(context.read<AppDatabase>());
  late final Json _old = widget.entry ?? const {};
  late final _name = TextEditingController(text: '${_old['name'] ?? ''}');
  late final _year = TextEditingController(text: _old['year'] == null ? '' : '${_old['year']}');
  late String _kind = specialKind(_old);
  late int _month = (_old['month'] as num?)?.toInt() ?? DateTime.now().month;
  late int _day = (_old['day'] as num?)?.toInt() ?? DateTime.now().day;
  String? _nameError, _yearError;

  @override
  void dispose() {
    _name.dispose();
    _year.dispose();
    super.dispose();
  }

  int get _days => DateTime(2024, _month + 1, 0).day;

  Future<void> _save() async {
    final year = int.tryParse(_year.text.trim());
    setState(() {
      _nameError = _name.text.trim().isEmpty ? 'Give it a name.' : null;
      _yearError = _year.text.trim().isNotEmpty && (year == null || year < 1900 || year > DateTime.now().year)
          ? 'Enter a year like 1995, or leave it empty.'
          : null;
    });
    if (_nameError != null || _yearError != null) return;
    Navigator.pop(context);
    await _dates.save(
      id: widget.entry == null ? null : '${_old['id']}',
      name: _name.text,
      kind: _kind,
      month: _month,
      day: _day.clamp(1, _days),
      year: year,
    );
  }

  Future<void> _delete() async {
    Navigator.pop(context);
    final gone = await _dates.delete('${_old['id']}');
    if (gone == null || !widget.page.mounted) return;
    notify(widget.page, 'Deleted', action: 'Undo', onAction: () => _dates.restore(gone));
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.text.bodySmall?.copyWith(color: context.colors.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          'Name',
          child: TextField(
            controller: _name,
            autofocus: widget.entry == null,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(hintText: 'Riya', errorText: _nameError),
          ),
        ),
        Field(
          'Kind',
          child: Wrap(
            spacing: 8,
            children: [
              for (final MapEntry(:key, :value) in specialKinds.entries)
                ChoiceChip(label: Text(value), selected: key == _kind, onSelected: (_) => setState(() => _kind = key)),
            ],
          ),
        ),
        Field(
          'Date',
          child: Row(
            spacing: 10,
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<int>(
                  initialValue: _month,
                  isExpanded: true,
                  items: [
                    for (var m = 1; m <= 12; m++)
                      DropdownMenuItem(value: m, child: Text(DateFormat('MMMM').format(DateTime(2024, m)))),
                  ],
                  onChanged: (m) => setState(() {
                    _month = m!;
                    _day = _day.clamp(1, _days);
                  }),
                ),
              ),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<int>(
                  key: ValueKey(_month),
                  initialValue: _day.clamp(1, _days),
                  isExpanded: true,
                  items: [for (var d = 1; d <= _days; d++) DropdownMenuItem(value: d, child: Text('$d'))],
                  onChanged: (d) => setState(() => _day = d!),
                ),
              ),
            ],
          ),
        ),
        Field(
          'Year (optional)',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _year,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                decoration: InputDecoration(hintText: '1995', errorText: _yearError),
              ),
              const SizedBox(height: 6),
              Text(
                _kind == 'birthday'
                    ? 'With the year you see the age they turn.'
                    : 'With the year you see which anniversary it is.',
                style: muted,
              ),
            ],
          ),
        ),
        FilledButton(onPressed: _save, child: Text(widget.entry == null ? 'Add' : 'Save')),
        if (widget.entry != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextButton(
              onPressed: _delete,
              style: TextButton.styleFrom(minimumSize: const Size(0, 46), foregroundColor: context.colors.negative),
              child: const Text('Delete'),
            ),
          ),
      ],
    );
  }
}

class ComingUpCard extends StatelessWidget {
  const ComingUpCard({super.key});

  @override
  Widget build(BuildContext context) {
    final items = SpecialDatesController(context.watch<AppDatabase>()).comingUp();
    if (items.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Semantics(header: true, child: Text('Coming up', style: context.text.titleSmall)),
              for (final item in items)
                Row(
                  spacing: 12,
                  children: [
                    SoftIcon(
                      specialKind(item.entry) == 'birthday' ? Icons.cake_outlined : Icons.favorite_border,
                      size: 32,
                      iconSize: 17,
                      color: item.days == 0 ? c.accentText : c.text2,
                      background: item.days == 0 ? c.accentSoft : c.fill,
                    ),
                    Expanded(child: Text(comingUpText(item), style: context.text.bodyMedium)),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class SpecialDatesDay extends StatelessWidget {
  const SpecialDatesDay(this.day, {super.key, this.padding = EdgeInsets.zero});
  final DateTime day;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final entries = SpecialDatesController(context.watch<AppDatabase>()).on(day);
    if (entries.isEmpty) return const SizedBox.shrink();
    return EventChips(
      label: entries.length == 1 ? 'Celebrating' : 'Celebrating ${entries.length}',
      padding: padding,
      children: [
        for (final entry in entries)
          EventChip(
            icon: specialKind(entry) == 'birthday' ? Icons.cake_outlined : Icons.favorite_border,
            label: specialTitle(entry),
            detail: switch (milestone(entry, day)) {
              final text? => '${text[0].toUpperCase()}${text.substring(1)}',
              null => null,
            },
            onTap: () => showSpecialDateForm(context, entry),
          ),
      ],
    );
  }
}
