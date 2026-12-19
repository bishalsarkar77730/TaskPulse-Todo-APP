import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../controllers/ink.dart';
import '../../controllers/ink_notes.dart';
import '../../controllers/notes.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../services/pdf_platform.dart';
import '../../widgets/widgets.dart';
import 'ink_paint.dart';
import 'ink_surface.dart';
import 'ink_toolbar.dart';
import 'note_editor.dart' show noteDate;
import 'notebook_sheets.dart';
import 'pdf_images.dart';

typedef _Change = Map<String, (List<InkStroke>, List<InkStroke>)>;

class InkEditor extends StatefulWidget {
  const InkEditor(this.note, {super.key, this.onClosed});
  final Json note;
  final VoidCallback? onClosed;

  @override
  State<InkEditor> createState() => _InkEditorState();
}

class _InkEditorState extends State<InkEditor> {
  static const _saveAfter = Duration(seconds: 1);
  static const penOnlyKey = 'ink_pen_only';
  static var _tool = InkTool.pen;
  static var _penColor = '#000000', _markColor = '#FACC15';
  static var _penWidth = 20, _markWidth = 120;
  static List<InkStroke> _clipboard = const [];

  late final AppDatabase _db;
  late final InkNotes _ink;
  late final String? _user;
  late final AppLifecycleListener _lifecycle;
  late final PdfImages _images;
  final _surface = GlobalKey<InkSurfaceState>();

  late Json _note = widget.note;
  List<InkPage> _pages = [];
  final _known = <String, String>{};
  final _others = <String>{};
  final _dirty = <String>{};
  final _undo = <(_Change, int)>[], _redo = <(_Change, int)>[];
  InkSelection? _selection;
  int _current = 0, _boardIndex = 0;
  bool _saving = false, _saved = false, _closed = false, _turned = false;
  Timer? _timer;

  String get _id => '${_note['id']}';
  bool get _board => _pages.isNotEmpty && _pages.first.isBoard;
  bool get _penOnly => _db.setting(penOnlyKey) == true;
  InkPage? get _currentPage =>
      _pages.isEmpty ? null : _pages[(_board ? _boardIndex : _current).clamp(0, _pages.length - 1)];

  @override
  void initState() {
    super.initState();
    _db = context.read<AppDatabase>()..addListener(_dataChanged);
    _ink = InkNotes(_db);
    _user = _db.userId;
    _images = PdfImages(_ink.files);
    _lifecycle = AppLifecycleListener(onInactive: _save, onPause: _save);
    _load();
    unawaited(_ink.files.flush());
  }

  @override
  void dispose() {
    _db.removeListener(_dataChanged);
    _lifecycle.dispose();
    _timer?.cancel();
    _save();
    _images.dispose();
    if (_turned) unawaited(SystemChrome.setPreferredOrientations(const []));
    super.dispose();
  }

  void _load() {
    _pages = _ink.pages(_id);
    _known
      ..clear()
      ..addEntries([for (final p in _pages) MapEntry(p.id, p.stamp ?? '')]);
    _others.clear();
    _boardIndex = _boardIndex.clamp(0, math.max(0, _pages.length - 1));
    _current = _current.clamp(0, math.max(0, _pages.length - 1));
  }

