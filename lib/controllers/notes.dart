import '../models/database.dart';
import '../models/merge.dart';
import '../models/repository.dart';
import 'cache.dart';
import 'ink_notes.dart';
import 'note_html.dart';

class NotesController {
  NotesController(this.db);
  final AppDatabase db;

  static const _longWords = 8000;
  final _words = <String, (String, String)>{}, _previews = <String, (String, String)>{};

  List<(String, String)> _stamps() =>
      db.cached('notes', () => db.notes.stamps().toList()..sort((a, b) => b.$2.compareTo(a.$2)));

  Map<String, String> _notebooks() => db.cached('notes_notebooks', () {
    final books = <String, String>{};
    for (final note in db.notes.views()) {
      final name = '${note['notebook'] ?? ''}'.trim();
      if (name.isNotEmpty) books['${note['id']}'] = name;
    }
    return books;
  });

  List<String> notebooks() =>
      _notebooks().values.toSet().toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  String notebookOf(String id) => _notebooks()[id] ?? '';

  bool _inNotebook(String id, String? notebook) => notebook == null || notebookOf(id) == notebook;

  List<String> ids({String? notebook}) => [
    for (final (id, _) in _stamps())
      if (_inNotebook(id, notebook)) id,
  ];

  Iterable<String?> scan(String query, {String? notebook}) sync* {
    final wanted = query.trim().toLowerCase();
    for (final (id, stamp) in _stamps()) {
      yield _inNotebook(id, notebook) && _wordsOf(id, stamp).contains(wanted) ? id : null;
    }
  }

  String _wordsOf(String id, String stamp) {
    if (_words[id] case (final known, final words) when known == stamp && stamp.isNotEmpty) return words;
    final note = db.notes.get(id);
    if (note == null) return '';
    final words = '${note['title'] ?? ''}\n\n${plainText(note['content'])}'.toLowerCase();
    words.length > _longWords ? _words.remove(id) : _words[id] = (stamp, words);
    return words;
  }

  String preview(Json note) {
    if (InkNotes.isInk(note)) return InkNotes.detail(note);
    final id = '${note['id']}', stamp = '${note['updated_at'] ?? ''}';
    if (_previews[id] case (final known, final preview) when known == stamp && stamp.isNotEmpty) return preview;
    final preview = previewText(note['content']);
    _previews[id] = (stamp, preview);
    return preview;
  }

  static String displayTitle(Json note) {
    final title = '${note['title'] ?? ''}'.trim();
    return title.isEmpty ? 'Untitled note' : title;
  }

  static Json draft() => {'id': newId(), 'title': '', 'content': '', 'is_sticky': false};

  Future<Json> save(Json note, {String? title, String? content}) {
    final record = {...(db.notes.get('${note['id']}') ?? note)};
    if (title != null) record['title'] = title;
    if (content != null) record['content'] = content;
    record.putIfAbsent('is_sticky', () => false);
    return db.notes.save(record);
  }

  Future<void> delete(String id) =>
      InkNotes.isInk(db.notes.get(id)) ? InkNotes(db).deleteNote(id) : db.notes.delete(id);

  Future<void> moveToNotebook(String id, String notebook) => InkNotes(db).moveToNotebook(id, notebook);

  Future<void> restore(String id) async {
    for (final item in db.trash.all()) {
      if (item['type'] == 'note' && (item['payload'] as Map?)?['id'] == id) {
        await db.trash.restore('${item['id']}');
        return;
      }
    }
  }
}
