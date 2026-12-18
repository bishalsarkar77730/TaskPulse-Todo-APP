import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/controllers/saved_notes.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/sync.dart';
import 'package:taskpulse/pages/money/saved_notes_row.dart';
import 'package:taskpulse/services/spending.dart';

import 'spending_test.dart' show FakeSpending;
import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('saved notes list', () {
    test('is trimmed, unique without case and at most 30 long', () {
      expect(tidyNotes([' Lunch ', 'lunch', '', 'Rent', 4, null, 'LUNCH']), ['Lunch', 'Rent']);
      expect(tidyNotes([for (var i = 0; i < 40; i++) 'Note $i']).length, savedNotesMost);
    });

    test('reads a list or the JSON of one', () {
      expect(readNotes(['A', 'b']), ['A', 'b']);
      expect(readNotes(jsonEncode(['A', 'a', 'B'])), ['A', 'B']);
      expect(readNotes('not json'), isEmpty);
      expect(readNotes({'a': 1}), isEmpty);
      expect(readNotes(null), isEmpty);
    });

    test('adds at the end and removes without case', () {
      expect(withNote(['Lunch'], ' Rent '), ['Lunch', 'Rent']);
      expect(withNote(['Lunch'], 'LUNCH'), ['Lunch']);
      expect(withoutNote(['Lunch', 'Rent'], 'lunch'), ['Rent']);
      expect(hasNote(['Lunch'], ' lunch '), isTrue);
    });

    test('a full list takes no more', () {
      final full = [for (var i = 0; i < savedNotesMost; i++) 'Note $i'];
      expect(withNote(full, 'One more'), full);
    });

    test('edits from the phone apply in order', () {
      expect(
        applyNoteEdits(
          ['Lunch'],
          [
            {'op': 'add', 'text': 'Rent'},
            {'op': 'remove', 'text': 'LUNCH'},
            {'op': 'add', 'text': 'Lunch'},
            {'op': 'rename', 'text': 'x'},
            'junk',
            {'op': 'add'},
          ],
        ),
        ['Rent', 'Lunch'],
      );
    });

    test('a payee finds the saved note it matches', () {
      final notes = ['Swiggy dinner', 'Rent', 'Petrol'];
      expect(noteForPayee('SWIGGY', notes), 'Swiggy dinner');
      expect(noteForPayee('HP PETROL PUMP', notes), 'Petrol');
      expect(noteForPayee('Amazon', notes), isNull);
      expect(noteForPayee('ab', notes), isNull);
      expect(noteForPayee(null, notes), isNull);
    });
  });

  group('saved notes setting', () {
    late AppDatabase db;
    setUp(() async => db = await signedInPhone());

    test('syncs', () => expect(syncedSettings, contains(savedNotesKey)));

    test('adds, refuses repeats and removes', () async {
      final saved = SavedNotes(db);
      expect(await saved.add(' Lunch '), isTrue);
      expect(await saved.add('lunch'), isFalse);
      expect(await saved.add('  '), isFalse);
      expect(await saved.add('Rent'), isTrue);
      expect(db.setting(savedNotesKey), ['Lunch', 'Rent']);
      await saved.remove('LUNCH');
      expect(saved.all, ['Rent']);
    });

    test('edits made in the payment pop-up come back and are saved', () async {
      await SavedNotes(db).add('Lunch');
      final phone = FakeSpending()
        ..edits = [
          {'id': '1', 'user': db.userId, 'op': 'add', 'text': 'Petrol'},
          {'id': '2', 'user': db.userId, 'op': 'remove', 'text': 'lunch'},
          {'id': '3', 'user': 'someone-else', 'op': 'add', 'text': 'Theirs'},
        ];
      final spending = NoteSpending(db, platform: phone);
      expect(await spending.applyNoted(), 0);
      expect(SavedNotes(db).all, ['Petrol']);
      expect(phone.edits, isEmpty);
    });

    test('travel to the pop-up with the form', () async {
      await SavedNotes(db).addAll(['Lunch', 'Rent']);
      await FinanceController(db).saveWallet('SBI', 100);
      final phone = FakeSpending();
      final spending = NoteSpending(db, platform: phone);
      await spending.start(visible: false);
      await spending.turnOn(const []);
      expect(phone.forms.last?['notes'], ['Lunch', 'Rent']);
      spending.dispose();
    });
  });

  testWidgets('the chip row fills, saves and removes descriptions', (tester) async {
    final db = await tester.runAsync(signedInPhone);
    await tester.runAsync(() => SavedNotes(db!).add('Lunch'));
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: SavedNotesRow(db: db!, controller: controller)),
      ),
    );
    await tester.tap(find.text('Lunch'));
    expect(controller.text, 'Lunch');

    controller.text = 'Petrol';
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(SavedNotes(db).all, ['Lunch', 'Petrol']);
    expect(find.text('Petrol'), findsOneWidget);

    await tester.longPress(find.text('Lunch'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Remove'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(SavedNotes(db).all, ['Petrol']);
  });
}

extension on SavedNotes {
  Future<void> addAll(List<String> notes) async {
    for (final note in notes) {
      await add(note);
    }
  }
}
