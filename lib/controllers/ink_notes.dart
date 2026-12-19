import 'dart:async';
import 'dart:typed_data';

import '../models/database.dart';
import '../models/merge.dart';
import '../models/repository.dart';
import '../services/note_files.dart';
import '../services/pdf_platform.dart';
import 'ink.dart';

enum InkKind { notebook, whiteboard }

class InkNotes {
  InkNotes(this.db);
  final AppDatabase db;

  NoteFiles get files => NoteFiles.of(db);

  static bool isInk(Json? note) => note?['kind'] == 'ink';

  static String detail(Json note) {
    final count = (note['page_count'] as num?)?.toInt() ?? 0;
    final pages = count == 1 ? '1 page' : '$count pages';
    return note['scratchpad'] == true ? 'Scratchpad · $pages' : 'Handwritten · $pages';
  }

  List<InkPage> pages(String noteId) => sortedPages(db.inkPages.where({'note_id': noteId}));

  Json? note(String id) => db.notes.get(id);

  Future<Json> create(InkKind kind, {String title = '', String notebook = '', bool scratchpad = false}) async {
    final id = newId(), size = kind == InkKind.whiteboard ? boardPage : a4Page;
    final page = InkPage(
      noteId: id,
      index: 0,
      w: size.w,
      h: size.h,
      background: kind == InkKind.whiteboard ? 'dots' : 'lines',
    );
    await db.inkPages.save(page.toJson());
    return db.notes.save({
      'id': id,
      'title': title,
      'content': '',
      'is_sticky': false,
      'kind': 'ink',
      'notebook': notebook,
      'page_count': 1,
      if (scratchpad) 'scratchpad': true,
    });
  }

  Json? scratchpad() {
    for (final note in db.notes.each()) {
      if (note['scratchpad'] == true && isInk(note)) return note;
    }
    return null;
  }

  Future<Json> openScratchpad() async =>
      scratchpad() ?? await create(InkKind.whiteboard, title: 'Scratchpad', scratchpad: true);

  Future<void> savePages(Iterable<InkPage> pages) => db.inkPages.saveAll([for (final p in pages) p.toJson()]);

  Future<InkPage> addPage(String noteId, {InkPage? after}) async {
    final all = pages(noteId);
    final at = after == null ? all.length : all.indexWhere((p) => p.id == after.id) + 1;
    final template = after ?? all.lastOrNull;
    final page =
        template?.blankAfter() ?? InkPage(noteId: noteId, index: 0, w: a4Page.w, h: a4Page.h, background: 'lines');
    final ordered = [...all]..insert(at.clamp(0, all.length), page);
    final changed = <InkPage>[];
    for (final (i, p) in ordered.indexed) {
      if (p.index != i || p == page) {
        p.index = i;
        changed.add(p);
      }
    }
    await savePages(changed);
    await _count(noteId, ordered.length);
    return page;
  }

  Future<void> movePage(String noteId, int from, int to) async {
    final all = pages(noteId);
    if (from < 0 || from >= all.length) return;
    final before = {for (final p in all) p.id: p.index};
    final moved = movedPage(all, from, to);
    await savePages(moved.where((p) => before[p.id] != p.index));
  }

  Future<void> deletePage(String noteId, String pageId) async {
    final all = pages(noteId), page = all.where((p) => p.id == pageId).firstOrNull;
    if (page == null) return;
    await db.erase('ink_pages', [pageId]);
    await _count(noteId, all.length - 1);
    if (page.pdfFile case final file?) await files.release([file]);
  }

  Future<void> _count(String noteId, int count) async {
    final note = db.notes.get(noteId);
    if (note == null || note['page_count'] == count) return;
    await db.notes.save({...note, 'page_count': count});
  }

  Future<void> deleteNote(String id) async {
    final note = db.notes.get(id);
    if (note == null) return;
    final docs = db.inkPages.where({'note_id': id});
    final title = '${note['title'] ?? ''}'.trim();
    await db.trash.add('note', {...note, 'ink_pages': docs}, title.isEmpty ? 'Untitled note' : title);
    await db.erase('ink_pages', [for (final d in docs) '${d['id']}']);
    await db.erase('notes', [id]);
    await files.release({
      for (final d in docs)
        if ((d['pdf'] as Map?)?['file'] case final String file) file,
    });
  }

  List<String> notebooks() {
    final names = <String>{};
    for (final note in db.notes.views()) {
      final name = '${note['notebook'] ?? ''}'.trim();
      if (name.isNotEmpty) names.add(name);
    }
    return names.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  Future<void> moveToNotebook(String noteId, String notebook) async {
    final note = db.notes.get(noteId);
    if (note == null || '${note['notebook'] ?? ''}' == notebook.trim()) return;
    await db.notes.save({...note, 'notebook': notebook.trim()});
  }

  Future<void> renameNotebook(String from, String to) => db.notes.saveAll([
    for (final note in db.notes.all())
      if ('${note['notebook'] ?? ''}'.trim() == from) {...note, 'notebook': to.trim()},
  ]);

  Future<void> rename(String noteId, String title) async {
    final note = db.notes.get(noteId);
    if (note == null || note['title'] == title) return;
    await db.notes.save({...note, 'title': title});
  }

  Future<Json> importPdf(Uint8List bytes, String name, {String notebook = ''}) async {
    if (bytes.length > NoteFiles.maxSize) throw const FileTooBig();
    final hash = await files.keep(bytes, name);
    final sizes = await PdfPlatform.instance.pages((await files.fileFor(hash)).path);
    if (sizes.isEmpty) throw const PdfProblem('That PDF has no pages.');
    final id = newId();
    await savePages([
      for (final (i, size) in sizes.indexed)
        InkPage(
          noteId: id,
          index: i,
          w: (size.width * 10).round().clamp(100, 32000),
          h: (size.height * 10).round().clamp(100, 32000),
          pdfFile: hash,
          pdfPage: i,
        ),
    ]);
    final title = name.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
    final note = await db.notes.save({
      'id': id,
      'title': title,
      'content': '',
      'is_sticky': false,
      'kind': 'ink',
      'notebook': notebook,
      'page_count': sizes.length,
    });
    unawaited(files.flush());
    return note;
  }
}
