import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/notes.dart';
import '../../controllers/search.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/refresh.dart';
import '../../widgets/widgets.dart';
import 'note_editor.dart';

void openNote(BuildContext context, String id) {
  final note = context.read<AppDatabase>().notes.get(id);
  if (note == null) {
    notify(context, 'This note was deleted.');
  } else {
    _push(context, note);
  }
}

void _push(BuildContext context, Json note) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NoteEditor(note)));

class NotesPage extends StatefulWidget {
  const NotesPage({super.key});

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  static const _twoPanes = 680.0;

  late final _notes = NotesController(context.read<AppDatabase>());
  final _search = TextEditingController();
  Json? _open;
  Timer? _wait;
  List<String>? _found;
  var _runs = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.watch<AppDatabase>();
    _run();
  }

  void _typed(String text) {
    _wait?.cancel();
    if (text.trim().isEmpty) return setState(() => unawaited(_run()));
    setState(() {});
    _wait = Timer(const Duration(milliseconds: 200), _run);
  }

  Future<void> _run() async {
    final db = context.read<AppDatabase>(), run = ++_runs;
    bool wanted() => mounted && run == _runs && db.userId != null;
    if (_search.text.trim().isEmpty) {
      _found = null;
      return;
    }
    final found = await gather(_notes.scan(_search.text), wanted: wanted);
    if (found != null && wanted()) setState(() => _found = found);
  }

  @override
  void dispose() {
    _wait?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _show(Json note, bool wide) => wide ? setState(() => _open = note) : _push(context, note);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth < _twoPanes) return _list(false);
        return Scaffold(
          body: Row(
            children: [
              SizedBox(width: size.maxWidth < 900 ? 290 : 340, child: _list(true)),
              const VerticalDivider(width: 1),
              Expanded(
                child: switch (_open) {
                  final note? => NoteEditor(
                    note,
                    key: ValueKey(note['id']),
                    onClosed: () => setState(() => _open = null),
                  ),
                  null => const Center(
                    child: SingleChildScrollView(
                      child: EmptyState(
                        icon: Icons.sticky_note_2_outlined,
                        title: 'No note open',
                        message: 'Pick a note from the list, or start a new one.',
                      ),
                    ),
                  ),
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _list(bool wide) {
    final db = context.read<AppDatabase>(), searching = _search.text.trim().isNotEmpty;
    final notes = _found ?? _notes.ids();
    final none = notes.isEmpty && !searching;
    return Scaffold(
      appBar: AppBar(title: const Text('Notes'), actions: const [RefreshButton()]),
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        tooltip: 'New note',
        onPressed: () => _show(NotesController.draft(), wide),
        child: const Icon(Icons.add),
      ),
      body: LayoutBuilder(
        builder: (context, size) {
          final side = ((size.maxWidth - 720) / 2).clamp(0.0, double.infinity);
          return PullToRefresh(
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: pagePadding + EdgeInsets.symmetric(horizontal: side),
              itemCount: notes.isEmpty ? 2 : notes.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) return none ? const SizedBox() : _searchField();
                if (none) {
                  return const EmptyState(
                    icon: Icons.sticky_note_2_outlined,
                    title: 'No notes yet',
                    message: 'Notes are saved as you type.',
                  );
                }
                if (notes.isEmpty) {
                  return const EmptyState(
                    icon: Icons.search,
                    title: 'No matches',
                    message: 'Try other words from the note.',
                  );
                }
                final note = db.notes.get(notes[i - 1]);
                if (note == null) return const SizedBox();
                return _NoteRow(
                  _notes,
                  note,
                  selected: wide && note['id'] == _open?['id'],
                  onTap: () => _show(note, wide),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _searchField() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search notes',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () {
                  _search.clear();
                  _typed('');
                },
              ),
      ),
      onChanged: _typed,
    ),
  );
}

class _NoteRow extends StatelessWidget {
  const _NoteRow(this.notes, this.note, {required this.selected, required this.onTap});
  final NotesController notes;
  final Json note;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, preview = notes.preview(note);
    final faint = context.text.bodySmall?.copyWith(color: c.faint);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        color: selected ? c.accentSoft : null,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        NotesController.displayTitle(note),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleMedium,
                      ),
                    ),
                    if (note['is_sticky'] == true)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Tooltip(
                          message: 'Pinned to your computer\'s desktop',
                          child: Icon(Icons.push_pin_outlined, size: 15, color: c.accent),
                        ),
                      ),
                    const SizedBox(width: 8),
                    Text(noteDate(context, note['updated_at']), style: faint),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  preview.isEmpty ? 'No text' : preview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: preview.isEmpty ? faint : context.text.bodyMedium?.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
