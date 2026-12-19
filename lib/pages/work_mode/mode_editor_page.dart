import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import '../settings/rows.dart';
import 'app_picker_page.dart';
import 'labels.dart';
import 'permission_rows.dart';
import 'schedule_sheet.dart';

class ModeEditorPage extends StatefulWidget {
  const ModeEditorPage(this.id, {super.key});
  final String id;

  @override
  State<ModeEditorPage> createState() => _ModeEditorPageState();
}

class _ModeEditorPageState extends State<ModeEditorPage> {
  @override
  void initState() {
    super.initState();
    final work = context.read<WorkMode>();
    if (work.supported && work.apps == null) work.listApps().ignore();
  }

  Future<void> _rename(WorkMode work, FocusMode mode) async {
    final name = await askText(context, title: 'Name', label: 'Name of the mode', initial: mode.name, maxLength: 60);
    if (name != null) await work.save(mode.copyWith(name: name));
  }

  @override
  Widget build(BuildContext context) {
    final work = context.watch<WorkMode>(), mode = work.modeById(widget.id);
    if (mode == null) return const Scaffold();
    return Scaffold(
      body: PageBody(
        bar: GlassAppBar(
          title: Text(mode.name),
          actions: [
            IconButton(tooltip: 'Rename', icon: const Icon(Icons.edit_outlined), onPressed: () => _rename(work, mode)),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, 48),
        children: [
          _Length(work, mode),
          if (work.supported) ...[
            _Apps(work, mode),
            _People(work, mode),
            _Schedules(work, mode),
            _Urgent(work, mode),
            _Calls(work, mode),
            _Paused(work, mode),
          ],
          _Breaks(work, mode),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => GroupNote(text);
}

class _Length extends StatelessWidget {
  const _Length(this.work, this.mode);
  final WorkMode work;
  final FocusMode mode;

  static const _choices = [30, 60, 120, 240];

  Future<void> _custom(BuildContext context) async {
    final minutes = await askMinutes(context, title: 'How long', initial: mode.minutes, min: 1, max: 1440);
    if (minutes != null) await work.save(mode.copyWith(minutes: minutes, until: () => null));
  }

  Future<void> _until(BuildContext context) async {
    final picked = await askTime(context, mode.until ?? 18 * 60);
    if (picked != null) await work.save(mode.copyWith(until: () => picked));
  }

  @override
  Widget build(BuildContext context) {
    final fixed = mode.until == null, custom = fixed && !_choices.contains(mode.minutes);
    Widget chip(String label, bool selected, VoidCallback onTap) =>
        ChoiceChip(label: Text(label), selected: selected, onSelected: (_) => onTap());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const GroupLabel('How long', top: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in _choices)
              chip(
                minutesLabel(m),
                fixed && mode.minutes == m,
                () => work.save(mode.copyWith(minutes: m, until: () => null)),
              ),
            chip(custom ? minutesLabel(mode.minutes) : 'Other', custom, () => _custom(context)),
            chip(fixed ? 'Until a time' : 'Until ${minuteClock(mode.until!)}', !fixed, () => _until(context)),
          ],
        ),
        if (work.active?.mode.id == mode.id) const _Note('A new length counts from the next time you turn it on.'),
      ],
    );
  }
}

class _AppsRow extends StatelessWidget {
  const _AppsRow({required this.apps, required this.onTap, this.detail});
  final Set<String> apps;
  final VoidCallback onTap;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final work = context.watch<WorkMode>();
    final names = [for (final id in apps) ?work.app(id)?.name]..sort();
    final label = apps.isEmpty
        ? 'None yet'
        : names.isEmpty
        ? count(apps.length, 'app')
        : '${names.take(3).join(', ')}${apps.length > 3 ? ' and ${apps.length - 3} more' : ''}';
    return ListTile(
      leading: const Icon(Icons.apps),
      title: const Text('Choose apps'),
      subtitle: Text(detail ?? label),
      trailing: const Chevron(),
      onTap: onTap,
    );
  }
}

void openAppChoice(BuildContext context, WorkMode work, String modeId) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => AppPickerPage(
      title: 'Apps to silence',
      selected: work.modeById(modeId)!.apps,
      onChanged: (apps) => work.save(work.modeById(modeId)!.copyWith(apps: apps)),
    ),
  ),
);

class _Apps extends StatelessWidget {
  const _Apps(this.work, this.mode);
  final WorkMode work;
  final FocusMode mode;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SettingsGroup(
        title: 'Silenced apps',
        note: 'Their notifications are held and come back at the next break or at the end.',
        children: [_AppsRow(apps: mode.apps, onTap: () => openAppChoice(context, work, mode.id))],
      ),
    ],
  );
}

