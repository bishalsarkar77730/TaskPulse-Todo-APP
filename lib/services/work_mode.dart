/// Work mode: one tap keeps the chosen apps quiet for a while, except for
/// chosen people. Settings belong to this phone and aren't synced; only what
/// is on now may be shared with the computer, through [WorkMode.shared].
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../models/database.dart';
import '../models/merge.dart';
import 'work_platform.dart';
import 'work_session.dart';

export 'work_session.dart';

enum StartResult {
  on,

  /// No notification access, or no apps chosen.
  needsSetup,

  /// The mode ends at a time that has passed.
  timePassed,
}

/// The screens of the phone's settings that Work mode sends people to.
enum PhoneScreen { access, usage, overlay, app }

class PhoneApp {
  const PhoneApp({required this.id, required this.name, this.icon, this.canPause = true});
  final String id, name;

  /// A small PNG.
  final Uint8List? icon;

  /// False for the phone, settings, home screen and keyboard.
  final bool canPause;
}

class WorkMode extends ChangeNotifier {
  WorkMode(AppDatabase db, {WorkPlatform? platform, this.now = DateTime.now})
      : _platform = platform ??
            (defaultTargetPlatform == TargetPlatform.android
                ? AndroidWork()
                : LocalWork(read: () => db.setting(_key), write: (state) => db.setSetting(_key, state))) {
    _platform.onChanged = refresh;
    _lifecycle = AppLifecycleListener(onResume: refresh);
    refresh();
  }

  static const _key = 'work_mode_phone'; // sync keeps what is shared under 'work_mode'

  final WorkPlatform _platform;
  final DateTime Function() now;
  late final AppLifecycleListener _lifecycle;

  Json _state = const {};
  bool _disposed = false;
  Timer? _repaint, _connecting;

  // ── state ────────────────────────────────────────────────────────────

  /// False until the state was read once.
  bool get loaded => _state.isNotEmpty;

  /// An Android phone, where apps can be silenced; not on the iPhone.
  bool get isAndroid => _platform.silences;

  /// Whether Work mode can silence apps here. Android 8 and later can.
  bool get supported => isAndroid && _state['supported'] != false;

  /// Android's API level; 0 elsewhere.
  int get version => (_state['version'] as num?)?.toInt() ?? 0;

  bool get hasAccess => _state['access'] == true;
  bool get screensCalls => _state['role'] == true;
  bool get canReadContacts => _state['contacts'] == true;
  bool get hasUsageAccess => _state['usage'] == true;
  bool get hasOverlay => _state['overlay'] == true;

  /// Whether held notifications come back at once when it is turned off.
  bool get returnsEarly => _state['returnsEarly'] == true;

  List<FocusMode> modes = presets;

  /// The last used one, which a tap turns on.
  FocusMode get mode => modeById('${_state['lastMode']}') ?? modes.first;
  FocusMode? modeById(String id) => modes.where((m) => m.id == id).firstOrNull;

  ActiveBlock? _active;

  /// What is on now, started by the user or by a schedule.
  ActiveBlock? get active => _active != null && now().isBefore(_active!.end) ? _active : null;
  bool get isOn => active != null;
  DateTime? get endsAt => active?.end;
  Phase? get phase => active?.phase(now());

  /// Held since it was turned on, by the app's name.
  Map<String, int> get heldCounts =>
      {for (final e in (_state['held'] as Map? ?? const {}).entries) '${e.key}': (e.value as num).toInt()};

  /// What was just over and hasn't been looked at.
  WorkRecord? get summary => _state['summary'] == null ? null : WorkRecord.fromMap(_map(_state['summary']));

  /// Newest first, at most 30.
  List<WorkRecord> get history =>
      [for (final m in _state['history'] as List? ?? const []) WorkRecord.fromMap(_map(m))];

  /// Focused minutes of sessions that ended on [day] or later.
  int focusedSince(DateTime day) => history.where((r) => !r.end.isBefore(day)).fold(0, (sum, r) => sum + r.minutes);

  /// Access was given, but Android isn't running the service.
  bool _stalled = false;

  /// On, but not able to hold anything.
  bool get needsAttention => supported && (active?.mode.apps.isNotEmpty ?? false) && (!hasAccess || _stalled);

  bool needsCallAccess(FocusMode m) => isAndroid && m.quietCalls && !(screensCalls && canReadContacts);
  bool needsPauseAccess(FocusMode m) => isAndroid && m.blocks && !(hasUsageAccess && hasOverlay);

