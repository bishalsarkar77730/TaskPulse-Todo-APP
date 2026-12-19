import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/ink.dart';
import 'package:taskpulse/controllers/ink_notes.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/pages/notes/ink_editor.dart';
import 'package:taskpulse/pages/notes/ink_surface.dart';
import 'package:taskpulse/pages/notes/ink_toolbar.dart';
import 'package:taskpulse/pages/notes/notes_page.dart';
import 'package:taskpulse/services/note_files.dart';

import 'support.dart';

extension on WidgetTester {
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

  Future<void> open(AppDatabase db, Widget page) async {
    await pumpWidget(
      ChangeNotifierProvider.value(
        value: db,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: FlutterQuillLocalizations.localizationsDelegates,
          home: page,
        ),
      ),
    );
    await pumpAndSettle();
  }

  Future<void> draw(Offset from, List<Offset> moves, {PointerDeviceKind kind = PointerDeviceKind.touch}) async {
    final gesture = await startGesture(from, kind: kind);
    for (final move in moves) {
      await gesture.moveBy(move);
      await pump();
    }
    await gesture.up();
    await pump();
  }

  Future<void> autosave() async {
    await pump(const Duration(milliseconds: 1100));
    await settle();
  }

  Offset get surface => getCenter(find.byType(InkSurface));

  Future<void> tool(String tip) async {
    final bar = find.descendant(of: find.byType(InkToolbar), matching: find.byType(Scrollable));
    if (bar.evaluate().isNotEmpty) await scrollUntilVisible(find.byTooltip(tip), 60, scrollable: bar);
    await tap(find.byTooltip(tip));
    await pump();
  }
}

List<InkPage> _pages(AppDatabase db) => InkNotes(db).pages('${db.notes.all().firstWhere(InkNotes.isInk)['id']}');