  void _dataChanged() {
    if (_saving || _closed || _db.userId != _user) return;
    final note = _db.notes.get(_id);
    if (note == null) {
      if (_dirty.isEmpty) _close('This note was deleted.');
      return;
    }
    var changed = !identical(note, _note) && !sameJson(note, _note);
    _note = note;
    final seen = <String>{};
    var pagesChanged = false;
    for (final (key, stamp) in _db.inkPages.stamps()) {
      if (_others.contains(key)) continue;
      final known = _known[key];
      if (known == null) {
        final doc = _db.inkPages.get(key);
        if (doc?['note_id'] != _id) {
          _others.add(key);
          continue;
        }
        pagesChanged = true;
      } else if (known != stamp && !_dirty.contains(key)) {
        pagesChanged = true;
      }
      seen.add(key);
    }
    if (_known.keys.any((k) => !seen.contains(k) && !_dirty.contains(k))) pagesChanged = true;
    if (pagesChanged) {
      final mine = {
        for (final p in _pages)
          if (_dirty.contains(p.id)) p.id: p,
      };
      _load();
      _pages = [for (final p in _pages) mine[p.id] ?? p];
      if (_selection != null && !_pages.any((p) => p.id == _selection!.pageId)) _selection = null;
      changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  void _close(String message, {VoidCallback? onUndo}) {
    _closed = true;
    notify(context, message, action: onUndo == null ? null : 'Undo', onAction: onUndo);
    _db.removeListener(_dataChanged);
    if (widget.onClosed case final onClosed?) {
      onClosed();
    } else if (ModalRoute.of(context) case final route? when route.isActive) {
      route.isCurrent ? Navigator.pop(context) : Navigator.removeRoute(context, route);
    }
  }

  void _touched(Iterable<String> pageIds) {
    _dirty.addAll(pageIds);
    _saved = false;
    _timer?.cancel();
    _timer = Timer(_saveAfter, _save);
  }

  void _save() {
    _timer?.cancel();
    if (_dirty.isEmpty || _db.userId != _user) return;
    final pages = [
      for (final p in _pages)
        if (_dirty.contains(p.id)) p,
    ];
    _dirty.clear();
    if (pages.isEmpty) return;
    _saving = true;
    final done = _ink.savePages(pages);
    final note = _db.notes.get(_id);
    final touched = note == null ? null : _db.notes.save({...note, 'page_count': _pages.length});
    _saving = false;
    for (final p in pages) {
      _known[p.id] = '${_db.inkPages.get(p.id)?['updated_at'] ?? ''}';
    }
    _note = _db.notes.get(_id) ?? _note;
    Future.wait([done, ?touched]).then((_) {
      if (mounted && _dirty.isEmpty) setState(() => _saved = true);
    });
  }

  void _record(_Change change, {int gesture = 0}) {
    if (change.isEmpty) return;
    if (gesture != 0 && _undo.isNotEmpty && _undo.last.$2 == gesture) {
      final (last, _) = _undo.last;
      change.forEach((id, value) {
        final before = last[id]?.$1 ?? value.$1;
        last[id] = (before, value.$2);
      });
    } else {
      _undo.add((change, gesture));
      if (_undo.length > 200) _undo.removeAt(0);
    }
    _redo.clear();
  }

  void _apply(_Change change, {required bool forward}) {
    final touched = <String>[];
    for (final MapEntry(key: id, value: (before, after)) in change.entries) {
      final page = _pages.where((p) => p.id == id).firstOrNull;
      if (page == null) continue;
      page.strokes = forward ? after : before;
      touched.add(id);
    }
    _selection = null;
    _touched(touched);
    setState(() {});
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    final entry = _undo.removeLast();
    _redo.add(entry);
    _apply(entry.$1, forward: false);
  }

  void _redoLast() {
    if (_redo.isEmpty) return;
    final entry = _redo.removeLast();
    _undo.add(entry);
    _apply(entry.$1, forward: true);
  }

  void _setStrokes(InkPage page, List<InkStroke> strokes, {int gesture = 0}) {
    final before = page.strokes;
    page.strokes = strokes;
    _record({page.id: (before, strokes)}, gesture: gesture);
    _touched([page.id]);
    setState(() {});
  }

  void _stroke(InkPage page, InkStroke stroke) => _setStrokes(page, [...page.strokes, stroke]);

  void _erase(InkPage page, Set<String> ids, int gesture) =>
      _setStrokes(page, [...page.strokes.where((s) => !ids.contains(s.id))], gesture: gesture);

  void _select(InkPage page, Set<String> ids) =>
      setState(() => _selection = ids.isEmpty ? null : (pageId: page.id, ids: ids));

  InkPage? get _selectedPage => _pages.where((p) => p.id == _selection?.pageId).firstOrNull;

  void _moveSelection(int dx, int dy) {
    final page = _selectedPage, ids = _selection?.ids;
    if (page == null || ids == null) return;
    _setStrokes(page, [for (final s in page.strokes) ids.contains(s.id) ? s.moved(dx, dy) : s]);
    _selection = (pageId: page.id, ids: {...ids});
  }

  void _deleteSelection() {
    final page = _selectedPage, ids = _selection?.ids;
    if (page == null || ids == null) return;
    _selection = null;
    _setStrokes(page, [...page.strokes.where((s) => !ids.contains(s.id))]);
  }

  void _copySelection() {
    final page = _selectedPage, ids = _selection?.ids;
    if (page == null || ids == null) return;
    setState(() => _clipboard = [...page.strokes.where((s) => ids.contains(s.id))]);
  }

  void _paste() {
    final page = _currentPage;
    if (page == null || _clipboard.isEmpty) return;
    final copies = [for (final s in _clipboard) s.copied(dx: 200, dy: 200)];
    _setStrokes(page, [...page.strokes, ...copies]);
    setState(() => _selection = (pageId: page.id, ids: {for (final s in copies) s.id}));
  }

  Future<void> _recolourSelection() async {
    final page = _selectedPage, ids = _selection?.ids;
    if (page == null || ids == null) return;
    final colour = await showFormSheet<String>(
      context,
      title: 'Change colour',
      builder: (context) => [ColourGrid(selected: '', onPick: (c) => Navigator.pop(context, c))],
    );
    if (colour == null || !mounted) return;
    _setStrokes(page, [for (final s in page.strokes) ids.contains(s.id) ? s.recoloured(colour) : s]);
  }

  Future<void> _penSettings() async {
    final marking = _tool == InkTool.highlighter;
    final result = await showFormSheet<({String color, int width})>(
      context,
      title: marking ? 'Highlighter' : 'Pen',
      builder: (context) => [
        PenSettings(
          color: marking ? _markColor : _penColor,
          width: marking ? _markWidth : _penWidth,
          min: marking ? 60 : 5,
          max: marking ? 400 : 120,
        ),
      ],
    );
    if (result == null || !mounted) return;
    setState(() {
      if (marking) {
        _markColor = result.color;
        _markWidth = result.width;
      } else {
        _penColor = result.color;
        _penWidth = result.width;
        if (_tool != InkTool.pen) _tool = InkTool.pen;
      }
    });
  }

  Future<void> _rename() async {
    final title = await askTitle(context, '${_note['title'] ?? ''}');
    if (title == null || !mounted) return;
    await _ink.rename(_id, title);
    if (mounted) setState(() => _note = _db.notes.get(_id) ?? _note);
  }

  Future<void> _moveToNotebook() async {
    final notes = NotesController(_db);
    final chosen = await chooseNotebook(
      context,
      notebooks: notes.notebooks(),
      current: '${_note['notebook'] ?? ''}'.trim(),
    );
    if (chosen == null || !mounted) return;
    await _ink.moveToNotebook(_id, chosen);
    if (mounted) notify(context, chosen.isEmpty ? 'Removed from its notebook' : 'Moved to $chosen');
  }

  Future<void> _addPage() async {
    _save();
    final after = _currentPage;
    final page = await _ink.addPage(_id, after: after);
    if (!mounted) return;
    setState(() {
      _load();
      final index = _pages.indexWhere((p) => p.id == page.id);
      if (_board) {
        _boardIndex = index;
      } else {
        _current = index;
      }
    });
    if (!_board) WidgetsBinding.instance.addPostFrameCallback((_) => _surface.currentState?.showPage(_current));
  }

  Future<void> _deletePage(InkPage page) async {
    if (_pages.length < 2) {
      notify(context, 'A note needs at least one page. Delete the note instead.');
      return;
    }
    final ok = await confirm(
      context,
      title: 'Delete page ${_pages.indexOf(page) + 1}?',
      message: 'Everything on this page is deleted.',
      action: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    _save();
    await _ink.deletePage(_id, page.id);
    if (!mounted) return;
    setState(() {
      _undo.clear();
      _redo.clear();
      _selection = null;
      _load();
    });
  }

  Future<void> _movePage(int from, int to) async {
    _save();
    await _ink.movePage(_id, from, to);
    if (mounted) setState(_load);
  }

  Future<void> _background() async {
    final page = _currentPage;
    if (page == null) return;
    final options = _board ? boardBackgrounds : inkBackgrounds;
    final chosen = await showFormSheet<(String, bool)>(
      context,
      title: 'Page background',
      builder: (context) => [_BackgroundForm(options: options, current: page.background)],
    );
    if (chosen == null || !mounted) return;
    final (background, all) = chosen;
    final changed = [
      for (final p in all ? _pages : [page])
        if (p.background != background && p.pdfFile == null) p,
    ];
    for (final p in changed) {
      p.background = background;
    }
    _touched([for (final p in changed) p.id]);
    setState(() {});
  }

  Future<void> _rotate() async {
    final sideways = MediaQuery.orientationOf(context) == Orientation.landscape;
    _turned = true;
    await SystemChrome.setPreferredOrientations(
      sideways
          ? const [DeviceOrientation.portraitUp]
          : const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    );
  }

  Future<void> _togglePenOnly() async {
    await _db.setSetting(penOnlyKey, !_penOnly);
    if (mounted) notify(context, _penOnly ? 'Pen only: fingers scroll and zoom' : 'Fingers draw again');
  }

  Future<void> _showPages() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InkPageList(
          note: _note,
          ink: _ink,
          onOpen: (index) {
            setState(() {
              if (_board) {
                _boardIndex = index;
              } else {
                _current = index;
              }
            });
            if (!_board) WidgetsBinding.instance.addPostFrameCallback((_) => _surface.currentState?.showPage(index));
          },
          onAdd: () => _addPage(),
          onDelete: (page) => _deletePage(page),
          onMove: (from, to) => _movePage(from, to),
          pages: () => _pages,
        ),
      ),
    );
  }

