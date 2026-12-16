import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/tasks.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import 'end_early_page.dart';
import 'history_page.dart';
import 'labels.dart';
import 'mode_editor_page.dart';
import 'permission_rows.dart';
import 'summary.dart';

void _open(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

TextStyle _muted(BuildContext context) => TextStyle(color: context.colors.muted);

class WorkModePage extends StatelessWidget {
  const WorkModePage({super.key});

  Future<void> _addMode(BuildContext context, WorkMode work, [FocusMode? from]) async {
    final added = await work.add(from: from);
    if (context.mounted) _open(context, ModeEditorPage(added.id));
  }

  Future<void> _delete(BuildContext context, WorkMode work, FocusMode mode) async {
    final on = work.active?.mode.id == mode.id;
    final sure = await confirm(
      context,
      title: 'Delete ${mode.name}?',
      message: on ? 'It is on now and will be turned off.' : 'Its apps, people and times are removed.',
      action: 'Delete',
      destructive: true,
    );
    if (!sure || !context.mounted) return;
    if (on && !await endWorkMode(context, work)) return;
    await work.delete(mode);
  }

  Future<void> _addTile(BuildContext context, WorkMode work) async {
    final result = await work.addTile();
    if (!context.mounted || result == 'refused') return;
    notify(
      context,
      result == 'added'
          ? 'Work mode is in your quick settings'
          : 'Swipe down twice from the top, tap the pencil, then drag Work mode up',
    );
  }

  @override
  Widget build(BuildContext context) {
    final work = context.watch<WorkMode>();
    return SummaryHost(
      child: Scaffold(
        appBar: AppBar(title: const Text('Work mode')),
        body: PageBody(
          children: [
            if (work.isOn) _Running(work) else _Start(work),
            if (!work.isAndroid) const _IphoneHelp(),
            if (work.isAndroid && !work.supported) ...[
              const SizedBox(height: 16),
              const _Info('Silencing apps needs Android 8 or later. The timer, breaks and history work on this phone.'),
            ],
            const SectionTitle('Modes'),
            RowGroup(
              children: [
                for (final m in work.modes)
                  ListTile(
                    contentPadding: const EdgeInsets.only(left: 16, right: 4),
                    title: Text(m.name),
                    subtitle: Text(_about(work, m), style: _muted(context)),
                    trailing: PopupMenuButton<void>(
                      tooltip: 'Options for ${m.name}',
                      itemBuilder: (_) => [
                        PopupMenuItem(onTap: () => _addMode(context, work, m), child: const Text('Duplicate')),
                        PopupMenuItem(
                          enabled: work.modes.length > 1,
                          onTap: () => _delete(context, work, m),
                          child: const Text('Delete'),
                        ),
                      ],
                    ),
                    onTap: () => _open(context, ModeEditorPage(m.id)),
                  ),
                ListTile(
                  title: const Text('Add a mode'),
                  trailing: const Padding(padding: EdgeInsets.only(right: 12), child: Icon(Icons.add)),
                  contentPadding: const EdgeInsets.only(left: 16, right: 4),
                  onTap: () => _addMode(context, work),
                ),
              ],
            ),
            const SectionTitle('Focused time'),
            const FocusTotals(),
            const SizedBox(height: 10),
            RowGroup(
              children: [
                ListTile(
                  leading: const Icon(Icons.history),
                  title: const Text('History'),
                  trailing: Icon(Icons.chevron_right, size: 20, color: context.colors.faint),
                  onTap: () => _open(context, const WorkHistoryPage()),
                ),
                if (work.supported)
                  ListTile(
                    leading: const Icon(Icons.dashboard_customize_outlined),
                    title: const Text('Add to quick settings'),
                    subtitle: Text('Turn it on and off from the top of the screen', style: _muted(context)),
                    onTap: () => _addTile(context, work),
                  ),
              ],
            ),
            if (work.supported) const _WhatItDoes(),
          ],
        ),
      ),
    );
  }

  static String _about(WorkMode work, FocusMode m) {
    final parts = [
      sentence(lengthLabel(m)),
      if (work.supported) m.apps.isEmpty ? 'no apps chosen' : count(m.apps.length, 'app'),
      if (work.supported && m.people.isNotEmpty) count(m.people.length, 'person', 'people'),
      if (m.breaks) 'with breaks',
    ].join(', ');
    return [
      parts,
      if (work.supported)
        for (final s in m.schedules) '${daysLabel(s.days)}, ${timesLabel(s)}',
      if (work.needsCallAccess(m) || work.needsPauseAccess(m)) 'Needs attention: a permission is missing',
    ].join('\n');
  }
}

class _Info extends StatelessWidget {
  const _Info(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Text(text, style: _muted(context)),
    ),
  );
}

