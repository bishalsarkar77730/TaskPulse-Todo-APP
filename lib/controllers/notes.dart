/// Notes. A record has `id`, `title`, `content` (rich-text HTML), `is_sticky`
/// and sometimes `geometry`. The last two describe the note's window on the
/// computer; the phone only keeps them.
library;

import '../models/database.dart';
import '../models/merge.dart';
import '../models/repository.dart';
import 'note_html.dart';

class NotesController {
  NotesController(this.db);
  final AppDatabase db;

  final _texts = <String, (Object?, String)>{};

  /// Most recently edited first.
  List<Json> all() =>
      db.notes.all()..sort((a, b) => '${b['updated_at'] ?? ''}'.compareTo('${a['updated_at'] ?? ''}'));

  List<Json> search(String query) {
    final words = query.trim().toLowerCase();
    final notes = all();
    if (words.isEmpty) return notes;
    return [
      for (final n in notes)
        if ('${n['title'] ?? ''}'.toLowerCase().contains(words) || textOf(n).toLowerCase().contains(words)) n
    ];
  }

  /// The note's words, remembered until it changes.
  String textOf(Json note) {
    final id = '${note['id']}', content = note['content'];
    final known = _texts[id];
    if (known != null && known.$1 == content) return known.$2;
    final text = plainText(content);
    _texts[id] = (content, text);
    return text;
  }

  String preview(Json note, {int length = 160}) {
    final text = textOf(note).replaceAll('\n', ' ');
    return text.length <= length ? text : '${String.fromCharCodes(text.runes.take(length)).trimRight()}…';
  }

  static String displayTitle(Json note) {
    final title = '${note['title'] ?? ''}'.trim();
    return title.isEmpty ? 'Untitled note' : title;
  }

  /// A new note. It isn't stored before something is written: [save] does that.
  static Json draft() => {'id': newId(), 'title': '', 'content': '', 'is_sticky': false};

  /// Changes the title and/or content of the note as it is now. If another
  /// device deleted [note] meanwhile, what was written here brings it back.
  Future<Json> save(Json note, {String? title, String? content}) {
    final record = {...(db.notes.get('${note['id']}') ?? note)};
    if (title != null) record['title'] = title;
    if (content != null) record['content'] = content;
    record.putIfAbsent('is_sticky', () => false);
    return db.notes.save(record);
  }

  /// Moves the note to Recently deleted.
  Future<void> delete(String id) => db.notes.delete(id);

  /// Undoes [delete].
  Future<void> restore(String id) async {
    for (final item in db.trash.all()) {
      if (item['type'] == 'note' && (item['payload'] as Map?)?['id'] == id) {
        await db.trash.restore('${item['id']}');
        return;
      }
    }
  }
}