  Future<void> _delete() async {
    _save();
    final notes = NotesController(_db), id = _id;
    _closed = true;
    await _ink.deleteNote(id);
    if (!mounted) return;
    _close('Note deleted', onUndo: () => notes.restore(id));
  }

  Future<void> _exportPdf() async {
    final range = await showFormSheet<(int, int)>(
      context,
      title: 'Export as PDF',
      builder: (context) => [_RangeForm(count: _pages.length, current: (_board ? _boardIndex : _current) + 1)],
    );
    if (range == null || !mounted) return;
    _save();
    final (from, to) = range;
    final chosen = _pages.sublist(from - 1, to);
    final files = _ink.files;
    final out = File(
      '${(await getTemporaryDirectory()).path}/taskpulse_ink_${DateTime.now().millisecondsSinceEpoch}.pdf',
    );
    try {
      if (mounted) notify(context, 'Making the PDF…');
      final specs = <Json>[];
      for (final page in chosen) {
        String? path;
        if (page.pdfFile case final file?) {
          if (await files.ensure(file)) path = (await files.fileFor(file)).path;
        }
        specs.add(exportedPage(page, pdfPath: path));
      }
      await PdfPlatform.instance.export(out.path, specs);
      final bytes = await out.readAsBytes();
      if (!mounted) return;
      final done = await saveOrShare(
        context,
        bytes: bytes,
        fileName: safeFileName(NotesController.displayTitle(_note), 'pdf'),
        mimeType: 'application/pdf',
        title: 'Export as PDF',
      );
      if (done && mounted) notify(context, 'PDF exported');
    } on PdfProblem catch (e) {
      if (mounted) notify(context, e.message);
    } catch (_) {
      if (mounted) notify(context, 'The PDF couldn\'t be made. Check the space left on your phone and try again.');
    } finally {
      if (await out.exists()) await out.delete();
    }
  }