class _Start extends StatefulWidget {
  const _Start(this.work);
  final WorkMode work;

  @override
  State<_Start> createState() => _StartState();
}

class _StartState extends State<_Start> with AutomaticKeepAliveClientMixin {
  FocusTask? _task;

  @override
  bool get wantKeepAlive => true;

  Future<void> _chooseTask(List<FocusTask> tasks) async {
    final picked = await showFormSheet<({FocusTask? task})>(
      context,
      title: 'Work on',
      builder: (context) => [
        RowGroup(
          children: [
            for (final t in tasks) ListTile(title: Text(t.text), onTap: () => Navigator.pop(context, (task: t))),
            ListTile(
              title: Text('No task', style: _muted(context)),
              onTap: () => Navigator.pop(context, (task: null)),
            ),
          ],
        ),
      ],
    );
    if (picked != null && mounted) setState(() => _task = picked.task);
  }

  Future<void> _start() async {
    final work = widget.work, mode = work.mode;
    final result = await work.start(task: _task);
    if (!mounted) return;
    if (result == StartResult.timePassed) {
      notify(context, '${minuteClock(mode.until!)} has passed. Choose when ${mode.name} should end.');
      _open(context, ModeEditorPage(mode.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final work = widget.work, mode = work.mode, db = context.watch<AppDatabase>();
    final date = today();
    final tasks = <FocusTask>[
      if (db.userId != null)
        for (final t in TaskController(db).day(date))
          if (t['completed'] != true) (date: date, id: '${t['id']}', text: '${t['text']}'),
    ];
    final task = tasks.where((t) => t.id == _task?.id).firstOrNull;
    if (task == null) _task = null;
    final setUp = work.supported && !work.isReady(mode);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          work.supported
              ? 'One tap keeps the apps you choose quiet for a while. People you choose still get through.'
              : 'A timer for working without interruption, with breaks and a history.',
          style: _muted(context),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final m in work.modes)
              ChoiceChip(label: Text(m.name), selected: m.id == mode.id, onSelected: (_) => work.choose(m)),
          ],
        ),
        const SizedBox(height: 12),
        if (setUp)
          _SetUp(work, mode)
        else ...[
          if (tasks.isNotEmpty) ...[
            RowGroup(
              children: [
                ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(task?.text ?? 'Choose a task to work on', maxLines: 4, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    task == null ? 'Optional' : 'You are asked about it at the end',
                    style: _muted(context),
                  ),
                  trailing: Icon(Icons.chevron_right, size: 20, color: context.colors.faint),
                  onTap: () => _chooseTask(tasks),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          FilledButton(onPressed: _start, child: Text('Turn on ${mode.name} ${lengthLabel(mode)}')),
        ],
      ],
    );
  }
}

class _SetUp extends StatelessWidget {
  const _SetUp(this.work, this.mode);
  final WorkMode work;
  final FocusMode mode;

  @override
  Widget build(BuildContext context) {
    final muted = _muted(context), access = work.hasAccess;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(access ? 'Choose the apps to silence' : 'Allow notification access', style: context.text.titleMedium),
            const SizedBox(height: 6),
            Text(
              access
                  ? 'Which apps should stay quiet during ${mode.name}? You can change them at any time.'
                  : 'To hold notifications, TaskPulse needs Android\'s permission to read them. While Work mode is on it '
                        'looks at which app a notification is from and who sent it, and at the text only if you add '
                        'urgent words. This happens in the phone\'s memory. Only how many were held is kept; nothing is sent.',
              style: muted,
            ),
            const SizedBox(height: 14),
            if (access)
              FilledButton(onPressed: () => openAppChoice(context, work, mode.id), child: const Text('Choose apps'))
            else ...[
              FilledButton(onPressed: work.openAccessSettings, child: const Text('Open Android settings')),
              RestrictedNote(work),
            ],
          ],
        ),
      ),
    );
  }
}

