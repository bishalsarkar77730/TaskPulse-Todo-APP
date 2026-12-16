/// Where Work mode's state lives: on Android in the native services, which
/// work without the app being open; elsewhere in the app itself.
library;

import 'package:flutter/services.dart';

import '../models/merge.dart';
import 'work_session.dart';

/// Replaced by a fake in tests. State and arguments are plain maps, as
/// WorkStore.kt and [LocalWork] make them.
abstract interface class WorkPlatform {
  /// Whether other apps can be silenced here.
  bool get silences;

  /// Called when something changed without the app asking for it.
  set onChanged(void Function()? listener);

  Future<Json> state();

  /// `saveModes, choose, start, stop, extend, moveBreak, summarySeen`, and on
  /// Android `apps, phones, pickContact, askCalls, askContacts, addTile, open`.
  Future<Object?> invoke(String method, [Json arguments]);
}

class AndroidWork implements WorkPlatform {
  static const _channel = MethodChannel('taskpulse/work_mode');

  @override
  bool get silences => true;

  @override
  set onChanged(void Function()? listener) =>
      _channel.setMethodCallHandler(listener == null ? null : (_) async => listener());

  @override
  Future<Json> state() async => _json(await _channel.invokeMethod<Object?>('state')) as Json;

  @override
  Future<Object?> invoke(String method, [Json arguments = const {}]) => _channel.invokeMethod(method, arguments);

  /// The channel's maps have keys of any type.
  static Object? _json(Object? value) => switch (value) {
        final Map m => <String, dynamic>{for (final e in m.entries) '${e.key}': _json(e.value)},
        final List l => [for (final v in l) _json(v)],
        _ => value,
      };
}

/// Sessions with breaks, a task and a history, without any power over the
/// phone: for the iPhone. Nothing depends on a timer; what has ended is
/// noticed when the state is read.
class LocalWork implements WorkPlatform {
  LocalWork({required this.read, required this.write, this.now = DateTime.now});

  final Object? Function() read;
  final Future<void> Function(Json state) write;
  final DateTime Function() now;

  @override
  bool get silences => false;

  @override
  set onChanged(void Function()? listener) {}

  Json get _saved => {
        'modes': [for (final m in presets) m.toMap()],
        'lastMode': presets.first.id,
        'history': const <Object?>[],
        ...?(read() as Map?)?.cast<String, dynamic>(),
      };

  List<FocusMode> _modes(Json state) =>
      [for (final m in state['modes'] as List) FocusMode.fromMap((m as Map).cast())];

  ActiveBlock? _block(Json state) {
    final active = (state['active'] as Map?)?.cast<String, dynamic>();
    final mode = _modes(state).where((m) => m.id == active?['modeId']).firstOrNull;
    return active == null || mode == null ? null : ActiveBlock.fromMap(active, mode);
  }

  /// Moves the session to the history if it is over.
  Json _settled(Json state, DateTime at) {
    if (state['active'] == null) return state;
    final block = _block(state);
    if (block == null) return {...state, 'active': null};
    return at.isBefore(block.end) ? state : _finished(state, block, block.end);
  }

  Json _finished(Json state, ActiveBlock block, DateTime end) {
    final done = {...state, 'active': null};
    if (end.difference(block.start) < const Duration(minutes: 1)) return done;
    final entry = {
      'start': block.start.millisecondsSinceEpoch,
      'end': end.millisecondsSinceEpoch,
      'mode': block.mode.name,
      'minutes': block.worked(end).inMinutes,
      'held': 0,
    };
    return {
      ...done,
      'history': [entry, ...(state['history'] as List)].take(30).toList(),
      'summary': {...entry, 'task': (state['active'] as Map)['task']},
    };
  }

  @override
  Future<Json> state() async {
    final saved = _saved, settled = _settled(saved, now());
    if (!identical(saved, settled)) await write(settled);
    return settled;
  }

  @override
  Future<Object?> invoke(String method, [Json arguments = const {}]) async {
    final at = now();
    var state = {..._settled(_saved, at)};
    final active = (state['active'] as Map?)?.cast<String, dynamic>(), block = _block(state);

    void note(Json session, String? mode, {required bool on}) => state['change'] = {
          'on': on,
          'mode': mode,
          'started_at': session['start'],
          'ends_at': session['end'],
          'changed_at': arguments['changedAt'] ?? at.millisecondsSinceEpoch,
          'by': arguments['by'] ?? 'phone',
          'task': session['task'],
        };

    switch (method) {
      case 'saveModes':
        state['modes'] = arguments['modes'];
        final modes = _modes(state);
        if (modes.every((m) => m.id != state['lastMode'])) state['lastMode'] = modes.first.id;
      case 'choose':
        state['lastMode'] = arguments['mode'];
      case 'start':
        final mode = _modes(state).firstWhere((m) => m.id == arguments['mode']);
        final end = arguments['endsAt'] ?? mode.endFrom(at)?.millisecondsSinceEpoch;
        if (end == null) return false;
        if (block != null) state = _finished(state, block, at);
        final start = arguments['startedAt'] ?? at.millisecondsSinceEpoch;
        final session = {
          'modeId': mode.id,
          'start': start,
          'end': end,
          'cycleFrom': start,
          'task': arguments['task'],
        };
        state
          ..['active'] = session
          ..['lastMode'] = mode.id;
        note(session, mode.name, on: true);
      case 'stop':
        if (active == null || block == null) break;
        state = _finished(state, block, at);
        if (arguments['by'] == 'computer') state['summary'] = null; // shown there
        note(active, block.mode.name, on: false);
      case 'extend':
        if (active == null || block == null) break;
        active['end'] = block.end.add(Duration(minutes: arguments['minutes'] as int)).millisecondsSinceEpoch;
        state['active'] = active;
        note(active, block.mode.name, on: true);
      case 'moveBreak':
        final phase = block?.phase(at);
        if (active == null || phase == null || !phase.resting) break;
        final minutes = arguments['minutes'] as int?;
        final from = minutes == null ? at : phase.until.add(Duration(minutes: minutes));
        active['cycleFrom'] = from.millisecondsSinceEpoch;
        active['worked'] = block!.worked(at).inMilliseconds;
        state['active'] = active;
      case 'summarySeen':
        state['summary'] = null;
      default:
        throw MissingPluginException(method);
    }
    await write(state);
    return method == 'start' ? true : null;
  }
}
