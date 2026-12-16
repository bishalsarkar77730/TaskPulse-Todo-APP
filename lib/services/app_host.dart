/// Opens and closes the store. On Android one Flutter engine serves the app on
/// screen and background work (EngineHost.kt), so the store is never opened
/// twice, and is closed properly when nobody needs it.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../models/database.dart';
import '../models/store.dart';
import 'app_services.dart';

class AppHost extends ChangeNotifier {
  AppHost({
    bool background = false,
    this.openStore = LocalStore.open,
    this.createDatabase = AppDatabase.new,
    this.createServices = AppServices.new,
    this.settle = _rebuild,
  }) : _visible = !background,
       _shown = !background;

  // Replaced in tests.
  final Future<LocalStore> Function() openStore;
  final AppDatabase Function(LocalStore) createDatabase;
  final AppServices Function(AppDatabase) createServices;

  /// Waits until the pages are gone, so that they can save before the store closes.
  final Future<void> Function() settle;

  static const channel = MethodChannel('taskpulse/host');

  /// Null until the store is open.
  AppServices? get services => _services;
  AppServices? _services;

  /// Why it couldn't be opened; usually the phone is still locked.
  Object? get error => _error;
  Object? _error;

  /// Whether there are pages to build. Background work has none.
  bool get shown => _shown;
  bool _shown;
  bool _visible;

  Future<void> _lane = Future.value();

  Future<void> start() async {
    channel.setMethodCallHandler(handle);
    if (_visible) unawaited(open());
    try {
      await channel.invokeMethod<void>('ready');
    } on MissingPluginException {
      // Only Android works in the background.
    }
  }

  @visibleForTesting
  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'screen':
        _visible = call.arguments == true;
        if (_visible) await _show();
        return null;
      case 'run':
        await open();
        final services = _services;
        if (services == null) throw PlatformException(code: 'closed');
        return {'waiting': await services.runInBackground(refresh: call.arguments == true)};
      case 'close':
        await close();
        return null;
      default:
        throw MissingPluginException(call.method);
    }
  }

  Future<void> _show() async {
    final wasShown = _shown, services = _services;
    _shown = true;
    if (!wasShown) notifyListeners();
    if (services != null) {
      services.db.sync.resume(); // it paused in the background
      services.db.changed(); // the day may have changed
      if (!wasShown) unawaited(services.widgets.applyTicks());
    }
    await open();
  }

  Future<void> _do(Future<void> Function() job) => _lane = _lane.then((_) => job());

  /// Does nothing if it is open. Safe to try again after an [error].
  Future<void> open() => _do(() async {
    if (_services != null) return;
    if (_error != null) {
      _error = null;
      notifyListeners();
    }
    try {
      final db = createDatabase(await openStore());
      final services = createServices(db); // before syncing: it passes on what arrives
      db.auth.resume();
      if (!_visible) unawaited(db.sync.pause()); // no regular checks
      _services = services;
      final started = services.start(visible: _visible);
      if (_visible) {
        unawaited(started); // the pages don't wait for it
      } else {
        await started;
      }
    } catch (e) {
      debugPrint('Store: ${e.runtimeType}');
      _error = e;
    }
    notifyListeners();
  });

  Future<void> close() => _do(() async {
    final services = _services;
    _error = null;
    if (services == null) return;
    _services = null;
    _shown = _visible;
    notifyListeners();
    await settle();
    await services.widgets.push();
    await services.db.sync.pause().timeout(const Duration(seconds: 5), onTimeout: () {});
    services.dispose();
    services.db.sync.dispose();
    await services.db.store.close();
  });

  /// Without a screen there are no frames, so this asks for one.
  static Future<void> _rebuild() async {
    final binding = WidgetsBinding.instance..scheduleWarmUpFrame();
    await binding.endOfFrame.timeout(const Duration(seconds: 1), onTimeout: () {});
    await Future<void>.delayed(Duration.zero); // a page may save right after it is gone
  }

  @override
  void dispose() {
    channel.setMethodCallHandler(null);
    super.dispose();
  }
}