class _Running extends StatelessWidget {
  const _Running(this.work);
  final WorkMode work;

  @override
  Widget build(BuildContext context) {
    final active = work.active!, phase = work.phase!, now = work.now(), muted = _muted(context);
    final held = work.heldCounts, name = active.mode.name;
    final String title, detail;
    if (phase.resting) {
      title = 'Break until ${clock(phase.until)}';
      detail = phase.until == active.end ? '$name ends then.' : 'Then back to $name until ${clock(active.end)}.';
    } else {
      title = '$name until ${clock(active.end)}';
      detail =
          '${leftLabel(active.end.difference(now))} left'
          '${active.mode.breaks && phase.until != active.end ? ', next break at ${clock(phase.until)}' : ''}';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (work.needsAttention) ...[
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PermissionRow(
                  title: 'Apps aren\'t being silenced',
                  reason: work.hasAccess
                      ? 'Android has stopped TaskPulse in the background. Open the settings, turn notification access off '
                            'and on again, and let TaskPulse run without battery limits.'
                      : 'Notification access was turned off. Allow it again to silence apps.',
                  onTap: work.openAccessSettings,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleLarge),
                const SizedBox(height: 4),
                Text(detail, style: muted),
                if (active.scheduled) Text('Turned on by its schedule.', style: muted),
                if (active.task case final task?) ...[
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(Icons.check_circle_outline, size: 18, color: context.colors.accent),
                      ),
                      Expanded(child: Text(task.text)),
                    ],
                  ),
                ],
                if (work.supported) ...[
                  const SizedBox(height: 12),
                  Text(held.isEmpty ? 'Nothing held so far.' : 'Held so far: ${heldLabel(held)}', style: muted),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (phase.resting && phase.until != active.end)
                      FilledButton(onPressed: work.skipBreak, child: const Text('End the break')),
                    if (phase.resting && phase.until != active.end)
                      OutlinedButton(onPressed: () => work.extendBreak(5), child: const Text('5 more minutes')),
                    if (!phase.resting && !active.scheduled)
                      OutlinedButton(onPressed: () => work.extend(15), child: const Text('Add 15 min')),
                    OutlinedButton(onPressed: () => endWorkMode(context, work), child: Text('Turn off $name')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _IphoneHelp extends StatelessWidget {
  const _IphoneHelp();

  static const _steps = [
    'Open Settings, then Focus, then Work.',
    'Under Allow Notifications, choose the people and apps that may still reach you.',
    'To turn it on, open Control Center, tap Focus, then the three dots next to Work, and choose how long.',
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionTitle('Silencing apps on iPhone'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              const Text('Apple doesn\'t let an app silence other apps. Your iPhone\'s own Focus does it well:'),
              for (final (i, step) in _steps.indexed)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    Text('${i + 1}.', style: context.text.titleSmall?.copyWith(color: context.colors.accent)),
                    Expanded(child: Text(step)),
                  ],
                ),
              Text('Turn on both, and TaskPulse keeps the time, breaks and history.', style: _muted(context)),
            ],
          ),
        ),
      ),
    ],
  );
}

class _WhatItDoes extends StatelessWidget {
  const _WhatItDoes();

  static const _facts = [
    (
      Icons.notifications_paused_outlined,
      'Notifications are held, not deleted. They come back at the next break or at the end.',
    ),
    (
      Icons.volume_up_outlined,
      'Android hands a notification over just after it arrives, so a very short sound or flash is possible.',
    ),
    (Icons.phone_outlined, 'Calls ring unless you silence phone calls in a mode. WhatsApp calls always ring.'),
    (Icons.alarm, 'Alarms, music and TaskPulse\'s own reminders aren\'t affected.'),
    (Icons.lock_outline, 'What is in your notifications is never saved or sent. Only numbers are kept.'),
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionTitle('Good to know'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            spacing: 12,
            children: [
              for (final (icon, text) in _facts)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Icon(icon, size: 20, color: context.colors.muted),
                    Expanded(child: Text(text, style: _muted(context))),
                  ],
                ),
            ],
          ),
        ),
      ),
    ],
  );
}
