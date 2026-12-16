import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/core/crypto.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/main.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/models/sync.dart';
import 'package:taskpulse/pages/auth/sign_in_page.dart';
import 'package:taskpulse/pages/notes/note_editor.dart';
import 'package:taskpulse/pages/search/search_page.dart';
import 'package:taskpulse/pages/settings/safety_banner.dart';
import 'package:taskpulse/pages/settings/settings_page.dart';
import 'package:taskpulse/pages/settings/trash_page.dart';
import 'package:taskpulse/pages/shell.dart';
import 'package:taskpulse/services/notifications.dart';

import 'support.dart';

class FakeNotifications extends NotificationService {
  FakeNotifications(super.db);
  final state = ValueNotifier(NotificationPermission.granted);
  int tests = 0;
  @override
  ValueNotifier<NotificationPermission> get permission => state;
  @override
  Future<void> start() async {}
  @override
  Future<void> askOnce() async {}
  @override
  Future<bool> sendTest() async => ++tests > 0;
}

class FakePicker extends FilePickerPlatform {
  List<int>? picked;
  String? saved;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => picked == null ? null : _Picked(Uint8List.fromList(picked!));

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saved = utf8.decode(bytes);
    return Uri.file('/downloads/$fileName');
  }
}

final class _Picked extends PlatformFile {
  _Picked(this.bytes);
  final Uint8List bytes;
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const uri = 'mongodb+srv://me:secret@cluster.example.net';

void main() {
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 400; i++) {
      if (done()) {
        await tester.pump(const Duration(milliseconds: 400));
        return tester.pump(const Duration(milliseconds: 400));
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    fail('It never finished. On screen: ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data)}');
  }

  Future<void> see(WidgetTester tester, Finder what) => until(tester, () => what.evaluate().isNotEmpty);

  Future<void> tap(WidgetTester tester, Finder what) async {
    if (what.evaluate().isEmpty) {
      final page = find.byType(Scrollable).first;
      await tester.drag(page, const Offset(0, 9000));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(what, 200, scrollable: page);
    }
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Finder field(String label) => find.descendant(
    of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
    matching: find.byType(TextField),
  );

  Future<void> type(WidgetTester tester, String label, String text) async {
    await tester.ensureVisible(field(label));
    await tester.enterText(field(label), text);
    await tester.pump();
  }

  Finder button(String text) => find.widgetWithText(FilledButton, text);

  void size(WidgetTester tester, Size size, [double textScale = 1]) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
  }

  late FakeNotifications notifications;

  Future<void> start(WidgetTester tester, AppDatabase db) async {
    if (tester.view.physicalSize.width > 2000) size(tester, const Size(412, 2600));
    await tester.pumpWidget(TaskPulseApp(db, notifications: notifications = FakeNotifications(db)));
    await tester.pumpAndSettle();
  }

  Future<void> show(
    WidgetTester tester,
    AppDatabase db,
    Widget page, {
    Brightness brightness = Brightness.light,
  }) async {
    if (tester.view.physicalSize.width > 2000) size(tester, const Size(412, 2600));
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider.value(value: db),
          ChangeNotifierProvider.value(value: db.sync),
          Provider<NotificationService>.value(value: notifications = FakeNotifications(db)),
        ],
        child: MaterialApp(theme: buildTheme(brightness), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> stop(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox());
    db.sync.dispose();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<AppDatabase> phone(WidgetTester tester, {MemoryRemote? server, bool signedIn = true}) async =>
      (await tester.runAsync(() async {
        final db = signedIn ? await signedInPhone(openRemote: server?.open) : await newPhone(openRemote: server?.open);
        if (signedIn) {
          final accounts = Json.from(db.setting('accounts') as Map);
          (accounts['user-1'] as Map)['pwd_hash'] = await hashPassword('password123', iterations: 1000);
          await db.store.setSetting('accounts', accounts);
        }
        return db;
      }))!;

  group('signing in', () {
    testWidgets('a new user creates an account, signs out and back in', (tester) async {
      final db = await phone(tester, signedIn: false);
      await start(tester, db);
      await tap(tester, find.text('I\'m new here'));

      await tap(tester, button('Create account'));
      expect(find.text('Enter your name.'), findsOneWidget);
      await type(tester, 'Name', 'Asha');
      await type(tester, 'Email', 'not an email');
      await tap(tester, button('Create account'));
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      await type(tester, 'Email', 'Asha@Example.com');
      await type(tester, 'Password', 'short');
      await tap(tester, button('Create account'));
      expect(find.text('Use at least 8 characters.'), findsOneWidget);
      await type(tester, 'Password', 'password123');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text('Creating account…'), findsOneWidget);
      await see(tester, find.byType(Shell));
      expect((db.auth.name, db.auth.email), ('Asha', 'asha@example.com'));

      await tap(tester, find.text('More').last);
      await tap(tester, find.text('Settings'));
      await tap(tester, find.text('Sign out'));
      await tap(tester, find.widgetWithText(TextButton, 'Sign out'));
      await see(tester, find.byType(SignInPage));
      expect(find.byType(SettingsPage), findsNothing);
      await type(tester, 'Email', 'asha@example.com');
      await type(tester, 'Password', 'wrong password');
      await tap(tester, button('Sign in'));
      await see(tester, find.text('That password isn\'t right.'));
      await type(tester, 'Password', 'password123');
      await tap(tester, button('Sign in'));
      await see(tester, find.byType(Shell));
      await stop(tester, db);
    });

    testWidgets('with the account and data from the computer', (tester) async {
      final server = MemoryRemote();
      server.collections['remote_users'] = [
        {
          'user_id': 'pc',
          'name': 'Asha',
          'email': 'asha@example.com',
          'updated_at': '2026-12-01',
          'pwd_hash': await tester.runAsync(() => hashPassword('password123', iterations: 1000)),
        },
      ];
      server.collections['notes'] = [
        {'id': 'n', 'user_id': 'pc', 'title': 'From the PC', 'updated_at': '2026-12-01'},
      ];
      final db = await phone(tester, server: server, signedIn: false);
      await start(tester, db);
      await tap(tester, find.text('I already use TaskPulse on my computer'));

      await type(tester, 'Email', 'asha@example.com');
      await type(tester, 'Password', 'password123');
      await tap(tester, button('Sign in'));
      expect(find.textContaining('starts with mongodb://'), findsOneWidget);

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData' ? {'text': ' $uri\n'} : null,
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tap(tester, find.byTooltip('Paste'));
      final string = field('Database connection string');
      expect(tester.widget<TextField>(string).controller!.text, uri);
      expect(tester.widget<TextField>(string).obscureText, isTrue);
      await tap(tester, find.byTooltip('Show connection string'));
      expect(tester.widget<TextField>(string).obscureText, isFalse);

      server.offline = true;
      await tap(tester, button('Sign in'));
      await see(tester, find.textContaining('Couldn\'t connect to that database'));
      server.offline = false;
      await tap(tester, button('Sign in'));
      await see(tester, find.byType(Shell));
      await until(tester, () => db.notes.get('n') != null);
      expect(db.userId, 'pc');
      await stop(tester, db);
    });

    testWidgets('back returns to the start instead of leaving', (tester) async {
      final db = await phone(tester, signedIn: false);
      await start(tester, db);
      await tap(tester, find.text('I\'m new here'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('I\'m new here'), findsOneWidget);
      await stop(tester, db);
    });
  });

  group('account', () {
    testWidgets('editing the profile', (tester) async {
      final db = await phone(tester);
      await show(tester, db, const SettingsPage());
      await tap(tester, find.text('Asha'));
      await type(tester, 'Name', 'Asha K');
      await type(tester, 'New password', 'new-password');
      await tap(tester, button('Save'));
      expect(find.text('The passwords don\'t match.'), findsOneWidget);
      await type(tester, 'New password again', 'new-password');
      await tap(tester, button('Save'));
      await see(tester, find.text('Profile saved'));
      expect(find.text('Asha K'), findsOneWidget);
      expect(await tester.runAsync(() => verifyPassword('new-password', db.auth.account!['pwd_hash'])), isTrue);
      await stop(tester, db);
    });

    testWidgets('deleting it, here and in the database', (tester) async {
      final server = MemoryRemote(), db = await phone(tester, server: server);
      await tester.runAsync(() async {
        await db.notes.save({'id': 'n', 'title': 'Secret'});
        await db.auth.connectDatabase(uri);
      });
      expect(server.collections['notes'], hasLength(1));
      await start(tester, db);
      await tap(tester, find.text('More').last);
      await tap(tester, find.text('Settings'));
      await tap(tester, find.text('Delete account'));
      expect(tester.widget<FilledButton>(button('Delete account')).onPressed, isNull);
      expect(find.textContaining('it will put it back'), findsOneWidget);
      await tap(tester, find.text('Also delete everything from my database'));
      await type(tester, 'Your password, to confirm', 'wrong');
      await tap(tester, button('Delete account'));
      await see(tester, find.text('That password isn\'t right.'));
      expect(server.collections['notes'], hasLength(1));
      await type(tester, 'Your password, to confirm', 'password123');
      await tap(tester, button('Delete account'));
      await see(tester, find.byType(SignInPage));
      expect(find.byType(SettingsPage), findsNothing);
      expect(server.collections['notes'], isEmpty);
      expect(server.collections['remote_users'], isEmpty);
      expect(db.auth.hasAccounts, isFalse);
      await stop(tester, db);
    });
  });

  testWidgets('connecting, pausing and disconnecting a database', (tester) async {
    final server = MemoryRemote()..offline = true, db = await phone(tester, server: server);
    await tester.runAsync(() => db.notes.save({'id': 'n', 'title': 'Mine'}));
    await show(tester, db, const SettingsPage());
    expect(find.text('On this phone only'), findsOneWidget);
    expect(find.text('Sync now'), findsNothing);

    await tap(tester, find.text('Connect a database'));
    await type(tester, 'Connection string', 'cluster.example.net');
    await tap(tester, button('Connect'));
    expect(find.textContaining('starts with mongodb://'), findsOneWidget);
    await type(tester, 'Connection string', uri);
    await tap(tester, button('Connect'));
    await see(tester, find.textContaining('Couldn\'t connect to that database'));
    expect(db.sync.hasDatabase, isFalse);

    server.offline = false;
    await tap(tester, button('Connect'));
    await see(tester, find.text('Synced'));
    expect(server.collections['notes']!.single['title'], 'Mine');
    await see(tester, find.textContaining('Last full sync: today'));

    server.offline = true;
    await tap(tester, find.text('Sync now'));
    await see(tester, find.text('Waiting for your database'));
    server.offline = false;
    await tap(tester, find.text('Sync now'));
    await see(tester, find.text('Synced'));

    await tap(tester, find.text('Sync automatically'));
    await see(tester, find.text('Sync off'));
    await tap(tester, find.text('Sync automatically'));
    await see(tester, find.text('Synced'));

    await tap(tester, find.text('Disconnect'));
    await tap(tester, find.widgetWithText(TextButton, 'Disconnect'));
    await see(tester, find.text('On this phone only'));
    expect((db.sync.state, db.notes.all().length, server.collections['notes']!.length), (SyncState.none, 1, 1));
    await stop(tester, db);
  });

  testWidgets('theme and currency', (tester) async {
    final db = await phone(tester);
    await start(tester, db);
    await tap(tester, find.text('More').last);
    await tap(tester, find.text('Settings'));
    ThemeMode? mode() => tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode;
    expect(mode(), ThemeMode.system);
    for (final (name, stored, expected) in [
      ('Dark', 'Dark', ThemeMode.dark),
      ('Light', 'Light', ThemeMode.light),
      ('Same as the phone', systemTheme, ThemeMode.system),
    ]) {
      await tap(tester, find.text('Theme'));
      await tap(tester, find.text(name).last);
      await tester.pumpAndSettle();
      expect((db.setting('theme'), mode()), (stored, expected));
    }
    await tap(tester, find.text('Currency'));
    await tap(tester, find.text('Euro (€)'));
    await tester.pumpAndSettle();
    expect(db.setting('currency'), 'EUR');
    expect(find.text('Euro (€)'), findsOneWidget);
    await stop(tester, db);
  });

  testWidgets('notifications', (tester) async {
    final db = await phone(tester);
    await show(tester, db, const SettingsPage());
    expect(find.text('10:00 PM'), findsOneWidget);
    await tap(tester, find.text('Quiet hours'));
    expect(notifications.quietHours.on, isFalse);
    expect(find.text('Quiet from'), findsNothing);
    await tap(tester, find.text('Send a test notification'));
    expect(notifications.tests, 1);
    notifications.state.value = NotificationPermission.denied;
    await tester.pumpAndSettle();
    expect(find.text('Blocked by your phone'), findsOneWidget);
    await tap(tester, find.text('Notifications on this phone'));
    expect(notifications.enabled, isFalse);
    expect(find.text('Blocked by your phone'), findsNothing);
    await stop(tester, db);
  });

  testWidgets('exporting and importing', (tester) async {
    final picker = FakePicker(), db = await phone(tester);
    FilePickerPlatform.instance = picker;
    await tester.runAsync(() => db.notes.save({'id': 'n', 'title': 'Mine'}));
    await show(tester, db, const SettingsPage());
    await tap(tester, find.text('Export data'));
    expect(find.textContaining('isn\'t protected'), findsOneWidget);
    await tap(tester, button('Save to a folder'));
    await see(tester, find.text('Export saved'));
    expect((jsonDecode(picker.saved!) as Map)['notes'], hasLength(1));

    Future<void> import(List<int>? bytes) async {
      picker.picked = bytes;
      await tap(tester, find.text('Import an export file'));
    }

    await import(null);
    expect(find.byType(AlertDialog), findsNothing);
    await import([1, 2, 3]);
    await see(tester, find.text('Import failed'));
    await tap(tester, find.text('Close'));
    await import(utf8.encode(picker.saved!));
    await see(tester, find.text('Everything in that file is already here.'));
    await tap(tester, find.text('Close'));
    await import(
      utf8.encode(
        jsonEncode({
          'app': 'TaskPulse',
          'notes': [
            {'id': 'a'},
            {'id': 'b'},
          ],
          'habits': [
            {'id': 'h', 'name': 'Read'},
          ],
        }),
      ),
    );
    await see(tester, find.text('Added:\n2 notes\n1 habit'));
    await stop(tester, db);
  });

  testWidgets('sharing an export leaves no readable copy behind', (tester) async {
    final db = await phone(tester), folder = (await tester.runAsync(() => Directory.systemTemp.createTemp()))!;
    var shared = '';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/share'), (call) async {
      shared = File(((call.arguments as Map)['paths'] as List).single as String).readAsStringSync();
      return 'com.example.mail';
    });
    await show(tester, db, const SettingsPage());
    await tap(tester, find.text('Export data'));
    await tap(tester, find.text('Share'));
    await see(tester, find.text('Export shared'));
    expect((jsonDecode(shared) as Map)['app'], 'TaskPulse');
    expect(folder.listSync(), isEmpty);
    await stop(tester, db);
  });