  Future<void> _exportPng() async {
    final page = _currentPage;
    if (page == null) return;
    _save();
    try {
      final width = page.isBoard ? 3000 : 2000;
      final pdf = page.pdfFile == null ? null : await _images.full(page.pdfFile!, page.pdfPage, width);
      final bytes = await pagePng(page, pdf: pdf, width: width);
      pdf?.dispose();
      if (!mounted) return;
      final number = _pages.indexOf(page) + 1;
      final done = await saveOrShare(
        context,
        bytes: bytes,
        fileName: safeFileName('${NotesController.displayTitle(_note)} page $number', 'png'),
        mimeType: 'image/png',
        title: 'Export page as PNG',
      );
      if (done && mounted) notify(context, 'Page exported');
    } on PdfProblem catch (e) {
      if (mounted) notify(context, e.message);
    } catch (_) {
      if (mounted) notify(context, 'The picture couldn\'t be made. Try again.');
    }
  }

  void _menu(String action) => switch (action) {
    'pages' => _showPages(),
    'add' => _addPage(),
    'background' => _background(),
    'pen_only' => _togglePenOnly(),
    'rotate' => _rotate(),
    'fit' => _surface.currentState?.fitContent(),
    'pdf' => _exportPdf(),
    'png' => _exportPng(),
    'notebook' => _moveToNotebook(),
    'rename' => _rename(),
    'delete' => _delete(),
    _ => null,
  };