class _People extends StatelessWidget {
  const _People(this.work, this.mode);
  final WorkMode work;
  final FocusMode mode;

  Future<void> _add(Person? person) async {
    if (person == null) return;
    final current = work.modeById(mode.id)!, name = person.name.toLowerCase();
    if (current.people.any((p) => p.name.toLowerCase() == name)) return;
    await work.save(current.copyWith(people: [...current.people, person]));
    if (current.quietCalls) await work.findPhones();
  }

  Future<void> _type(BuildContext context) async {
    final name = await askText(
      context,
      title: 'Add a person',
      label: 'Name, exactly as the messaging app shows it',
      maxLength: 200,
    );
    if (name != null) await _add((name: name, phones: const []));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SettingsGroup(
        title: 'People who still get through',
        note:
            'The name must match what the messaging app shows. In a group, the person who wrote counts, '
            'not the group\'s name.',
        children: [
          for (final p in mode.people)
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(p.name),
              subtitle: mode.quietCalls && work.canReadContacts && p.phones.isEmpty
                  ? const Text('No saved number: calls stay silent')
                  : null,
              trailing: IconButton(
                tooltip: 'Remove ${p.name}',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => work.save(mode.copyWith(people: [...mode.people]..remove(p))),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.contacts_outlined),
            title: const Text('Add from contacts'),
            onTap: () async => _add(await work.pickContact()),
          ),
          ListTile(
            leading: const Icon(Icons.keyboard_outlined),
            title: const Text('Type a name'),
            onTap: () => _type(context),
          ),
        ],
      ),
    ],
  );
}

class _Schedules extends StatelessWidget {
  const _Schedules(this.work, this.mode);
  final WorkMode work;
  final FocusMode mode;

  Future<void> _edit(BuildContext context, [int? index]) async {
    final edited = await editSchedule(context, index == null ? null : mode.schedules[index]);
    if (edited == null) return;
    final list = [...mode.schedules];
    index == null ? list.add(edited) : list[index] = edited;
    await work.save(mode.copyWith(schedules: list));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SettingsGroup(
        title: 'Schedule',
        children: [
          for (final (i, s) in mode.schedules.indexed)
            ListTile(
              leading: const Icon(Icons.schedule),
              title: Text(daysLabel(s.days)),
              subtitle: Text(timesLabel(s)),
              trailing: IconButton(
                tooltip: 'Remove this time',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => work.save(mode.copyWith(schedules: [...mode.schedules]..removeAt(i))),
              ),
              onTap: () => _edit(context, i),
            ),
          ListTile(
            leading: Icon(Icons.add, color: context.colors.accentText),
            title: Text('Add a time', style: TextStyle(color: context.colors.accentText)),
            subtitle: const Text('Turns on by itself'),
            onTap: () => _edit(context),
          ),
        ],
      ),
    ],
  );
}

class _Urgent extends StatelessWidget {
  const _Urgent(this.work, this.mode);
  final WorkMode work;
  final FocusMode mode;

  Future<void> _add(BuildContext context) async {
    final word = await askText(context, title: 'Add a word', label: 'Word or phrase, such as "urgent"', maxLength: 60);
    if (word == null || mode.urgentWords.any((w) => w.toLowerCase() == word.toLowerCase())) return;
    await work.save(mode.copyWith(urgentWords: [...mode.urgentWords, word]));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SettingsGroup(
        title: 'Urgent messages',
        children: [
          for (final word in mode.urgentWords)
            ListTile(
              leading: const Icon(Icons.priority_high),
              title: Text(word),
              trailing: IconButton(
                tooltip: 'Remove $word',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => work.save(mode.copyWith(urgentWords: [...mode.urgentWords]..remove(word))),
              ),
            ),
          ListTile(
            leading: Icon(Icons.add, color: context.colors.accentText),
            title: Text('Add a word', style: TextStyle(color: context.colors.accentText)),
            subtitle: const Text('Messages with it get through'),
            onTap: () => _add(context),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.repeat),
            title: const Text('Someone keeps trying'),
            subtitle: Text(
              'The third message within 5 minutes gets through'
              '${mode.quietCalls ? ', and a second call within 3 minutes' : ''}.',
            ),
            value: mode.repeated,
            onChanged: (on) => work.save(mode.copyWith(repeated: on)),
          ),
        ],
      ),
      if (mode.urgentWords.isNotEmpty || mode.repeated)
        _Note(
          'To find them, TaskPulse looks at new messages of the silenced apps in this phone\'s memory. '
          'It never saves or sends them. '
          '${work.version >= 30 ? 'It can take some seconds until a message gets through.' : 'On this version of Android only the first message of a chat can get through.'}',
        ),
    ],
  );
}

