import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/tasks.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import '../settings/rows.dart';
import 'end_early_page.dart';
import 'focus_ring.dart';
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
    final work = context.watch<WorkMode>(), c = context.colors;
    return SummaryHost(
      child: Scaffold(
        body: PageBody(
          bar: GlassAppBar(title: const Text('Work mode')),
          padding: const EdgeInsets.fromLTRB(Space.page, 4, Space.page, 48),
          children: [
            if (work.isOn) _Running(work) else _Start(work),
            if (!work.isAndroid) const _IphoneHelp(),
            if (work.isAndroid && !work.supported) ...[
              const SizedBox(height: 16),
              const _Info('Silencing apps needs Android 8 or later. The timer, breaks and history work on this phone.'),
            ],
            SettingsGroup(
              title: 'Modes',
              inset: 16,
              children: [
                for (final m in work.modes)
                  ListTile(
                    contentPadding: const EdgeInsets.only(left: 16, right: 4),
                    title: Text(m.name),
                    subtitle: Text(_about(work, m)),
                    trailing: PopupMenuButton<void>(
                      tooltip: 'Options for ${m.name}',
                      icon: Icon(Icons.more_horiz, color: c.text2),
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
                  leading: Icon(Icons.add, color: c.accentText),
                  title: Text('Add a mode', style: TextStyle(color: c.accentText)),
                  onTap: () => _addMode(context, work),
                ),
              ],
            ),
            const GroupLabel('Focused time'),
            const FocusTotals(),
            const SizedBox(height: 12),
            SettingsGroup(
              children: [
                SettingsRow(
                  Icons.history,
                  'History',
                  opens: true,
                  onTap: () => _open(context, const WorkHistoryPage()),
                ),
                if (work.supported)
                  SettingsRow(
                    Icons.dashboard_customize_outlined,
                    'Add to quick settings',
                    detail: 'Turn it on and off from the top of the screen',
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
  Widget build(BuildContext context) => Callout(icon: Icons.info_outline, text: text);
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
        SettingsGroup(
          inset: 16,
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
    final setUp = work.supported && !work.isReady(mode), c = context.colors;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              work.supported
                  ? 'One tap keeps the apps you choose quiet for a while. People you choose still get through.'
                  : 'A timer for working without interruption, with breaks and a history.',
              style: _muted(context),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in work.modes)
                  ChoiceChip(label: Text(m.name), selected: m.id == mode.id, onSelected: (_) => work.choose(m)),
              ],
            ),
            const SizedBox(height: 20),
            if (setUp)
              _SetUp(work, mode)
            else ...[
              Center(
                child: FocusRing(
                  size: 184,
                  share: 0,
                  child: SizedBox(
                    width: 136,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        children: [
                          Text(
                            mode.until == null ? mode.name : '${mode.name} until',
                            style: context.text.labelMedium?.copyWith(color: c.text2),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            mode.until == null ? minutesLabel(mode.minutes) : minuteClock(mode.until!),
                            style: context.text.displaySmall?.copyWith(fontSize: 32, letterSpacing: -.8),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              if (tasks.isNotEmpty) ...[
                Material(
                  color: c.fill,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Radii.control),
                    side: BorderSide(color: c.stroke),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.only(left: 14, right: 10),
                    horizontalTitleGap: 12,
                    leading: Icon(
                      task == null ? Icons.radio_button_unchecked : Icons.check_circle_outline,
                      color: task == null ? c.text2 : c.accentText,
                    ),
                    title: Text(task?.text ?? 'Choose a task to work on', maxLines: 4, overflow: TextOverflow.ellipsis),
                    subtitle: Text(task == null ? 'Optional' : 'You are asked about it at the end'),
                    trailing: const Chevron(),
                    onTap: () => _chooseTask(tasks),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              FilledButton(onPressed: _start, child: Text('Turn on ${mode.name} ${lengthLabel(mode)}')),
            ],
          ],
        ),
      ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: SoftIcon(access ? Icons.apps : Icons.notifications_paused_outlined, size: 52, iconSize: 24)),
        const SizedBox(height: 14),
        Text(
          access ? 'Choose the apps to silence' : 'Allow notification access',
          style: context.text.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          access
              ? 'Which apps should stay quiet during ${mode.name}? You can change them at any time.'
              : 'To hold notifications, TaskPulse needs Android\'s permission to read them. While Work mode is on it '
                    'looks at which app a notification is from and who sent it, and at the text only if you add '
                    'urgent words. This happens in the phone\'s memory. Only how many were held is kept; nothing is sent.',
          style: muted,
          textAlign: access ? TextAlign.center : TextAlign.start,
        ),
        const SizedBox(height: 18),
        if (access)
          FilledButton(onPressed: () => openAppChoice(context, work, mode.id), child: const Text('Choose apps'))
        else ...[
          FilledButton(onPressed: work.openAccessSettings, child: const Text('Open Android settings')),
          RestrictedNote(work),
        ],
      ],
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
      detail = active.mode.breaks && phase.until != active.end ? 'Take the next break at ${clock(phase.until)}.' : '';
    }
    final c = context.colors, left = (phase.resting ? phase.until : active.end).difference(now);
    final breakButtons = phase.resting && phase.until != active.end;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (work.needsAttention) ...[
          Card(
            child: PermissionRow(
              title: 'Apps aren\'t being silenced',
              reason: work.hasAccess
                  ? 'Android has stopped TaskPulse in the background. Open the settings, turn notification access off '
                        'and on again, and let TaskPulse run without battery limits.'
                  : 'Notification access was turned off. Allow it again to silence apps.',
              onTap: work.openAccessSettings,
            ),
          ),
          const SizedBox(height: 12),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: FocusRing(
                    size: 200,
                    share: active.share(now),
                    child: SizedBox(
                      width: 148,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          children: [
                            if (phase.resting) ...[
                              Icon(Icons.coffee_outlined, size: 20, color: c.text2),
                              const SizedBox(height: 4),
                            ],
                            Text(
                              leftLabel(left),
                              style: context.text.displaySmall?.copyWith(fontSize: 32, letterSpacing: -.8),
                            ),
                            Text('left', style: context.text.labelMedium?.copyWith(color: c.text2)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Text(title, style: context.text.titleLarge, textAlign: TextAlign.center),
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(detail, style: muted, textAlign: TextAlign.center),
                ],
                if (active.scheduled) Text('Turned on by its schedule.', style: muted, textAlign: TextAlign.center),
                if (active.task case final task?) ...[
                  const SizedBox(height: 14),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
                      decoration: BoxDecoration(
                        color: c.fill,
                        borderRadius: BorderRadius.circular(Radii.pill),
                        border: Border.all(color: c.stroke),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [
                          Icon(Icons.check_circle_outline, size: 18, color: c.accentText),
                          Flexible(child: Text(task.text)),
                        ],
                      ),
                    ),
                  ),
                ],
                if (work.supported) ...[
                  const SizedBox(height: 12),
                  Text(
                    held.isEmpty ? 'Nothing held so far.' : 'Held so far: ${heldLabel(held)}',
                    style: context.text.bodySmall?.copyWith(color: c.faint, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (breakButtons) FilledButton(onPressed: work.skipBreak, child: const Text('End the break')),
                    if (breakButtons)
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
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const GroupLabel('Silencing apps on iPhone'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                const Text('Apple doesn\'t let an app silence other apps. Your iPhone\'s own Focus does it well:'),
                for (final (i, step) in _steps.indexed)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: c.accentSoft),
                        child: Text(
                          '${i + 1}',
                          style: context.text.labelMedium?.copyWith(color: c.accentText, fontWeight: FontWeight.w600),
                        ),
                      ),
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
      const GroupLabel('Good to know'),
      Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 18, 16),
          child: Column(
            spacing: 14,
            children: [
              for (final (icon, text) in _facts)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Icon(icon, size: 20, color: context.colors.faint),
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