  /// Whether turning [m] on would do something.
  bool isReady(FocusMode m) =>
      !isAndroid || (supported && hasAccess && (m.apps.isNotEmpty || m.paused.isNotEmpty || m.quietCalls));

  static Json _map(Object? value) => (value as Map).cast<String, dynamic>();

  Future<void> refresh() async {
    final Json state;
    try {
      state = await _platform.state();
    } on MissingPluginException {
      return;
    } on PlatformException catch (e) {
      debugPrint('Work mode: ${e.code}');
      return;
    }
    if (_disposed) return;
    _state = state;
    modes = [for (final m in state['modes'] as List) FocusMode.fromMap(_map(m))];
    final active = state['active'], mode = active == null ? null : modeById('${_map(active)['modeId']}');
    _active = mode == null ? null : ActiveBlock.fromMap(_map(active), mode);
    _checkConnection();
    _repaintLater();
    notifyListeners();
    _report();
  }

  /// When the app has just started, Android needs a moment to connect.
  void _checkConnection() {
    if (!isOn || !hasAccess || _state['connected'] != false) {
      _connecting?.cancel();
      _connecting = null;
      _stalled = false;
    } else {
      _connecting ??= Timer(const Duration(seconds: 4), () {
        _stalled = true;
        refresh();
      });
    }
  }

