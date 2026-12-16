import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/vault.dart';
import 'package:taskpulse/core/crypto.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/pages/notes/notes_page.dart';
import 'package:taskpulse/pages/notes/note_toolbar.dart';
import 'package:taskpulse/pages/passwords/entry_sheets.dart';
import 'package:taskpulse/pages/passwords/passwords_page.dart';

import 'support.dart';

const _master = 'correct horse 1';
const _table = '<p>Before</p><table border="1"><tr><td>Rent</td><td>900</td></tr></table>';

extension on WidgetTester {
  /// Lets storage and other real work finish, then shows the result.
  Future<void> settle() async {
    for (var i = 0; i < 4; i++) {
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await pump();
    }
    await pumpAndSettle();
  }

  Future<T> real<T>(Future<T> Function() work) async => (await runAsync(work)) as T;

  void screen(Size size, {double textScale = 1}) {
    view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(view.reset);
    addTearDown(platformDispatcher.clearTextScaleFactorTestValue);
  }

  QuillController get body => widget<QuillEditor>(find.byType(QuillEditor)).controller;

  /// Types at the end of the open note.
  Future<void> type(String text) async {
    final end = body.document.length - 1;
    body.replaceText(end, 0, text, TextSelection.collapsed(offset: end + text.length));
    await pump();
  }

  /// Waits for the note to save itself.
  Future<void> autosave() async {
    await pump(const Duration(seconds: 1));
    await settle();
  }
}

Future<VaultController> _open(WidgetTester tester, AppDatabase db, Widget page) async {
  if (tester.view.devicePixelRatio != 1) tester.screen(const Size(400, 850));
  final vault = VaultController(db,
      deriveKey: (master, salt) async => Fernet(pbkdf2Sync(master, salt, 2)));
  addTearDown(vault.dispose);
  await tester.pumpWidget(MultiProvider(
    providers: [ChangeNotifierProvider.value(value: db), ChangeNotifierProvider.value(value: vault)],
    child: MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: FlutterQuillLocalizations.localizationsDelegates,
      home: page,
    ),
  ));
  await tester.pumpAndSettle();
  return vault;
}

