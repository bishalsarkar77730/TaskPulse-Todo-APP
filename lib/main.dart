import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart' show FlutterQuillLocalizations;
import 'package:provider/provider.dart';

import 'controllers/vault.dart';
import 'core/format.dart';
import 'core/theme.dart';
import 'models/database.dart';
import 'pages/auth/sign_in_page.dart';
import 'pages/launch_actions.dart';
import 'pages/shell.dart';
import 'services/app_host.dart';
import 'services/app_services.dart';
import 'services/home_widgets.dart';
import 'services/notifications.dart';
import 'services/work_mode.dart';

/// Android passes `background` when it starts the app without a screen.
void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  final host = AppHost(background: arguments.contains('background'));
  runApp(Launcher(host));
  host.start();
}

/// The app once its encrypted store is open. If the phone won't hand out the
/// key right now, offers to try again instead of touching the data.
class Launcher extends StatelessWidget {
  const Launcher(this.host, {super.key});
  final AppHost host;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: host,
        builder: (context, _) {
          if (!host.shown) return const SizedBox();
          if (host.services case final services?) {
            return TaskPulseApp(services.db, key: ObjectKey(services), services: services);
          }
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(Brightness.light),
            darkTheme: buildTheme(Brightness.dark),
            home: Scaffold(
              body: host.error == null
                  ? null
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Text(
                            'TaskPulse couldn\'t open its storage. Your data hasn\'t been changed. '
                            'Unlock your phone and try again.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          FilledButton(onPressed: host.open, child: const Text('Try again')),
                        ]),
                      ),
                    ),
            ),
          );
        },
      );
}

class TaskPulseApp extends StatefulWidget {
  const TaskPulseApp(this.db, {super.key, this.services, this.notifications, this.workMode, this.widgets});
  final AppDatabase db;

  /// Running already. Without them the app starts its own, with the others below.
  final AppServices? services;

  // Replaced in tests.
  final NotificationService? notifications;
  final WorkMode? workMode;
  final HomeWidgets? widgets;

  @override
  State<TaskPulseApp> createState() => _TaskPulseAppState();
}

class _TaskPulseAppState extends State<TaskPulseApp> with WidgetsBindingObserver {
  late final _vault = VaultController(widget.db);
  late final _services = widget.services ??
      AppServices(widget.db,
          notifications: widget.notifications, workMode: widget.workMode, widgets: widget.widgets);
  WorkMode get _work => _services.workMode;

  final _navigator = GlobalKey<NavigatorState>();
  final _actions = LaunchActions();

  /// Long enough to paste a password elsewhere and come back.
  static const _vaultGrace = Duration(minutes: 1);
  Timer? _lockTimer;
  DateTime? _leftAt;
  Timer? _midnight;

  /// A new day changes what Today shows, even if nothing else happens.
  void _watchMidnight() {
    _midnight?.cancel();
    final now = DateTime.now();
    _midnight = Timer(addDays(now, 1).difference(now) + const Duration(seconds: 1), () {
      widget.db.changed();
      _watchMidnight();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _watchMidnight();
    _work.addListener(_askForNotifications);
    if (widget.services == null) _services.start();
    _askForNotifications();
    _services.widgets.platform.onLaunch = _launch;
    WidgetsBinding.instance.addPostFrameCallback((_) => _launch());
  }

  /// Opens the form that a widget or shortcut asked for.
  Future<void> _launch() async {
    final action = await _services.widgets.platform.takeLaunchAction();
    final context = _navigator.currentContext;
    if (action == null || widget.db.userId == null || context == null || !context.mounted) return;
    await _actions.open(context, action);
  }

  /// Its summary and break messages are notifications; ask at the first use.
  void _askForNotifications() {
    if (!_work.isOn) return;
    _work.removeListener(_askForNotifications);
    _services.notifications.askOnce();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    _lockTimer?.cancel();
    _work.removeListener(_askForNotifications);
    _services.widgets.platform.onLaunch = null;
    if (widget.services == null) _services.dispose();
    _vault.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // The timer may not have run while the phone slept, so check the clock.
      _lockTimer?.cancel();
      final left = _leftAt;
      _leftAt = null;
      if (left != null && DateTime.now().difference(left) >= _vaultGrace) _vault.lock();
      widget.db.sync.resume();
      widget.db.changed(); // the day may have changed
      _watchMidnight();
    } else if (state == AppLifecycleState.paused) {
      widget.db.sync.pause();
      _leftAt = DateTime.now();
      _lockTimer = Timer(_vaultGrace, _vault.lock);
    }
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: widget.db),
          ChangeNotifierProvider.value(value: widget.db.sync),
          ChangeNotifierProvider.value(value: _vault),
          ChangeNotifierProvider.value(value: _work),
          Provider.value(value: _services.notifications),
        ],
        child: Builder(builder: (context) {
          final (mode, currency, userId) =
              context.select((AppDatabase db) => (db.setting('theme'), db.setting('currency'), db.userId));
          setCurrency(currency);
          return MaterialApp(
            navigatorKey: _navigator,
            title: 'TaskPulse',
            debugShowCheckedModeBanner: false,
            theme: buildTheme(Brightness.light),
            darkTheme: buildTheme(Brightness.dark),
            themeMode: switch (mode) {
              'Dark' => ThemeMode.dark,
              'Light' => ThemeMode.light,
              _ => ThemeMode.system,
            },
            localizationsDelegates: const [
              ...GlobalMaterialLocalizations.delegates,
              FlutterQuillLocalizations.delegate,
            ],
            supportedLocales: const [Locale('en')],
            // A new key per account and currency: nothing from before lingers.
            home: userId == null ? const SignInPage() : Shell(key: ValueKey((userId, currency))),
          );
        }),
      );
}