void main() {
  setUp(() async {
    final folder = await Directory.systemTemp.createTemp('taskpulse-files-');
    NoteFiles.documents = () async => folder;
  });

  testWidgets('the editor toolbar draws, erases, undoes and selects', (tester) async {
    tester.screen(const Size(400, 850));
    final db = await tester.real(signedInPhone);
    final note = await tester.real(() => InkNotes(db).create(InkKind.notebook, title: 'Physics'));
    await tester.open(db, InkEditor(note));
    expect(find.text('Physics'), findsOneWidget);
    for (final tip in ['Pen', 'Highlighter', 'Eraser', 'Lasso select', 'Colour and width', 'Undo', 'Redo']) {
      expect(find.byTooltip(tip), findsOneWidget, reason: tip);
    }
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo)).onPressed, isNull);

    final centre = tester.surface;
    await tester.draw(centre, const [Offset(30, 0), Offset(30, 10), Offset(30, 0)]);
    expect(find.text('Editing'), findsOneWidget);
    await tester.autosave();
    expect(_pages(db).single.strokes, hasLength(1));
    final stroke = _pages(db).single.strokes.single;
    expect(stroke.tool, 'pen');
    expect(stroke.color, '#000000');
    expect(stroke.points.every((p) => p.p == 0), isTrue);
    expect(db.notes.get('${note['id']}')!['page_count'], 1);

    await tester.tap(find.byTooltip('Highlighter'));
    await tester.pump();
    await tester.draw(centre + const Offset(0, 60), const [Offset(40, 0), Offset(40, 0)]);
    await tester.autosave();
    expect([for (final s in _pages(db).single.strokes) s.tool], ['pen', 'highlighter']);

    await tester.tap(find.byTooltip('Undo'));
    await tester.autosave();
    expect(_pages(db).single.strokes, hasLength(1));
    await tester.tap(find.byTooltip('Redo'));
    await tester.autosave();
    expect(_pages(db).single.strokes, hasLength(2));

    await tester.tap(find.byTooltip('Eraser'));
    await tester.pump();
    await tester.draw(centre + const Offset(50, -40), const [Offset(0, 40), Offset(0, 40)]);
    await tester.autosave();
    expect([for (final s in _pages(db).single.strokes) s.tool], ['highlighter']);

    await tester.tap(find.byTooltip('Pen'));
    await tester.pump();
    await tester.draw(centre + const Offset(0, 150), const [Offset(30, 0), Offset(30, 0)]);
    await tester.autosave();
    expect(_pages(db).single.strokes, hasLength(2));
    await tester.draw(centre + const Offset(30, 120), const [
      Offset(0, 30),
      Offset(0, 30),
    ], kind: PointerDeviceKind.invertedStylus);
    await tester.draw(centre + const Offset(0, 200), const [Offset(30, 0), Offset(30, 0)]);
    await tester.autosave();
    expect([for (final s in _pages(db).single.strokes) s.tool], ['highlighter']);
    await tester.real(() => Future<void>.delayed(const Duration(milliseconds: 700)));

    await tester.tap(find.byTooltip('Lasso select'));
    await tester.pump();
    await tester.draw(centre + const Offset(-20, 40), const [
      Offset(150, 0),
      Offset(0, 60),
      Offset(-150, 0),
      Offset(0, -55),
    ]);
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Copy selection'));
    await tester.pump();
    await tester.tap(find.byTooltip('Delete selection'));
    await tester.autosave();
    expect(_pages(db).single.strokes, isEmpty);
    await tester.tap(find.byTooltip('Paste'));
    await tester.autosave();
    expect(_pages(db).single.strokes.single.tool, 'highlighter');
    await tester.tap(find.byTooltip('Done'));
    await tester.pump();

    await tester.tap(find.byTooltip('Colour and width'));
    await tester.pumpAndSettle();
    expect(find.byType(ColourGrid), findsOneWidget);
    expect(find.bySemanticsLabel('Pink'), findsOneWidget);
    await tester.tap(find.byTooltip('Pink'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Pen'));
    await tester.pump();
    await tester.draw(centre + const Offset(-100, -100), const [Offset(20, 20), Offset(20, 20)]);
    await tester.autosave();
    expect(_pages(db).single.strokes.last.color, '#DB2777');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('pen only lets fingers scroll while the stylus writes with pressure', (tester) async {
    tester.screen(const Size(400, 850));
    final db = await tester.real(signedInPhone);
    final note = await tester.real(() => InkNotes(db).create(InkKind.notebook));
    await tester.real(() => db.setSetting('ink_pen_only', true));
    await tester.open(db, InkEditor(note));
    await tester.tap(find.byTooltip('Pen'));
    await tester.pump();
    await tester.draw(tester.surface, const [Offset(0, -30), Offset(0, -30)]);
    await tester.autosave();
    expect(_pages(db).single.strokes, isEmpty);

    final at = tester.surface;
    PointerEvent stylus(Offset position, double pressure, {bool down = false}) => down
        ? PointerDownEvent(
            pointer: 70,
            position: position,
            kind: PointerDeviceKind.stylus,
            pressure: pressure,
            pressureMin: 0,
            pressureMax: 1,
            buttons: kPrimaryButton,
          )
        : PointerMoveEvent(
            pointer: 70,
            position: position,
            kind: PointerDeviceKind.stylus,
            pressure: pressure,
            pressureMin: 0,
            pressureMax: 1,
            buttons: kPrimaryButton,
          );
    await tester.sendEventToBinding(stylus(at, 0.5, down: true));
    for (var i = 1; i <= 3; i++) {
      await tester.sendEventToBinding(stylus(at + Offset(20.0 * i, 0), 0.25 * i));
      await tester.pump();
    }
    await tester.sendEventToBinding(
      PointerUpEvent(pointer: 70, position: at + const Offset(60, 0), kind: PointerDeviceKind.stylus),
    );
    await tester.autosave();
    final stroke = _pages(db).single.strokes.single;
    expect(stroke.points.map((p) => p.p), [128, 64, 128, 191]);
    expect(stroke.joined, isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the notebook filter shows only that notebook', (tester) async {
    tester.screen(const Size(400, 850));
    final db = await tester.real(signedInPhone);
    await tester.real(() async {
      await db.notes.save({'id': 'a', 'title': 'Groceries', 'content': '<p>milk</p>', 'notebook': 'Home'});
      await db.notes.save({'id': 'b', 'title': 'Standup', 'content': '<p>notes</p>', 'notebook': 'Work'});
      await db.notes.save({'id': 'c', 'title': 'Loose', 'content': '<p>x</p>'});
      await InkNotes(db).create(InkKind.notebook, title: 'Sketches', notebook: 'Work');
    });
    await tester.open(db, const NotesPage());
    for (final chip in ['All notes', 'Home', 'Work']) {
      expect(find.widgetWithText(ChoiceChip, chip), findsOneWidget);
    }
    expect(find.text('Loose'), findsOneWidget);
    expect(find.byIcon(Icons.draw_outlined), findsWidgets);
    expect(find.text('Handwritten · 1 page'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Work'));
    await tester.pumpAndSettle();
    expect(find.text('Standup'), findsOneWidget);
    expect(find.text('Sketches'), findsOneWidget);
    expect(find.text('Groceries'), findsNothing);
    expect(find.text('Loose'), findsNothing);
    await tester.enterText(find.byType(TextField), 'stand');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.settle();
    expect(find.text('Standup'), findsOneWidget);
    expect(find.text('Sketches'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'All notes'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Loose'));
    await tester.pumpAndSettle();
    expect(find.text('Move to notebook'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Archive');
    await tester.tap(find.widgetWithText(FilledButton, 'Move'));
    await tester.settle();
    expect(db.notes.get('c')!['notebook'], 'Archive');
    expect(db.notes.get('c')!.containsKey('kind'), isFalse);
    expect(find.widgetWithText(ChoiceChip, 'Archive'), findsOneWidget);
    await tester.dragUntilVisible(
      find.widgetWithText(ChoiceChip, 'Work'),
      find.byType(ChoiceChip).first,
      const Offset(-60, 0),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.widgetWithText(ChoiceChip, 'Work'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Work'), 'Office');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.settle();
    expect(db.notes.get('b')!['notebook'], 'Office');
    expect(find.widgetWithText(ChoiceChip, 'Work'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Office'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the new chooser makes each kind of note', (tester) async {
    tester.screen(const Size(400, 850));
    final db = await tester.real(signedInPhone);
    await tester.open(db, const NotesPage());
    await tester.tap(find.byTooltip('New'));
    await tester.pumpAndSettle();
    for (final option in ['Note', 'Handwritten notebook', 'Whiteboard', 'Import PDF']) {
      expect(find.text(option), findsOneWidget, reason: option);
    }
    await tester.tap(find.text('Handwritten notebook'));
    await tester.settle();
    expect(find.byType(InkEditor), findsOneWidget);
    expect(find.byType(InkSurface), findsOneWidget);
    final notebook = db.notes.all().single;
    expect(notebook['kind'], 'ink');
    expect(_pages(db).single.background, 'lines');
    await tester.pageBack();
    await tester.settle();

    await tester.tap(find.byTooltip('New'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Whiteboard'));
    await tester.settle();
    await tester.tool('Next page');
    expect(find.text('1/1'), findsOneWidget);
    await tester.tool('Add page');
    await tester.settle();
    expect(find.text('2/2'), findsOneWidget);
    final board = db.notes.all().firstWhere((n) => n['title'] == 'Whiteboard');
    expect(board['page_count'], 2);
    expect(InkNotes(db).pages('${board['id']}').every((p) => p.isBoard), isTrue);
    await tester.pageBack();
    await tester.settle();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the scratchpad opens straight away and is reused', (tester) async {
    tester.screen(const Size(400, 850));
    final db = await tester.real(signedInPhone);
    await tester.open(db, const NotesPage());
    await tester.tap(find.byTooltip('Scratchpad'));
    await tester.settle();
    expect(find.byType(InkEditor), findsOneWidget);
    expect(find.text('Scratchpad'), findsOneWidget);
    await tester.tap(find.byTooltip('Pen'));
    await tester.pump();
    await tester.draw(tester.surface, const [Offset(20, 0), Offset(20, 5)]);
    expect(find.text('Editing'), findsOneWidget);
    await tester.pageBack();
    await tester.settle();
    expect(find.text('Scratchpad · 1 page'), findsOneWidget);
    await tester.tap(find.byTooltip('Scratchpad'));
    await tester.settle();
    expect(db.notes.all(), hasLength(1));
    expect(_pages(db).single.strokes, hasLength(1));
    expect(_pages(db).single.isBoard, isTrue);
    await tester.pageBack();
    await tester.settle();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the whiteboard fills the screen and the menu can turn it and set pen only', (tester) async {
    tester.screen(const Size(400, 850));
    final db = await tester.real(signedInPhone);
    await tester.open(db, const NotesPage());
    await tester.tap(find.byTooltip('Scratchpad'));
    await tester.settle();
    final surface = tester.state<InkSurfaceState>(find.byType(InkSurface));
    final view = tester.getSize(find.byType(InkSurface));
    final page = _pages(db).single;
    expect(page.w * surface.scale, greaterThanOrEqualTo(view.width - 0.5));
    expect(page.h * surface.scale, greaterThanOrEqualTo(view.height - 0.5));
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Turn sideways'), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
    await tester.tap(find.text('Pen only'));
    await tester.settle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_box), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.settle();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the page list fits 320 px with large text and reorders pages', (tester) async {
    tester.screen(const Size(320, 640), textScale: 2);
    final db = await tester.real(signedInPhone);
    final note = await tester.real(() async {
      final note = await InkNotes(db).create(InkKind.notebook, title: 'A rather long notebook title for a phone');
      for (var i = 0; i < 3; i++) {
        await InkNotes(db).addPage('${note['id']}');
      }
      return note;
    });
    final first = _pages(db).first.id;
    await tester.open(db, InkEditor(note));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pages'));
    await tester.pumpAndSettle();
    expect(find.byType(InkPageList), findsOneWidget);
    expect(find.text('Page 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Page 1 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move down'));
    await tester.settle();
    expect(_pages(db)[1].id, first);
    await tester.tap(find.byTooltip('Page 1 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete page'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.settle();
    expect(_pages(db), hasLength(3));
    expect(db.notes.get('${note['id']}')!['page_count'], 3);
    await tester.scrollUntilVisible(find.text('Page 3'), 100);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Page 3'));
    await tester.settle();
    expect(find.byType(InkSurface), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the notes page fits 320 px with large text', (tester) async {
    tester.screen(const Size(320, 640), textScale: 2);
    final db = await tester.real(signedInPhone);
    await tester.real(() async {
      await InkNotes(db).create(InkKind.notebook, title: 'Handwritten lecture notes', notebook: 'University');
      await db.notes.save({'id': 't', 'title': 'Typed', 'content': '<p>x</p>', 'notebook': 'Personal'});
    });
    await tester.open(db, const NotesPage());
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('New'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Note'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.settle();
    await tester.tap(find.text('Handwritten lecture notes'));
    await tester.settle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Colour and width'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  test('ink pages are synced like other records', () async {
    expect((await signedInPhone()).repositories.map((r) => r.name), contains('ink_pages'));
    final page = InkPage(noteId: 'n', index: 0, w: a4Page.w, h: a4Page.h).toJson();
    expect(page.keys.toSet(), {'id', 'note_id', 'index', 'w', 'h', 'background', 'pdf', 'strokes', 'created_at'});
    expect(page['pdf'], isNull);
  });
}
