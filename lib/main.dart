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
import 'services/spending.dart';
import 'services/work_mode.dart';

void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  final host = AppHost(background: arguments.contains('background'));
  runApp(Launcher(host));
  host.start();
}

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
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'TaskPulse couldn\'t open its storage. Your data hasn\'t been changed. '
                          'Unlock your phone and try again.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton(onPressed: host.open, child: const Text('Try again')),
                      ],
                    ),
                  ),
                ),
        ),
      );
    },
  );
}

class TaskPulseApp extends StatefulWidget {
  const TaskPulseApp(
    this.db, {
    super.key,
    this.services,
    this.notifications,
    this.workMode,
    this.widgets,
    this.spending,
  });
  final AppDatabase db;
  final AppServices? services;
  final NotificationService? notifications;
  final WorkMode? workMode;
  final HomeWidgets? widgets;
  final NoteSpending? spending;

  @override
  State<TaskPulseApp> createState() => _TaskPulseAppState();
}

class _TaskPulseAppState extends State<TaskPulseApp> with WidgetsBindingObserver {
  late final _vault = VaultController(widget.db);
  late final _services =
      widget.services ??
      AppServices(
        widget.db,
        notifications: widget.notifications,
        workMode: widget.workMode,
        widgets: widget.widgets,
        spending: widget.spending,
      );
  WorkMode get _work => _services.workMode;

  final _navigator = GlobalKey<NavigatorState>();
  final _actions = LaunchActions();
  static const _vaultGrace = Duration(minutes: 1);
  Timer? _lockTimer;
  DateTime? _leftAt;
  Timer? _midnight;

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

  Future<void> _launch() async {
    final action = await _services.widgets.platform.takeLaunchAction();
    final context = _navigator.currentContext;
    if (action == null || widget.db.userId == null || context == null || !context.mounted) return;
    await _actions.open(context, action);
  }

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
      _lockTimer?.cancel();
      final left = _leftAt;
      _leftAt = null;
      if (left != null && DateTime.now().difference(left) >= _vaultGrace) _vault.lock();
      widget.db.sync.resume();
      widget.db.changed();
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
      ChangeNotifierProvider.value(value: _services.spending),
      ChangeNotifierProvider.value(value: _services.sms),
      Provider.value(value: _services.notifications),
    ],
    child: Builder(
      builder: (context) {
        final (mode, currency, userId) = context.select(
          (AppDatabase db) => (db.setting('theme'), db.setting('currency'), db.userId),
        );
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
          localizationsDelegates: const [...GlobalMaterialLocalizations.delegates, FlutterQuillLocalizations.delegate],
          supportedLocales: const [Locale('en')],
          home: userId == null ? const SignInPage() : Shell(key: ValueKey((userId, currency))),
        );
      },
    ),
  );
}