void main() {
  group('notes', () {
    testWidgets('write a new one', (tester) async {
      final db = await tester.real(signedInPhone);
      await _open(tester, db, const NotesPage());
      expect(find.text('No notes yet'), findsOneWidget);

      // Opening and leaving an empty one stores nothing.
      await tester.tap(find.byTooltip('New note'));
      await tester.pumpAndSettle();
      expect(find.text('New note'), findsOneWidget);
      await tester.pageBack();
      await tester.settle();
      expect(db.notes.all(), isEmpty);

      await tester.tap(find.byTooltip('New note'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Trip');
      await tester.pump();
      expect(find.text('Editing'), findsOneWidget);
      await tester.autosave();
      expect(find.text('Saved'), findsOneWidget);
      expect(db.notes.all().single['title'], 'Trip');

      await tester.tap(find.byTooltip('Bold'));
      await tester.type('boots');
      await tester.tap(find.byTooltip('Bulleted list'));
      await tester.pump();
      await tester.pageBack(); // saves without waiting
      await tester.settle();
      final note = db.notes.all().single;
      expect(note['content'], contains('<ul'));
      expect(note['content'], contains('font-weight:700;">boots</span>'));
      expect(note['is_sticky'], isFalse);
      expect(find.text('boots'), findsOneWidget); // the preview
    });

    testWidgets('looking at a note changes nothing', (tester) async {
      final db = await tester.real(signedInPhone);
      await tester.real(() => db.notes.save({'id': 'n', 'title': 'Old', 'content': '<p>a  <b>b</b></p>'}));
      final before = db.notes.get('n');
      await _open(tester, db, const NotesPage());
      await tester.tap(find.text('Old'));
      await tester.autosave();
      await tester.pageBack();
      await tester.settle();
      expect(db.notes.get('n'), before);
    });

    testWidgets('delete and undo, including the last words', (tester) async {
      final db = await tester.real(signedInPhone);
      await tester.real(() => db.notes.save({'id': 'n', 'title': 'Old', 'content': '<p>text</p>'}));
      await _open(tester, db, const NotesPage());
      await tester.tap(find.text('Old'));
      await tester.pumpAndSettle();
      await tester.type(' and more');
      await tester.tap(find.byTooltip('Delete note'));
      await tester.settle();
      expect(db.notes.get('n'), isNull);
      expect(find.text('No notes yet'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.settle();
      expect(db.notes.get('n')!['content'], contains('text and more'));
      expect(find.text('Old'), findsOneWidget);
    });

    testWidgets('changes from another device', (tester) async {
      final db = await tester.real(signedInPhone);
      await tester.real(() => db.notes.save({'id': 'n', 'title': 'One', 'content': '<p>first</p>'}));
      await _open(tester, db, const NotesPage());
      await tester.tap(find.text('One'));
      await tester.pumpAndSettle();

      Future<void> elsewhere(Json changes) async {
        unawaited(db.notes.save({...db.notes.get('n')!, ...changes}));
        await tester.settle();
      }

      await elsewhere({'content': '<p>second</p>', 'is_sticky': true});
      expect(tester.body.document.toPlainText(), 'second\n');

      // Not while writing: what was typed here wins, the new title stays.
      await tester.type(' mine');
      await elsewhere({'content': '<p>third</p>', 'title': 'Two'});
      expect(tester.body.document.toPlainText(), 'second mine\n');
      await tester.autosave();
      final note = db.notes.get('n')!;
      expect(note['content'], contains('second mine'));
      expect((note['title'], note['is_sticky']), ('Two', true));
      expect(find.text('Two'), findsWidgets);

      await tester.real(() => db.notes.delete('n'));
      await tester.pumpAndSettle();
      expect(find.text('This note was deleted.'), findsOneWidget);
      expect(find.byType(QuillEditor), findsNothing);
    });

    testWidgets('a note with a table is read-only, except its title', (tester) async {
      final db = await tester.real(signedInPhone);
      await tester.real(() => db.notes.save({'id': 'n', 'title': 'Budget', 'content': _table}));
      await _open(tester, db, const NotesPage());
      await tester.tap(find.text('Budget'));
      await tester.pumpAndSettle();
      expect(find.text('This note has a table. Edit it on your computer.'), findsOneWidget);
      expect(find.byType(HtmlWidget), findsOneWidget);
      expect(find.byType(QuillEditor), findsNothing);
      expect(find.byType(NoteToolbar), findsNothing);
      await tester.enterText(find.byType(TextField), 'Budget 2027');
      await tester.autosave();
      expect(db.notes.get('n'), containsPair('content', _table));
      expect(db.notes.get('n'), containsPair('title', 'Budget 2027'));
    });

    testWidgets('links are added and removed', (tester) async {
      final db = await tester.real(signedInPhone);
      await tester.real(() => db.notes.save({'id': 'n', 'title': 'L', 'content': '<p>see </p>'}));
      await _open(tester, db, const NotesPage());
      await tester.tap(find.text('L'));
      await tester.pumpAndSettle();
      tester.body.updateSelection(const TextSelection.collapsed(offset: 4), ChangeSource.local);
      await tester.tap(find.byTooltip('Link'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'https://'), 'javascript:alert(1)');
      await tester.tap(find.widgetWithText(FilledButton, 'Add link'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a web or email address.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'https://'), 'example.com');
      await tester.tap(find.widgetWithText(FilledButton, 'Add link'));
      await tester.autosave();
      expect(db.notes.get('n')!['content'], contains('<a href="https://example.com">example.com</a>'));

      tester.body.updateSelection(const TextSelection.collapsed(offset: 8), ChangeSource.local);
      await tester.tap(find.byTooltip('Link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove link'));
      await tester.autosave();
      expect(db.notes.get('n')!['content'], isNot(contains('<a')));
      expect(db.notes.get('n')!['content'], contains('example.com'));
    });

    testWidgets('list and note side by side on tablets', (tester) async {
      tester.screen(const Size(1100, 800));
      final db = await tester.real(signedInPhone);
      await tester.real(() => db.notes.save({'id': 'a', 'title': 'First', 'content': '<p>one</p>'}));
      await tester.real(() => db.notes.save({'id': 'b', 'title': 'Second', 'content': '<p>two</p>'}));
      await _open(tester, db, const NotesPage());
      expect(find.text('No note open'), findsOneWidget);
      await tester.tap(find.text('First'));
      await tester.pumpAndSettle();
      await tester.type(' more');
      await tester.tap(find.text('Second')); // saves the first
      await tester.settle();
      expect(db.notes.get('a')!['content'], contains('one more'));
      expect(tester.body.document.toPlainText(), 'two\n');
      await tester.tap(find.byTooltip('New note'));
      await tester.pumpAndSettle();
      await tester.type('third');
      await tester.autosave();
      expect(db.notes.all(), hasLength(3));
      await tester.tap(find.byTooltip('Delete note'));
      await tester.settle();
      expect(db.notes.all(), hasLength(2));
      expect(find.text('No note open'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('passwords', () {
    late String? clipboard;
    setUp(() {
      clipboard = null;
      TestWidgetsFlutterBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
          (call) async {
        if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String?;
        if (call.method == 'Clipboard.getData') return {'text': clipboard ?? ''};
        return null;
      });
      TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('taskpulse/privacy'), (call) async {
        if (call.method == 'copySecret') clipboard = call.arguments as String?;
        return null;
      });
    });

    testWidgets('create a vault, lock it, unlock it', (tester) async {
      final db = await tester.real(signedInPhone);
      final vault = await _open(tester, db, const PasswordsPage());
      await tester.enterText(find.byType(TextField).first, 'correct horse 1');
      await tester.tap(find.text('Create vault'));
      await tester.pump();
      expect(find.text('The passwords do not match.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'correct horse 1');
      await tester.tap(find.text('Create vault'));
      await tester.settle();
      expect(find.text('No passwords saved'), findsOneWidget);

      await tester.tap(find.byTooltip('Lock'));
      await tester.pumpAndSettle();
      expect(vault.isUnlocked, isFalse);
      await tester.enterText(find.byType(TextField), 'wrong horse 1');
      await tester.tap(find.text('Unlock'));
      await tester.settle();
      expect(find.text('That password is not correct.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), _master);
      await tester.tap(find.text('Unlock'));
      await tester.settle();
      expect(find.text('No passwords saved'), findsOneWidget);
      vault.lock();
    });

    testWidgets('add, show, copy, edit, delete and undo', (tester) async {
      tester.screen(const Size(400, 1100));
      final db = await tester.real(signedInPhone);
      final vault = await _open(tester, db, const PasswordsPage());
      await tester.real(() => vault.createMaster(_master));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Add password'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a service name.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'GitHub, bank, email'), 'GitHub');
      await tester.enterText(find.widgetWithText(TextField, 'https://'), 'github.com');
      await tester.enterText(find.widgetWithText(TextField, 'Email or username'), 'asha');
      await tester.tap(find.text('Generate 18 characters'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.settle();
      final id = '${db.passwords.all().single['id']}';
      final generated = vault.reveal(id);
      expect(generated, hasLength(18));
      expect(find.text('Password saved'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.text('GitHub'));
      await tester.pumpAndSettle();
      expect(find.text(generated), findsNothing);
      expect(find.byTooltip('Open website'), findsOneWidget);
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(find.text(generated), findsOneWidget);
      await tester.pump(const Duration(seconds: 21));
      expect(find.text(generated), findsNothing);
      await tester.tap(find.byTooltip('Copy password').last);
      await tester.pump();
      expect(clipboard, generated);
      await tester.pump(const Duration(seconds: 31));
      expect(clipboard, '');

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text(generated), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, 'asha'), 'asha2');
      await tester.tap(find.text('Save changes'));
      await tester.settle();
      expect(vault.reveal(id), generated);
      expect(find.text('asha2'), findsOneWidget);

      await tester.tap(find.text('GitHub'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.settle();
      expect(db.passwords.all(), isEmpty);
      await tester.tap(find.text('Undo'));
      await tester.settle();
      expect(vault.reveal(id), generated);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No matches'), findsOneWidget);
      vault.lock();
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('locking closes an open entry', (tester) async {
      final db = await tester.real(signedInPhone);
      final vault = await _open(tester, db, const PasswordsPage());
      await tester.real(() => vault.createMaster(_master));
      await tester.real(() => vault.addEntry(service: 'Bank', username: 'me', password: 'secret'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(find.text('secret'), findsOneWidget);
      await tester.pump(const Duration(minutes: 6)); // nobody there
      await tester.pumpAndSettle();
      expect(find.text('secret'), findsNothing);
      expect(find.text('Username'), findsNothing);
      expect(find.text('Your vault is locked'), findsOneWidget);
    });

    test('only websites are opened', () {
      expect(websiteOf('github.com')?.toString(), 'https://github.com');
      expect(websiteOf('http://a.b/c?d=1')?.toString(), 'http://a.b/c?d=1');
      for (final bad in ['', 'my bank', 'javascript:alert(1)', 'file:///c:/x', 'tel:123', 'https://', 'intent://a.b']) {
        expect(websiteOf(bad), isNull, reason: bad);
      }
    });
  });

  testWidgets('everything fits, on small phones with large text and on tablets', (tester) async {
    final db = await tester.real(signedInPhone);
    const long = 'A rather long name that does not fit on one line of any phone';
    await tester.real(() async {
      await db.notes.save({
        'id': 'n', 'title': long, 'is_sticky': true, //
        'content': '<h2>$long</h2><ol><li>one<ul><li>$long</li></ul></li></ol>',
      });
      await db.notes.save({'id': 't', 'title': 'Table', 'content': _table});
    });
    for (final (size, scale) in const [(Size(320, 640), 2.0), (Size(1100, 800), 1.0), (Size(740, 360), 1.3)]) {
      tester.screen(size, textScale: scale);
      await _open(tester, db, NotesPage(key: UniqueKey()));
      final wide = size.width > 700;
      for (final title in [long, 'Table']) {
        await tester.ensureVisible(find.text(title).first);
        await tester.tap(find.text(title).first);
        await tester.pumpAndSettle();
        if (title == long) {
          await tester.ensureVisible(find.byTooltip('Bold'));
          tester.view.viewInsets = FakeViewPadding(bottom: size.height * .4); // the keyboard
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Bold'));
          await tester.pumpAndSettle();
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
        }
        if (!wide) await tester.pageBack();
        await tester.pumpAndSettle();
      }

      await _open(tester, db, const SizedBox());
      await tester.real(() => db.vault.delete('vault'));
      for (final entry in db.passwords.all()) {
        await tester.real(() => db.passwords.delete('${entry['id']}'));
      }
      final vault = await _open(tester, db, const PasswordsPage());
      await tester.scrollUntilVisible(find.text('Create vault'), 100, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Create vault'));
      await tester.pumpAndSettle();
      await tester.real(() => vault.createMaster(_master));
      await tester.real(() => vault.addEntry(
          service: long, username: 'a.very.long.address@example-company.com', password: 'secret',
          url: 'https://example.com/$long', notes: long));
      await tester.pumpAndSettle();
      await tester.tap(find.text(long));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.settle();
      await tester.tap(find.byTooltip('Lock'));
      await tester.pumpAndSettle();
      expect(find.text('Your vault is locked'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    }
  });
}