  String _status(BuildContext context) {
    if (_dirty.isNotEmpty) return 'Editing';
    if (_saved) return 'Saved';
    final when = noteDate(context, _note['updated_at']);
    return when.isEmpty ? '' : 'Edited $when';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, board = _board;
    final shown = board && _pages.isNotEmpty ? [_pages[_boardIndex.clamp(0, _pages.length - 1)]] : _pages;
    final marking = _tool == InkTool.highlighter;
    final selected = _selection?.ids.length ?? 0;
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    PopupMenuItem<String> item(String value, IconData icon, String text, {Color? color}) => PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color ?? c.text2),
          const SizedBox(width: 14),
          Expanded(
            child: Text(text, style: color == null ? null : TextStyle(color: color)),
          ),
        ],
      ),
    );
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _save();
      },
      child: Scaffold(
        backgroundColor: desk(c),
        appBar: GlassAppBar(
          large: false,
          backgroundColor: c.surface,
          automaticallyImplyLeading: widget.onClosed == null,
          titleSpacing: widget.onClosed == null ? 0 : null,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: ColoredBox(
              color: c.stroke,
              child: const SizedBox(height: 1, width: double.infinity),
            ),
          ),
          title: InkWell(
            onTap: _rename,
            borderRadius: const BorderRadius.all(Radius.circular(Radii.control)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    NotesController.displayTitle(_note),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium,
                  ),
                  if (_status(context) case final status when status.isNotEmpty)
                    Text(
                      status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.labelMedium?.copyWith(color: c.faint),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            IconButton(tooltip: 'Undo', icon: const Icon(Icons.undo), onPressed: _undo.isEmpty ? null : _undoLast),
            IconButton(tooltip: 'Redo', icon: const Icon(Icons.redo), onPressed: _redo.isEmpty ? null : _redoLast),
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: _menu,
              itemBuilder: (context) => [
                item('pages', Icons.auto_stories_outlined, 'Pages'),
                item('add', Icons.note_add_outlined, 'Add page'),
                item('background', Icons.grid_4x4, 'Page background'),
                item(
                  'pen_only',
                  _penOnly ? Icons.check_box : Icons.check_box_outline_blank,
                  'Pen only',
                  color: _penOnly ? c.accentText : null,
                ),
                item(
                  'rotate',
                  landscape ? Icons.stay_current_portrait : Icons.screen_rotation_outlined,
                  landscape ? 'Turn upright' : 'Turn sideways',
                ),
                if (board) item('fit', Icons.fit_screen_outlined, 'Fit to content'),
                const PopupMenuDivider(),
                item('pdf', Icons.picture_as_pdf_outlined, 'Export as PDF'),
                item('png', Icons.image_outlined, 'Export page as PNG'),
                item('notebook', Icons.drive_file_move_outline, 'Move to notebook'),
                item('rename', Icons.edit_note, 'Rename'),
                const PopupMenuDivider(),
                item('delete', Icons.delete_outline, 'Delete note', color: c.negative),
              ],
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: Stack(
          children: [
            Positioned.fill(
              child: shown.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(bottom: InkToolbar.space),
                        child: EmptyState(
                          icon: Icons.draw_outlined,
                          title: 'No pages yet',
                          message: 'Pages from your other device appear here after they sync.',
                          action: FilledButton(onPressed: _addPage, child: const Text('Add page')),
                        ),
                      ),
                    )
                  : InkSurface(
                      key: _surface,
                      pages: shown,
                      board: board,
                      tool: _tool,
                      color: marking ? _markColor : _penColor,
                      width: marking ? _markWidth : _penWidth,
                      penOnly: _penOnly,
                      images: _images,
                      selection: _selection,
                      onStroke: _stroke,
                      onErase: _erase,
                      onSelect: _select,
                      onMoveSelection: _moveSelection,
                      onCurrentPage: (index) {
                        if (!board && index != _current) setState(() => _current = index);
                      },
                    ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: InkToolbar(
                tool: _tool,
                color: marking ? _markColor : _penColor,
                onTool: (tool) => setState(() {
                  _tool = tool;
                  if (tool != InkTool.lasso) _selection = null;
                }),
                onPenSettings: _penSettings,
                onPaste: _clipboard.isEmpty ? null : _paste,
                selected: selected,
                onDelete: _deleteSelection,
                onCopy: _copySelection,
                onRecolour: _recolourSelection,
                onDone: () => setState(() => _selection = null),
                board: board
                    ? (
                        index: _boardIndex,
                        count: _pages.length,
                        onPrevious: () => setState(() {
                          _boardIndex = math.max(0, _boardIndex - 1);
                          _selection = null;
                        }),
                        onNext: () => setState(() {
                          _boardIndex = math.min(_pages.length - 1, _boardIndex + 1);
                          _selection = null;
                        }),
                        onAdd: _addPage,
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Color desk(AppColors c) => Color.alphaBlend(c.isDark ? const Color(0x0FFFFFFF) : const Color(0x0F14161C), c.canvas);

class _BackgroundForm extends StatefulWidget {
  const _BackgroundForm({required this.options, required this.current});
  final List<String> options;
  final String current;

  @override
  State<_BackgroundForm> createState() => _BackgroundFormState();
}

class _BackgroundFormState extends State<_BackgroundForm> {
  bool _all = false;

  static const _labels = {'blank': 'Blank', 'lines': 'Lines', 'grid': 'Grid', 'dots': 'Dots'};

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final option in widget.options)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            option == widget.current ? Icons.radio_button_checked : Icons.radio_button_unchecked,
            color: option == widget.current ? context.colors.accent : context.colors.faint,
          ),
          title: Text(_labels[option] ?? option),
          onTap: () => Navigator.pop(context, (option, _all)),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('All pages'),
        value: _all,
        onChanged: (v) => setState(() => _all = v),
      ),
    ],
  );
}

class _RangeForm extends StatefulWidget {
  const _RangeForm({required this.count, required this.current});
  final int count, current;

  @override
  State<_RangeForm> createState() => _RangeFormState();
}

class _RangeFormState extends State<_RangeForm> {
  late final _from = TextEditingController(text: '1');
  late final _to = TextEditingController(text: '${widget.count}');
  String? _problem;

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  void _range() {
    final from = int.tryParse(_from.text.trim()), to = int.tryParse(_to.text.trim());
    if (from == null || to == null || from < 1 || to > widget.count || from > to) {
      setState(() => _problem = 'Pick pages from 1 to ${widget.count}.');
      return;
    }
    Navigator.pop(context, (from, to));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton(
        onPressed: () => Navigator.pop(context, (1, widget.count)),
        child: Text(widget.count == 1 ? 'The page' : 'All ${widget.count} pages'),
      ),
      if (widget.count > 1) ...[
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: () => Navigator.pop(context, (widget.current, widget.current)),
          child: Text('Only page ${widget.current}'),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 110,
              child: Field(
                'From page',
                child: TextField(controller: _from, keyboardType: TextInputType.number),
              ),
            ),
            SizedBox(
              width: 110,
              child: Field(
                'To page',
                child: TextField(controller: _to, keyboardType: TextInputType.number, onSubmitted: (_) => _range()),
              ),
            ),
          ],
        ),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(_problem!, style: TextStyle(color: context.colors.negative)),
          ),
        TextButton(onPressed: _range, child: const Text('Export these pages')),
      ],
    ],
  );
}