  testWidgets('recently deleted', (tester) async {
    final db = await phone(tester);
    await tester.runAsync(() async {
      for (final name in ['First', 'Second', 'Third']) {
        await db.notes.save({'id': name, 'title': name});
        await db.notes.delete(name);
      }
    });
    await show(tester, db, const SettingsPage());
    await tap(tester, find.text('Recently deleted'));
    await see(tester, find.byType(TrashPage));
    expect(find.text('Note · just now'), findsNWidgets(3));
    Finder inRow(String name, String tooltip) =>
        find.descendant(of: find.widgetWithText(ListTile, name), matching: find.byTooltip(tooltip));

    await tap(tester, inRow('First', 'Restore'));
    await see(tester, find.text('Note restored'));
    expect(db.notes.all().single['title'], 'First');
    await tap(tester, inRow('Second', 'Delete forever'));
    await tap(tester, find.widgetWithText(TextButton, 'Delete'));
    await until(tester, () => db.trash.all().length == 1);
    await tap(tester, find.byTooltip('Delete all'));
    await tap(tester, find.widgetWithText(TextButton, 'Delete all'));
    await see(tester, find.text('Nothing here'));
    await stop(tester, db);
  });

  testWidgets('restoring the expense of a paid bill takes the money off and pays the bill again', (tester) async {
    final db = await phone(tester), fin = FinanceController(db), month = fin.currentMonth;
    final bill = (await tester.runAsync(() async {
      await fin.saveWallet('SBI', 10000);
      final bill = await fin.saveBill(month, 'Rent', 4000, 'SBI');
      await fin.setBillStatus(bill['id'], month, paid);
      await fin.deleteSpend(fin.spends().single['id']);
      return bill;
    }))!;
    String status() => FinanceController.statusIn(fin.billStatusesIn(month), bill['id']);
    expect((fin.balanceOf('SBI'), status()), (10000, pending));

    await start(tester, db);
    await tap(tester, find.text('More').last);
    await tap(tester, find.text('Settings'));
    await tap(tester, find.text('Recently deleted'));
    await see(tester, find.text('Expense · just now'));
    await tap(
      tester,
      find.descendant(of: find.widgetWithText(ListTile, 'BILL: Rent'), matching: find.byTooltip('Restore')),
    );
    await see(tester, find.text('Expense restored'));
    expect((fin.balanceOf('SBI'), status()), (6000, paid));
    expect(fin.spends().single['where'], 'BILL: Rent');
    expect(db.trash.all(), isEmpty);
    await stop(tester, db);
  });

