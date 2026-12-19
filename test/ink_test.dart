import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/ink.dart';
import 'package:taskpulse/controllers/ink_notes.dart';
import 'package:taskpulse/controllers/notes.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/services/note_files.dart';
import 'package:taskpulse/services/pdf_platform.dart';

import 'support.dart';

const golden = 'ZADIAIAKAPb//+z/PAAA';
const goldenPoints = [InkPoint(100, 200, 128), InkPoint(110, 190, 255), InkPoint(90, 250, 0)];

InkStroke line(List<(int, int)> points, {int width = 20, String tool = pen}) =>
    InkStroke(tool: tool, color: '#000000', width: width, points: [for (final (x, y) in points) InkPoint(x, y)]);

class FakePdf implements PdfPlatform {
  FakePdf(this.sizes);
  final List<Size> sizes;
  final exports = <(String, List<Json>)>[];

  @override
  Future<List<Size>> pages(String path) async => sizes;

  @override
  Future<Uint8List?> render(String path, int page, int width) async => null;

  @override
  Future<void> export(String out, List<Json> pages) async => exports.add((out, pages));
}

void main() {
  group('point encoding', () {
    test('matches the shared golden value', () {
      expect(encodePoints(goldenPoints), golden);
      expect(base64.decode(golden), [
        0x64,
        0x00,
        0xC8,
        0x00,
        0x80,
        0x0A,
        0x00,
        0xF6,
        0xFF,
        0xFF,
        0xEC,
        0xFF,
        0x3C,
        0x00,
        0x00,
      ]);
      expect(decodePoints(golden), goldenPoints);
    });

    test('round trips any page coordinates', () {
      final random = Random(7);
      for (var run = 0; run < 50; run++) {
        final points = [
          for (var i = 0; i < 1 + random.nextInt(200); i++)
            InkPoint(random.nextInt(boardPage.w + 1), random.nextInt(boardPage.h + 1), random.nextInt(256)),
        ];
        final text = encodePoints(points);
        expect(base64.decode(text), hasLength(points.length * 5));
        expect(decodePoints(text), points);
      }
    });

    test('broken text gives no points', () {
      expect(decodePoints('not base64!'), isEmpty);
      expect(decodePoints(''), isEmpty);
    });

    test('pressure and width follow the spec', () {
      expect(pressureOf(0.5, 0, 1), 128);
      expect(pressureOf(0, 0, 1), 1);
      expect(pressureOf(1, 1, 1), 0);
      expect(widthAt(20, 0), 20);
      expect(widthAt(20, 255), closeTo(20, 1e-9));
      expect(widthAt(20, 1), closeTo(20 * (0.35 + 0.65 / 255), 1e-9));
    });

    test('a stroke keeps its record shape', () {
      final stroke = InkStroke(id: 's1', tool: pen, color: '#DC2626', width: 20, points: goldenPoints);
      expect(stroke.toJson(), {'id': 's1', 'tool': 'pen', 'color': '#DC2626', 'width': 20, 'pts': golden});
      final back = InkStroke.fromJson(stroke.toJson())!;
      expect(back.points, goldenPoints);
      expect(back.paintColor, const Color(0xFFDC2626));
      final marker = InkStroke(tool: highlighter, color: '#FACC15', width: 120, points: goldenPoints);
      expect(marker.paintColor.a, closeTo(0.35, 0.01));
      expect(marker.joined, isTrue);
    });

    test('segments run through the midpoints', () {
      final segments = strokeSegments(line([(0, 0), (100, 0), (100, 100)]));
      expect(segments, hasLength(3));
      expect((segments[0].x1, segments[0].y1), (50.0, 0.0));
      expect((segments[1].cx, segments[1].cy), (100.0, 0.0));
      expect((segments[1].x1, segments[1].y1), (100.0, 50.0));
      expect((segments[2].x1, segments[2].y1), (100.0, 100.0));
      final pressed = InkStroke(
        tool: pen,
        color: '#000000',
        width: 40,
        points: const [InkPoint(0, 0, 255), InkPoint(10, 0, 1), InkPoint(20, 0, 128)],
      );
      expect(pressed.joined, isFalse);
      expect(strokeSegments(pressed)[0].width, closeTo(40, 1e-9));
    });
  });

  group('hit testing', () {
    final stroke = line([(0, 0), (1000, 0)]);

    test('the eraser touches strokes near it', () {
      expect(strokeHit(stroke, const Offset(500, 15), 10), isTrue);
      expect(strokeHit(stroke, const Offset(500, 40), 10), isFalse);
      expect(strokeHit(stroke, const Offset(1030, 0), 10), isFalse);
      expect(strokeHit(line([(300, 300)]), const Offset(305, 305), 5), isTrue);
    });

    test('a fast eraser swipe still hits what it crossed', () {
      expect(strokeCrossed(stroke, const Offset(500, -500), const Offset(500, 500), 5), isTrue);
      expect(strokeCrossed(stroke, const Offset(-500, -500), const Offset(-500, 500), 5), isFalse);
    });

    test('the lasso takes strokes that are fully inside', () {
      const square = [Offset(-10, -10), Offset(1100, -10), Offset(1100, 100), Offset(-10, 100)];
      expect(insidePolygon(square, const Offset(5, 5)), isTrue);
      expect(insidePolygon(square, const Offset(2000, 5)), isFalse);
      expect(strokeInLasso(stroke, square), isTrue);
      expect(strokeInLasso(line([(0, 0), (2000, 0)]), square), isFalse);
      expect(strokeInLasso(stroke, square.take(2).toList()), isFalse);
    });

    test('moved and copied strokes', () {
      final moved = stroke.moved(10, -5);
      expect(moved.id, stroke.id);
      expect(moved.points.first, const InkPoint(10, -5));
      final copy = stroke.copied(dx: 200);
      expect(copy.id, isNot(stroke.id));
      expect(copy.points.last, const InkPoint(1200, 0));
      expect(stroke.recoloured('#2563EB').pts, stroke.pts);
    });
  });

  group('pages', () {
    test('sort by index, then id, with gaps', () {
      final pages = sortedPages([
        {'id': 'b', 'note_id': 'n', 'index': 5},
        {'id': 'c', 'note_id': 'n', 'index': 0},
        {'id': 'a', 'note_id': 'n', 'index': 5},
        {'id': 'd', 'note_id': 'n', 'index': 2},
      ]);
      expect([for (final p in pages) p.id], ['c', 'd', 'a', 'b']);
      final moved = movedPage(pages, 3, 0);
      expect([for (final p in moved) (p.id, p.index)], [('b', 0), ('c', 1), ('d', 2), ('a', 3)]);
    });

    test('a page record matches the shared format and keeps unknown fields', () {
      final page = InkPage.fromJson({
        'id': 'p1',
        'note_id': 'n1',
        'index': 0,
        'w': 5953,
        'h': 8419,
        'background': 'lines',
        'pdf': {'file': 'abc', 'page': 3},
        'strokes': [
          {'id': 's1', 'tool': 'pen', 'color': '#000000', 'width': 20, 'pts': golden},
        ],
        'created_at': '2026-12-19T10:00:00.000',
        'cover': 'later',
      });
      expect(page.pdfFile, 'abc');
      expect(page.pdfPage, 3);
      final json = page.toJson();
      expect(json['cover'], 'later');
      expect(json['pdf'], {'file': 'abc', 'page': 3});
      expect(json['strokes'], [
        {'id': 's1', 'tool': 'pen', 'color': '#000000', 'width': 20, 'pts': golden},
      ]);
      expect(InkPage.fromJson({'id': 'x', 'note_id': 'n'}).toJson()['pdf'], isNull);
      expect(InkPage.fromJson({'id': 'x', 'note_id': 'n', 'w': 24000, 'h': 16000}).isBoard, isTrue);
    });
  });

  group('ink notes', () {
    late AppDatabase db;
    late InkNotes ink;

    setUp(() async {
      db = await signedInPhone();
      ink = InkNotes(db);
      final folder = await Directory.systemTemp.createTemp('taskpulse-files-');
      NoteFiles.documents = () async => folder;
    });

    tearDown(() => PdfPlatform.instance = ChannelPdf());

    test('a notebook starts with one lined A4 page', () async {
      final note = await ink.create(InkKind.notebook, title: 'Physics', notebook: 'School');
      expect(note, containsPair('kind', 'ink'));
      expect(note, containsPair('page_count', 1));
      expect(note, containsPair('content', ''));
      expect(note, containsPair('is_sticky', false));
      expect(note, containsPair('notebook', 'School'));
      final page = db.inkPages.all().single;
      expect(page, containsPair('note_id', note['id']));
      expect((page['w'], page['h'], page['background'], page['index']), (5953, 8419, 'lines', 0));
      expect(page['strokes'], isEmpty);
      expect(page['created_at'], isNotNull);
      expect(page['updated_at'], isNotNull);
      expect(page['user_id'], 'user-1');
      expect(NotesController(db).preview(note), 'Handwritten · 1 page');
    });

    test('adding, moving and deleting pages keeps page_count and order', () async {
      final note = await ink.create(InkKind.notebook);
      final id = '${note['id']}';
      final first = ink.pages(id).single;
      final second = await ink.addPage(id, after: first);
      final third = await ink.addPage(id, after: first);
      expect([for (final p in ink.pages(id)) p.id], [first.id, third.id, second.id]);
      expect(db.notes.get(id)!['page_count'], 3);
      await ink.movePage(id, 0, 2);
      expect([for (final p in ink.pages(id)) p.id], [third.id, second.id, first.id]);
      await ink.deletePage(id, second.id);
      expect([for (final p in ink.pages(id)) p.id], [third.id, first.id]);
      expect(db.notes.get(id)!['page_count'], 2);
    });

    test('deleting a note removes its pages, and undo brings them back', () async {
      final note = await ink.create(InkKind.whiteboard);
      final other = await ink.create(InkKind.notebook);
      final id = '${note['id']}';
      final page = ink.pages(id).single
        ..strokes = [
          line([(10, 10), (20, 20)]),
        ];
      await ink.savePages([page]);
      await ink.addPage(id);
      expect(db.inkPages.count, 3);
      await NotesController(db).delete(id);
      expect(db.notes.get(id), isNull);
      expect(ink.pages(id), isEmpty);
      expect(ink.pages('${other['id']}'), hasLength(1));
      expect(db.store.get('deleted', db.uid, 'ink_pages/${page.id}'), isNotNull);
      await NotesController(db).restore(id);
      expect(db.notes.get(id), isNotNull);
      expect(db.notes.get(id)!.containsKey('ink_pages'), isFalse);
      expect(ink.pages(id), hasLength(2));
      expect(ink.pages(id).first.strokes.single.points, hasLength(2));
    });

    test('the scratchpad is made once', () async {
      final pad = await ink.openScratchpad();
      expect(pad['scratchpad'], isTrue);
      expect(ink.pages('${pad['id']}').single.isBoard, isTrue);
      expect((await ink.openScratchpad())['id'], pad['id']);
      expect(db.notes.count, 1);
    });

    test('notebooks are the distinct names on notes', () async {
      await db.notes.save({'id': 't', 'title': 'Text', 'content': '<p>x</p>'});
      final a = await ink.create(InkKind.notebook, notebook: 'Work');
      await ink.create(InkKind.notebook, notebook: 'home');
      await ink.moveToNotebook('t', 'Work');
      expect(ink.notebooks(), ['home', 'Work']);
      expect(db.notes.get('t')!.containsKey('kind'), isFalse);
      final notes = NotesController(db);
      expect(notes.ids(notebook: 'Work').toSet(), {'t', a['id']});
      await ink.renameNotebook('Work', 'Office');
      expect(ink.notebooks(), ['home', 'Office']);
    });

    test('importing a PDF makes one page per PDF page and keeps the file on disk', () async {
      PdfPlatform.instance = FakePdf(const [Size(595.3, 841.9), Size(960, 540)]);
      final bytes = Uint8List.fromList(utf8.encode('%PDF-1.4 fake'));
      final note = await ink.importPdf(bytes, 'Lecture 4.pdf');
      expect(note['title'], 'Lecture 4');
      expect(note['page_count'], 2);
      final pages = ink.pages('${note['id']}');
      final hash = fileHash(bytes);
      expect([for (final p in pages) (p.w, p.h, p.pdfFile, p.pdfPage)], [(5953, 8419, hash, 0), (9600, 5400, hash, 1)]);
      expect(await ink.files.has(hash), isTrue);
      expect(db.store.count('note_files', db.uid), 0);
      await ink.deleteNote('${note['id']}');
      for (final item in db.trash.all()) {
        await db.trash.remove('${item['id']}');
      }
      await ink.files.flush();
      expect(await ink.files.has(hash), isFalse);
    });

    test('a PDF over 30 MB is refused', () async {
      expect(() => ink.importPdf(Uint8List(NoteFiles.maxSize + 1), 'big.pdf'), throwsA(isA<FileTooBig>()));
    });
  });

  group('file chunks', () {
    final bytes = Uint8List.fromList([for (var i = 0; i < 700000; i++) i * 7 % 251]);
    final hash = fileHash(bytes);

    test('split into numbered chunks and join with a hash check', () {
      final chunks = fileChunks(bytes, hash, 'Lecture.pdf');
      expect(chunks, hasLength(2));
      expect([for (final c in chunks) c['id']], ['${hash}_0', '${hash}_1']);
      expect(chunks.first.keys.toSet(), {'id', 'file', 'n', 'total', 'size', 'name', 'data'});
      expect(base64.decode('${chunks[0]['data']}'), hasLength(600000));
      expect(base64.decode('${chunks[1]['data']}'), hasLength(100000));
      expect(chunks.every((c) => c['total'] == 2 && c['size'] == 700000 && c['file'] == hash), isTrue);
      expect(joinChunks(chunks.reversed.toList(), hash), bytes);
      expect(joinChunks(chunks.take(1).toList(), hash), isNull);
      final broken = [...chunks]..[1] = {...chunks[1], 'data': base64.encode(Uint8List(100000))};
      expect(joinChunks(broken, hash), isNull);
    });

    test('upload skips chunks that exist and download verifies the hash', () async {
      final remote = MemoryRemote();
      expect(await uploadFile(remote, bytes, hash, 'Lecture.pdf'), 2);
      expect(await uploadFile(remote, bytes, hash, 'Lecture.pdf'), 0);
      remote.collections['note_files']!.removeWhere((c) => c['n'] == 1);
      expect(await uploadFile(remote, bytes, hash, 'Lecture.pdf'), 1);
      expect(remote.collections['note_files'], hasLength(2));
      expect(remote.collections['note_files']!.every((c) => !c.containsKey('user_id')), isTrue);
      expect(await downloadFile(remote, hash), bytes);
      remote.collections['note_files']!.first['data'] = base64.encode(Uint8List(600000));
      expect(await downloadFile(remote, hash), isNull);
      expect(await downloadFile(remote, 'missing'), isNull);
      await deleteRemoteFile(remote, hash);
      expect(remote.collections['note_files'], isEmpty);
    });

    test('the phone uploads after import and downloads on another phone', () async {
      final server = MemoryRemote();
      final a = await signedInPhone(openRemote: server.open), b = await signedInPhone(openRemote: server.open);
      addTearDown(() {
        a.sync.dispose();
        b.sync.dispose();
      });
      final folderA = await Directory.systemTemp.createTemp('taskpulse-a-');
      final folderB = await Directory.systemTemp.createTemp('taskpulse-b-');
      a.sync.configure('mongodb://mine');
      b.sync.configure('mongodb://mine');
      PdfPlatform.instance = FakePdf(const [Size(612, 792)]);
      addTearDown(() => PdfPlatform.instance = ChannelPdf());
      NoteFiles.documents = () async => folderA;
      final note = await InkNotes(a).importPdf(bytes, 'Slides.pdf');
      await InkNotes(a).files.flush();
      expect(server.collections['note_files'], hasLength(2));
      await a.sync.syncNow();
      expect(server.collections['ink_pages'], hasLength(1));
      expect(server.collections['ink_pages']!.single['pdf'], {'file': hash, 'page': 0});
      await b.sync.syncNow();
      final page = InkNotes(b).pages('${note['id']}').single;
      expect((page.w, page.h), (6120, 7920));
      NoteFiles.documents = () async => folderB;
      final files = InkNotes(b).files;
      expect(await files.has(hash), isFalse);
      expect(await files.ensure(hash), isTrue);
      expect(await File('${folderB.path}/files/$hash.pdf').readAsBytes(), bytes);
      expect(files.state(hash), FileState.ready);
    });
  });
}
