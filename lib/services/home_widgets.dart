import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../controllers/reminders.dart' show formatTime;
import '../controllers/tasks.dart';
import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';

abstract interface class WidgetPlatform {
  set onLaunch(void Function()? listener);
  Future<bool> save(Json days);
  Future<bool> clear();
  Future<List<Json>> ticks();
  Future<void> taken(List<Json> ticks);
  Future<String?> takeLaunchAction();
  Future<void> checkRegularly(bool on);
}

class PhoneWidgets implements WidgetPlatform {
  static const _channel = MethodChannel('taskpulse/widgets');

  static final _available =
      defaultTargetPlatform == TargetPlatform.android || const bool.fromEnvironment('IOS_WIDGETS');

  static Future<(bool, Object?)> _call(String method, [Object? argument]) async {
    if (!_available) return (false, null);
    try {
      return (true, await _channel.invokeMethod<Object?>(method, argument));
    } on MissingPluginException {
      return (false, null);
    } on PlatformException catch (e) {
      debugPrint('Widgets: $method ${e.code}');
      return (false, null);
    }
  }

  @override
  set onLaunch(void Function()? listener) {
    if (_available) _channel.setMethodCallHandler(listener == null ? null : (_) async => listener());
  }

  @override
  Future<bool> save(Json days) async => (await _call('save', days)).$1;
  @override
  Future<bool> clear() async => (await _call('clear')).$1;
  @override
  Future<List<Json>> ticks() async => [
    for (final t in (await _call('ticks')).$2 as List? ?? const []) Json.from(t as Map),
  ];
  @override
  Future<void> taken(List<Json> ticks) => _call('taken', ticks);
  @override
  Future<String?> takeLaunchAction() async => (await _call('takeLaunchAction')).$2 as String?;
  @override
  Future<void> checkRegularly(bool on) => _call('checkRegularly', on);
}

Json widgetDays(AppDatabase db, DateTime now) => {
  for (var i = 0; i <= 7; i++)
    if (dateKey(addDays(now, i)) case final date)
      date: [
        for (final task in db.tasks.day(date))
          if (subtasksOf(task) case final subtasks)
            {
              'id': '${task['id']}',
              'text': '${task['text'] ?? ''}',
              'time': task['notif_enabled'] == true ? formatTime(task['notif_time']) : null,
              'done': task['completed'] == true,
              'subtasks': subtasks.length,
              'subtasksDone': subtasks.where((s) => s['completed'] == true).length,
            },
      ],
};

class HomeWidgets {
  HomeWidgets(this.db, {WidgetPlatform? platform}) : platform = platform ?? PhoneWidgets();

  final AppDatabase db;
  final WidgetPlatform platform;
  static const _syncFirst = Duration(seconds: 5);

  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  Future<void> _lane = Future.value();
  String? _shown;
  bool _disposed = false;

  void start({required bool visible}) {
    db.addListener(_changed);
    _lifecycle = AppLifecycleListener(
      onResume: applyTicks,
      onHide: () {
        if (_timer?.isActive ?? false) push();
      },
    );
    if (visible) applyTicks();
    _changed();
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _lifecycle?.dispose();
    db.removeListener(_changed);
  }

  void _changed() {
    if (_disposed) return;
    _timer?.cancel();
    if (db.userId == null) {
      push();
    } else {
      _timer = Timer(const Duration(milliseconds: 500), push);
    }
  }

  Future<T> _do<T>(Future<T> Function() job) {
    final done = _lane.then((_) => job());
    _lane = done.then((_) {}, onError: (Object e) => debugPrint('Widgets: ${e.runtimeType}'));
    return done;
  }

  Future<void> push() {
    _timer?.cancel();
    return _do(_push);
  }

  Future<void> _push() async {
    if (_disposed) return;
    final days = db.userId == null ? null : widgetDays(db, DateTime.now());
    final content = jsonEncode(days);
    if (content == _shown) return;
    if (days == null ? await platform.clear() : await platform.save(days)) _shown = content;
  }

  Future<int> applyTicks({bool synced = false}) => _do(() async {
    if (_disposed || db.userId == null) return 0;
    final ticks = await platform.ticks();
    if (ticks.isEmpty) return 0;
    if (!synced && db.sync.hasDatabase && db.sync.enabled) {
      await db.sync.check().timeout(_syncFirst, onTimeout: () {});
    }
    final tasks = TaskController(db);
    var applied = 0;
    for (final tick in ticks) {
      if (_disposed || db.userId == null) return applied;
      final date = '${tick['date']}', id = '${tick['id']}', done = tick['done'] == true;
      final at = DateTime.fromMillisecondsSinceEpoch((tick['at'] as num).toInt()).toIso8601String();
      final task = tasks.day(date).where((t) => t['id'] == id).firstOrNull;
      if (task == null || stamp(task).compareTo(at) > 0 || (task['completed'] == true) == done) continue;
      if (await tasks.toggle(date, id, done)) applied++;
    }
    await _push();
    await platform.taken(ticks);
    return applied;
  });
}