class InkPageList extends StatefulWidget {
  const InkPageList({
    super.key,
    required this.note,
    required this.ink,
    required this.pages,
    required this.onOpen,
    required this.onAdd,
    required this.onDelete,
    required this.onMove,
  });

  final Json note;
  final InkNotes ink;
  final List<InkPage> Function() pages;
  final ValueChanged<int> onOpen;
  final Future<void> Function() onAdd;
  final Future<void> Function(InkPage page) onDelete;
  final Future<void> Function(int from, int to) onMove;

  @override
  State<InkPageList> createState() => _InkPageListState();
}

class _InkPageListState extends State<InkPageList> {
  Future<void> _after(Future<void> Function() action) async {
    await action();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final pages = widget.pages(), c = context.colors;
    return Scaffold(
      appBar: const GlassAppBar(large: false, title: Text('Pages')),
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        tooltip: 'Add page',
        onPressed: () => _after(widget.onAdd),
        child: const Icon(Icons.add),
      ),
      body: ListView.builder(
        padding: pagePadding,
        itemCount: pages.length,
        itemBuilder: (context, i) {
          final page = pages[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: InkWell(
                onTap: () {
                  widget.onOpen(i);
                  Navigator.pop(context);
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 60,
                        height: 64,
                        child: Center(
                          child: AspectRatio(
                            aspectRatio: page.w / page.h,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: paperColor,
                                borderRadius: BorderRadius.circular(3),
                                border: Border.all(color: c.stroke),
                                boxShadow: [BoxShadow(color: c.shadow, blurRadius: 6, offset: const Offset(0, 2))],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: CustomPaint(painter: _ThumbPainter(page)),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Page ${i + 1}', style: context.text.titleSmall?.copyWith(fontSize: 16)),
                            const SizedBox(height: 2),
                            Text(
                              page.pdfFile != null ? 'PDF page ${page.pdfPage + 1}' : _kind(page),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.labelMedium?.copyWith(color: c.faint),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Page ${i + 1} options',
                        onSelected: (action) => switch (action) {
                          'up' => _after(() => widget.onMove(i, i - 1)),
                          'down' => _after(() => widget.onMove(i, i + 1)),
                          'delete' => _after(() => widget.onDelete(page)),
                          _ => null,
                        },
                        itemBuilder: (context) => [
                          if (i > 0) const PopupMenuItem(value: 'up', child: Text('Move up')),
                          if (i < pages.length - 1) const PopupMenuItem(value: 'down', child: Text('Move down')),
                          const PopupMenuItem(value: 'delete', child: Text('Delete page')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  static String _kind(InkPage page) {
    if (page.isBoard) return 'Board';
    final count = page.strokes.length;
    return count == 0 ? 'Empty' : (count == 1 ? '1 stroke' : '$count strokes');
  }
}

class _ThumbPainter extends CustomPainter {
  _ThumbPainter(this.page);
  final InkPage page;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / page.w);
    paintBackground(canvas, page);
    paintStrokes(canvas, page.strokes);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ThumbPainter old) => !identical(old.page.strokes, page.strokes) || old.page != page;
}