class _Calls extends StatelessWidget {
  const _Calls(this.work, this.mode);
  final WorkMode work;
  final FocusMode mode;

  Future<void> _allowContacts(BuildContext context) async {
    if (await work.askForContacts() || !context.mounted) return;
    notify(
      context,
      'TaskPulse can\'t read contacts yet',
      action: 'App info',
      onAction: () => work.openSettings(PhoneScreen.app),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (work.version < 29) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsGroup(
          title: 'Phone calls',
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.phone_outlined),
              title: const Text('Silence phone calls'),
              subtitle: Text(
                mode.quietCalls
                    ? 'Calls of people who aren\'t chosen make no sound. They still appear as missed.'
                    : 'Off: all calls ring.',
              ),
              value: mode.quietCalls,
              onChanged: (on) async {
                await work.save(mode.copyWith(quietCalls: on));
                if (on) await work.findPhones();
              },
            ),
            if (mode.quietCalls && !work.screensCalls)
              PermissionRow(
                title: 'Let TaskPulse check calls',
                reason:
                    'Android asks TaskPulse about each call, to ring or stay silent. Only one app can have this role.',
                onTap: work.askToScreenCalls,
              ),
            if (mode.quietCalls && !work.canReadContacts)
              PermissionRow(
                title: 'Allow contacts',
                reason:
                    'Without it Android lets all saved contacts ring. TaskPulse keeps only the numbers of the people '
                    'you chose, on this phone.',
                onTap: () => _allowContacts(context),
              ),
          ],
        ),
        if (mode.quietCalls)
          const _Note(
            'Emergency numbers are never silenced. Calls in WhatsApp and similar apps can\'t be silenced: '
            'they ring as always.',
          ),
      ],
    );
  }
}

class _Paused extends StatelessWidget {
  const _Paused(this.work, this.mode);
  final WorkMode work;
  final FocusMode mode;

  void _choose(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AppPickerPage(
        title: 'Apps to pause',
        selected: mode.blockApps ?? mode.apps,
        pausing: true,
        onChanged: (apps) => work.save(work.modeById(mode.id)!.copyWith(blockApps: () => apps)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SettingsGroup(
        title: 'Paused apps',
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.pause_circle_outline),
            title: const Text('Pause apps'),
            subtitle: const Text('Opening one shows a notice. You can still open it for 5 minutes.'),
            value: mode.blocks,
            onChanged: (on) => work.save(mode.copyWith(blocks: on)),
          ),
          if (mode.blocks) ...[
            _AppsRow(
              apps: mode.paused,
              detail: mode.blockApps == null ? 'The silenced apps' : null,
              onTap: () => _choose(context),
            ),
            if (!work.hasUsageAccess)
              PermissionRow(
                title: 'Allow usage access',
                reason: 'Shows TaskPulse which app is open. It looks only while this mode is on, and keeps nothing.',
                onTap: () => work.openSettings(PhoneScreen.usage),
              ),
            if (!work.hasOverlay)
              PermissionRow(
                title: 'Allow display over other apps',
                reason: 'Lets TaskPulse show the notice over a paused app.',
                onTap: () => work.openSettings(PhoneScreen.overlay),
              ),
          ],
        ],
      ),
      if (mode.blocks) ...[
        if (work.needsPauseAccess(mode)) RestrictedNote(work),
        const _Note(
          'A paused app shows how long it stays closed. The phone, text messages, settings, home screen and keyboard are never paused.',
        ),
      ],
    ],
  );
}

class _Breaks extends StatelessWidget {
  const _Breaks(this.work, this.mode);
  final WorkMode work;
  final FocusMode mode;

  @override
  Widget build(BuildContext context) {
    Widget row(IconData icon, String title, int minutes, int min, int max, FocusMode Function(int) change) =>
        SettingsRow(
          icon,
          title,
          value: minutesLabel(minutes),
          opens: true,
          onTap: () async {
            final picked = await askMinutes(context, title: title, initial: minutes, min: min, max: max);
            if (picked != null) await work.save(change(picked));
          },
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsGroup(
          title: 'Breaks',
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.coffee_outlined),
              title: const Text('Take breaks'),
              subtitle: Text(
                work.supported
                    ? 'During a break nothing is held, and held notifications come back.'
                    : 'Work and rest take turns until the end.',
              ),
              value: mode.breaks,
              onChanged: (on) => work.save(mode.copyWith(breaks: on)),
            ),
            if (mode.breaks) ...[
              row(Icons.timer_outlined, 'Work for', mode.work, 5, 240, (m) => mode.copyWith(work: m)),
              row(Icons.self_improvement, 'Rest for', mode.rest, 1, 120, (m) => mode.copyWith(rest: m)),
            ],
          ],
        ),
      ],
    );
  }
}