  /// Wakes up for each new minute and change. The state itself only depends
  /// on the time.
  void _repaintLater() {
    _repaint?.cancel();
    final until = phase?.until;
    if (until == null) return;
    final left = until.difference(now()).inMilliseconds;
    _repaint = Timer(Duration(milliseconds: left % Duration.millisecondsPerMinute + 20), () {
      if (now().isBefore(until)) {
        _repaintLater();
        notifyListeners();
      } else {
        refresh();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _repaint?.cancel();
    _connecting?.cancel();
    _platform.onChanged = null;
    _lifecycle.dispose();
    super.dispose();
  }

  // ── turning on and off ───────────────────────────────────────────────

  Future<T?> _do<T>(String method, [Json arguments = const {}]) async {
    try {
      return await _platform.invoke(method, arguments) as T?;
    } on PlatformException catch (e) {
      debugPrint('Work mode: $method ${e.code}');
      return null;
    } on MissingPluginException {
      return null;
    } finally {
      await refresh();
    }
  }

  /// With [mode], or the last used one.
  Future<StartResult> start({FocusMode? mode, FocusTask? task}) async {
    await refresh(); // access may have been taken away
    final m = mode ?? this.mode;
    if (!isReady(m)) return StartResult.needsSetup;
    return switch (await _do<bool>('start', {'mode': m.id, 'by': 'phone', if (task != null) 'task': taskMap(task)})) {
      true => StartResult.on,
      false => StartResult.timePassed,
      null => StartResult.needsSetup,
    };
  }

  /// A schedule that is on stays off until it would have ended.
  Future<void> stop() => _do('stop', {'by': 'phone'});
  Future<void> extend(int minutes) => _do('extend', {'minutes': minutes});
  Future<void> skipBreak() => _do('moveBreak');
  Future<void> extendBreak(int minutes) => _do('moveBreak', {'minutes': minutes});
  Future<void> summarySeen() => _do('summarySeen');

  // ── modes ────────────────────────────────────────────────────────────

  Future<void> choose(FocusMode mode) => _do('choose', {'mode': mode.id});

  Future<void> _saveModes(List<FocusMode> next) {
    modes = next;
    notifyListeners(); // switches move at once
    return _do('saveModes', {
      'modes': [for (final m in next) m.toMap()],
    });
  }

  Future<void> save(FocusMode mode) => _saveModes([for (final m in modes) m.id == mode.id ? mode : m]);

  /// A new mode, or a copy of [from] without its schedule: two modes at the
  /// same time make no sense.
  Future<FocusMode> add({FocusMode? from}) async {
    final base = from == null ? 'New mode' : '${from.name} copy';
    var name = base;
    for (var i = 2; modes.any((m) => m.name == name); i++) {
      name = '$base $i';
    }
    final added = (from ?? const FocusMode(id: '', name: ''))
        .copyWith(id: 'm${now().microsecondsSinceEpoch}', name: name, schedules: const []);
    await _saveModes([...modes, added]);
    return added;
  }

  Future<void> delete(FocusMode mode) async {
    if (modes.length > 1) await _saveModes([...modes.where((m) => m.id != mode.id)]);
  }

  // ── the phone ────────────────────────────────────────────────────────

  /// Null until [listApps] was called.
  List<PhoneApp>? apps;

  Future<List<PhoneApp>> listApps() async {
    final found = await _platform.invoke('apps') as List? ?? const [];
    final list = [
      for (final a in found.cast<Map>())
        PhoneApp(id: '${a['id']}', name: '${a['name']}', icon: a['icon'] as Uint8List?, canPause: a['canPause'] != false),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    apps = list;
    if (!_disposed) notifyListeners();
    return list;
  }

  /// Null for an app that isn't installed any more, or before [listApps].
  PhoneApp? app(String id) => apps?.where((a) => a.id == id).firstOrNull;

  Future<void> openSettings(PhoneScreen screen) => _do('open', {'screen': screen.name});
  Future<void> openAccessSettings() => openSettings(PhoneScreen.access);

  /// The phone's own contact picker. Null if nobody was chosen.
  Future<Person?> pickContact() async => switch (await _do<Object>('pickContact')) {
        final Map p => (name: '${p['name']}', phones: [for (final n in p['phones'] as List? ?? const []) '$n']),
        _ => null,
      };

  Future<void> askToScreenCalls() => _do<bool>('askCalls');

  /// False if it was refused, which Android may do without asking.
  Future<bool> askForContacts() async {
    await _do<bool>('askContacts');
    await findPhones();
    return canReadContacts;
  }

  /// Fills in the saved numbers of chosen people, for modes that silence calls.
  Future<void> findPhones() async {
    if (!canReadContacts) return;
    final names = {
      for (final m in modes.where((m) => m.quietCalls))
        for (final p in m.people)
          if (p.phones.isEmpty) p.name,
    };
    if (names.isEmpty) return;
    final found = await _do<Map>('phones', {'names': [...names]}) ?? const {};
    if (found.values.every((numbers) => (numbers as List).isEmpty)) return;
    Person fill(Person p) =>
        p.phones.isNotEmpty ? p : (name: p.name, phones: [for (final n in found[p.name] as List? ?? const []) '$n']);
    await _saveModes([
      for (final m in modes) m.quietCalls ? m.copyWith(people: [...m.people.map(fill)]) : m,
    ]);
  }

  /// "added", "refused" or "unavailable".
  Future<String> addTile() async => await _do<String>('addTile') ?? 'unavailable';

  // ── shared with the computer ─────────────────────────────────────────

  /// Called after each change the user made on this phone, also one made in
  /// the quick settings (as soon as the app runs). Not for schedules.
  void Function(Map<String, dynamic>)? onUserChange;

  Object? _reported;

  void _report() {
    final change = _state['change'] as Map?;
    if (change == null || change['by'] != 'phone' || change['changed_at'] == _reported) return;
    _reported = change['changed_at'];
    onUserChange?.call(shared!);
  }

  /// The last session started or stopped by hand, with local ISO times.
  /// `device` tells where that was done.
  Map<String, dynamic>? get shared {
    final change = _state['change'] as Map?;
    if (change == null) return null;
    DateTime at(String key) => DateTime.fromMillisecondsSinceEpoch(change[key] as int);
    return {
      'on': change['on'] == true && at('ends_at').isAfter(now()),
      'mode': change['mode'],
      'started_at': at('started_at').toIso8601String(),
      'ends_at': at('ends_at').toIso8601String(),
      'changed_at': at('changed_at').toIso8601String(),
      'device': change['by'],
      'task': change['task'],
    };
  }

  /// Starts or stops as the computer did. Ignores what is older or over.
  Future<void> applyShared(Map<String, dynamic> state) async {
    if (!loaded) await refresh();
    int? at(String key) => DateTime.tryParse('${state[key]}')?.millisecondsSinceEpoch;
    final changed = at('changed_at'), ends = at('ends_at');
    final mine = (_state['change'] as Map?)?['changed_at'] as int?;
    if (changed == null || (mine != null && changed <= mine)) return;
    if (state['on'] != true) return _do('stop', {'by': 'computer', 'changedAt': changed});
    if (ends == null || ends <= now().millisecondsSinceEpoch) return;
    final name = '${state['mode']}'.trim().toLowerCase(), task = taskFrom(state['task']);
    final mode = modes.where((m) => m.name.trim().toLowerCase() == name).firstOrNull ?? this.mode;
    await _do<bool>('start', {
      'mode': mode.id,
      'by': 'computer',
      'startedAt': ?at('started_at'),
      'endsAt': ends,
      'changedAt': changed,
      if (task != null) 'task': taskMap(task),
    });
  }
}