  testWidgets('searching', (tester) async {
    final db = await phone(tester);
    await tester.runAsync(() async {
      await db.notes.save({'id': 'n', 'title': 'Bank visit', 'content': '<p>Take the papers</p>'});
      await db.passwords.save({'id': 'p', 'service': 'Bank', 'username': 'asha', 'password': 'x'});
      await db.habits.save({'id': 'h', 'name': 'Read'});
    });
    await show(tester, db, const SearchPage());
    expect(tester.widget<TextField>(find.byType(TextField)).autofocus, isTrue);
    await tester.enterText(find.byType(TextField), 'bank');
    await tester.pump(const Duration(milliseconds: 300));
    for (final text in ['Notes', 'Bank visit', 'Take the papers', 'Passwords', 'Bank', 'asha']) {
      expect(find.text(text), findsOneWidget);
    }
    await tester.enterText(find.byType(TextField), 'zebra');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('No results'), findsOneWidget);
    await tap(tester, find.byTooltip('Clear'));
    expect(find.text('Find anything by its text'), findsOneWidget);
    await stop(tester, db);
  });

  testWidgets('the safety banner', (tester) async {
    final db = await phone(tester);
    Future<void> banner() => show(tester, db, const Scaffold(body: SafetyBanner()));
    await banner();
    expect(find.byType(Card), findsNothing);
    await tester.runAsync(() async {
      for (var i = 0; i < 10; i++) {
        await db.notes.save({'title': '$i'});
      }
    });
    await banner();
    expect(find.text('Export data'), findsOneWidget);
    await tap(tester, find.text('Connect a database'));
    expect(find.text('Connect your database'), findsOneWidget);
    await banner();
    await tap(tester, find.text('Don\'t remind me'));
    expect(find.byType(Card), findsNothing);
    await stop(tester, db);
  });

  for (final (dimensions, scale) in const [(Size(320, 640), 2.0), (Size(1100, 800), 1.0)]) {
    testWidgets('everything fits ${dimensions.width.round()} wide at $scale x text', (tester) async {
      size(tester, dimensions, scale);
      final server = MemoryRemote(), db = await phone(tester, server: server);
      await tester.runAsync(() async {
        for (var i = 0; i < 10; i++) {
          await db.notes.save({
            'id': '$i',
            'title': 'A rather long title for note number $i that has to wrap somewhere',
          });
        }
        await db.notes.delete('1');
      });

      Future<void> visit(String row) async {
        await tap(tester, find.text(row));
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -2000), warnIfMissed: false);
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      await show(tester, db, const Scaffold(body: SingleChildScrollView(child: SafetyBanner())));
      await show(tester, db, const SettingsPage());
      final rows = [
        'Asha',
        'Delete account',
        'Connect a database',
        'Theme',
        'Currency',
        'Export data',
        'Recently deleted',
        'How your data is kept',
      ];
      for (final row in rows) {
        await visit(row);
      }
      notifications.state.value = NotificationPermission.denied;
      await tester.runAsync(() => db.auth.connectDatabase(uri));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -5000));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 5000));
      await tester.pumpAndSettle();
      await visit('Delete account');

      await show(tester, db, const SearchPage());
      await tester.enterText(find.byType(TextField), 'note number');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ListTile), findsWidgets);

      final fresh = await phone(tester, signedIn: false);
      for (final choice in ['I already use TaskPulse on my computer', 'I\'m new here']) {
        await show(tester, fresh, const SignInPage());
        await tap(tester, find.text(choice));
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        await tester.pump();
        await tap(tester, find.byType(FilledButton));
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pump();
      }
      await stop(tester, db);
    });
  }

  testWidgets('a note opens from search', (tester) async {
    final db = await phone(tester);
    await tester.runAsync(() => db.notes.save({'id': 'n', 'title': 'Bank visit', 'content': ''}));
    await start(tester, db);
    Navigator.of(tester.element(find.byType(Shell))).push(MaterialPageRoute<void>(builder: (_) => const SearchPage()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'bank');
    await tester.pump(const Duration(milliseconds: 300));
    await tap(tester, find.text('Bank visit'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsNothing);
    expect(find.byType(NoteEditor), findsOneWidget);
    await stop(tester, db);
  });
}
