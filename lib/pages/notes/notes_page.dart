import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/ink_notes.dart';
import '../../controllers/notes.dart';
import '../../controllers/search.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../services/note_files.dart';
import '../../services/pdf_platform.dart';
import '../../widgets/refresh.dart';
import '../../widgets/widgets.dart';
import 'ink_editor.dart';
import 'note_editor.dart';
import 'notebook_sheets.dart';

void openNote(BuildContext context, String id) {
  final note = context.read<AppDatabase>().notes.get(id);
  if (note == null) {
    notify(context, 'This note was deleted.');
  } else {
    _push(context, note);
  }
}

Widget editorFor(Json note, {Key? key, VoidCallback? onClosed}) => InkNotes.isInk(note)
    ? InkEditor(note, key: key, onClosed: onClosed)
    : NoteEditor(note, key: key, onClosed: onClosed);

Future<void> _push(BuildContext context, Json note) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => editorFor(note)));

Future<void> openScratchpad(BuildContext context) async {
  final note = await InkNotes(context.read<AppDatabase>()).openScratchpad();
  if (context.mounted) await _push(context, note);
}

Future<Json?> importPdf(BuildContext context, {String notebook = ''}) async {
  final db = context.read<AppDatabase>();
  try {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf']);
    if (file == null) return null;
    if ((await file.length() ?? 0) > NoteFiles.maxSize) throw const FileTooBig();
    if (context.mounted) notify(context, 'Importing ${file.name}…');
    final note = await InkNotes(db).importPdf(await file.readAsBytes(), file.name, notebook: notebook);
    if (context.mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    return note;
  } on FileTooBig catch (e) {
    if (context.mounted) notify(context, '$e');
  } on PdfProblem catch (e) {
    if (context.mounted) notify(context, e.message);
  } catch (_) {
    if (context.mounted) {
      notify(context, 'That PDF couldn\'t be imported. Check the space left on your phone and try again.');
    }
  }
  return null;
}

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
  String? _notebook;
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
    final found = await gather(_notes.scan(_search.text, notebook: _notebook), wanted: wanted);
    if (found != null && wanted()) setState(() => _found = found);
  }

  @override
  void dispose() {
    _wait?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _show(Json note, bool wide) => wide ? setState(() => _open = note) : _push(context, note);

  Future<void> _new(bool wide) async {
    final db = context.read<AppDatabase>(), notebook = _notebook ?? '';
    final choice = await chooseNewNote(context);
    if (choice == null || !mounted) return;
    if (choice == NewNote.pdf) {
      final note = await importPdf(context, notebook: notebook);
      if (note != null && mounted) _show(note, wide);
      return;
    }
    final note = switch (choice) {
      NewNote.notebook => await InkNotes(db).create(InkKind.notebook, notebook: notebook),
      NewNote.whiteboard => await InkNotes(db).create(InkKind.whiteboard, title: 'Whiteboard', notebook: notebook),
      _ => {...NotesController.draft(), if (notebook.isNotEmpty) 'notebook': notebook},
    };
    if (mounted) _show(note, wide);
  }

  Future<void> _scratchpad(bool wide) async {
    final note = await InkNotes(context.read<AppDatabase>()).openScratchpad();
    if (mounted) _show(note, wide);
  }

  Future<void> _moveToNotebook(Json note) async {
    final id = '${note['id']}';
    final chosen = await chooseNotebook(context, notebooks: _notes.notebooks(), current: _notes.notebookOf(id));
    if (chosen == null || !mounted) return;
    await _notes.moveToNotebook(id, chosen);
    if (mounted) notify(context, chosen.isEmpty ? 'Removed from its notebook' : 'Moved to $chosen');
  }

  Future<void> _renameNotebook(String name) async {
    final to = await askTitle(context, name);
    if (to == null || to.isEmpty || to == name || !mounted) return;
    await InkNotes(context.read<AppDatabase>()).renameNotebook(name, to);
    if (mounted && _notebook == name) _filter(to);
  }

  void _filter(String? notebook) {
    setState(() => _notebook = notebook);
    _run();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth < _twoPanes) return _list(false);
        final c = context.colors;
        return Scaffold(
          body: Row(
            children: [
              SizedBox(
                width: size.maxWidth < 900 ? 300 : 352,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.glass1,
                    border: Border(right: BorderSide(color: c.stroke)),
                  ),
                  child: _list(true),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    Space.lg,
                    MediaQuery.paddingOf(context).top + Space.md,
                    Space.lg,
                    MediaQuery.paddingOf(context).bottom + Space.lg,
                  ),
                  child: GlassSurface(
                    radius: const BorderRadius.all(Radius.circular(Radii.panel)),
                    child: ClipRRect(
                      borderRadius: const BorderRadius.all(Radius.circular(Radii.panel)),
                      child: MediaQuery.removePadding(
                        context: context,
                        removeTop: true,
                        removeBottom: true,
                        child: switch (_open) {
                          final note? => editorFor(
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
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _list(bool wide) {
    final db = context.read<AppDatabase>(), searching = _search.text.trim().isNotEmpty;
    final notebooks = _notes.notebooks();
    if (_notebook != null && !notebooks.contains(_notebook)) _notebook = null;
    final notes = _found ?? _notes.ids(notebook: _notebook);
    final none = notes.isEmpty && !searching && _notebook == null;
    final bar = GlassAppBar(
      title: const Text('Notes'),
      actions: [
        IconButton(tooltip: 'Scratchpad', icon: const Icon(Icons.draw_outlined), onPressed: () => _scratchpad(wide)),
        const RefreshButton(),
      ],
    );
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        tooltip: 'New',
        onPressed: () => _new(wide),
        child: const Icon(Icons.add),
      ),
      body: LayoutBuilder(
        builder: (context, size) {
          final side = ((size.maxWidth - 720) / 2).clamp(0.0, double.infinity) + (wide ? Space.lg : Space.page);
          final insets = MediaQuery.paddingOf(context);
          return PullToRefresh(
            edgeOffset: GlassSliverBar.collapsedHeight(context, bar),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                GlassSliverBar(bar),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 8, side, 0),
                  sliver: SliverToBoxAdapter(
                    child: none
                        ? const EmptyState(
                            icon: Icons.sticky_note_2_outlined,
                            title: 'No notes yet',
                            message: 'Notes are saved as you type.',
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _searchField(),
                              if (notebooks.isNotEmpty) _notebookFilter(notebooks),
                              if (notes.isEmpty)
                                searching
                                    ? const EmptyState(
                                        icon: Icons.search,
                                        title: 'No matches',
                                        message: 'Try other words from the note.',
                                      )
                                    : const EmptyState(
                                        icon: Icons.folder_open_outlined,
                                        title: 'This notebook is empty',
                                        message: 'Move notes here, or start a new one.',
                                      )
                              else
                                _count(notes.length, searching),
                            ],
                          ),
                  ),
                ),
                if (notes.isNotEmpty)
                  LazyRows(
                    count: notes.length,
                    keyOf: (i) => ValueKey(notes[i]),
                    padding: EdgeInsets.fromLTRB(side, 0, side, 96 + insets.bottom),
                    row: (context, i) {
                      final note = db.notes.get(notes[i]);
                      if (note == null) return const SizedBox();
                      return _NoteRow(
                        _notes,
                        note,
                        notebook: _notebook == null ? _notes.notebookOf('${note['id']}') : '',
                        selected: wide && note['id'] == _open?['id'],
                        onTap: () => _show(note, wide),
                        onLongPress: () => _moveToNotebook(note),
                      );
                    },
                  )
                else
                  SliverPadding(padding: EdgeInsets.only(bottom: 96 + insets.bottom)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _count(int count, bool searching) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
    child: Text(
      searching ? (count == 1 ? '1 match' : '$count matches') : (count == 1 ? '1 note' : '$count notes'),
      style: context.text.labelMedium?.copyWith(color: context.colors.faint),
    ),
  );

  Widget _notebookFilter(List<String> notebooks) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: SizedBox(
      height: 40 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0),
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        children: [
          for (final name in [null, ...notebooks])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onLongPress: name == null ? null : () => _renameNotebook(name),
                child: ChoiceChip(
                  label: Text(name ?? 'All notes'),
                  selected: _notebook == name,
                  onSelected: (_) => _filter(name),
                ),
              ),
            ),
        ],
      ),
    ),
  );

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
  const _NoteRow(
    this.notes,
    this.note, {
    required this.notebook,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });
  final NotesController notes;
  final Json note;
  final String notebook;
  final bool selected;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, preview = notes.preview(note), ink = InkNotes.isInk(note);
    final meta = context.text.labelMedium?.copyWith(color: c.faint);
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 14, date = noteDate(context, note['updated_at']);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? c.accentSoft : null,
        border: selected ? Border(left: BorderSide(color: c.accent, width: 3)) : null,
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: EdgeInsets.fromLTRB(selected ? 15 : 18, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (ink)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Tooltip(
                        message: 'Handwritten',
                        child: Icon(Icons.draw_outlined, size: 16, color: c.accentText),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      NotesController.displayTitle(note),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall?.copyWith(fontSize: 16, letterSpacing: -0.1),
                    ),
                  ),
                  if (note['is_sticky'] == true)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Tooltip(
                        message: 'Pinned to your computer\'s desktop',
                        child: Icon(Icons.push_pin_outlined, size: 15, color: c.accentText),
                      ),
                    ),
                  if (!stacked) ...[const SizedBox(width: 10), Text(date, style: meta)],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                preview.isEmpty ? 'No text' : preview,
                maxLines: ink ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: preview.isEmpty
                    ? context.text.bodyMedium?.copyWith(fontSize: 14, color: c.faint)
                    : context.text.bodyMedium?.copyWith(fontSize: 14, height: 1.45, color: c.text2),
              ),
              if (stacked && date.isNotEmpty) ...[const SizedBox(height: 6), Text(date, style: meta)],
              if (notebook.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
                        decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(Radii.badge)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.folder_outlined, size: 13, color: c.text2),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                notebook,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: meta?.copyWith(color: c.text2),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
