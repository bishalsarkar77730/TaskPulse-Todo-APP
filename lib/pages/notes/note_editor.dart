import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../controllers/note_html.dart';
import '../../controllers/notes.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'note_style.dart';
import 'note_toolbar.dart';

/// "14:05", "Yesterday" or "Fri 19 Dec".
String noteDate(BuildContext context, Object? updatedAt) {
  final time = DateTime.tryParse('${updatedAt ?? ''}');
  if (time == null) return '';
  if (dateOnly(time) != dateOnly(DateTime.now())) return friendlyDate(time);
  return MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(time),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
}

/// One note: a page of its own on phones, the right side on tablets. Saves by
/// itself, and only what was changed here.
class NoteEditor extends StatefulWidget {
  const NoteEditor(this.note, {super.key, this.onClosed});

  /// A stored note, or a new one from [NotesController.draft].
  final Json note;

  /// Set when shown next to the list: called when the note is gone.
  final VoidCallback? onClosed;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  static const _saveAfter = Duration(milliseconds: 800);

  late final AppDatabase _db;
  late final NotesController _notes;
  late final String? _user;
  late final AppLifecycleListener _lifecycle;

  final _title = TextEditingController();
  final _body = QuillController(
    document: Document(),
    selection: const TextSelection.collapsed(offset: 0),
    // Pasted text takes the note's look; a web page's would not survive.
    // ignore: experimental_member_use
    config: const QuillControllerConfig(clipboardConfig: QuillClipboardConfig(enableExternalRichPaste: false)),
  );
  final _bodyFocus = FocusNode();
  final _bodyScroll = ScrollController();

  late Json _note = widget.note; // as last read or saved
  late Object? _shown; // the content the editor shows
  late NoteDocument _source;
  late Delta _original;
  bool _stored = false, _saving = false, _saved = false;
  bool _titleEdited = false, _bodyEdited = false;
  StreamSubscription<DocChange>? _changes;
  Timer? _timer;

  String get _id => '${_note['id']}';

  @override
  void initState() {
    super.initState();
    _db = context.read<AppDatabase>()..addListener(_dataChanged);
    _notes = NotesController(_db);
    _user = _db.userId;
    _lifecycle = AppLifecycleListener(onInactive: _save, onPause: _save);
    _stored = _db.notes.get(_id) != null;
    _title.text = '${_note['title'] ?? ''}';
    _showBody();
  }

  @override
  void dispose() {
    _db.removeListener(_dataChanged);
    _lifecycle.dispose();
    _timer?.cancel();
    final save = _takeEdits();
    if (save != null) Future.microtask(save); // other widgets can't be told during dispose
    _changes?.cancel();
    _title.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    _bodyScroll.dispose();
    super.dispose();
  }

  void _showBody() {
    _shown = _note['content'];
    _source = NoteDocument.parse(_shown as String?);
    _changes?.cancel();
    _changes = null;
    if (_source.readOnlyReason != null) return;
    _body.document = Document.fromDelta(_source.delta);
    _original = _body.document.toDelta();
    _changes = _body.document.changes.listen((_) {
      _bodyEdited = true;
      _edited();
    });
  }

  // ── saving ───────────────────────────────────────────────────────────

  void _edited() {
    _timer?.cancel();
    _timer = Timer(_saveAfter, _save);
    setState(() => _saved = false);
  }

  /// What was edited since the last save, as a save to run; null if nothing.
  Future<void> Function()? _takeEdits() {
    final delta = _bodyEdited ? _body.document.toDelta() : null;
    final content = delta == null || delta == _original ? null : _source.toHtml(delta);
    final title = _titleEdited && _title.text != '${_note['title'] ?? ''}' ? _title.text : null;
    _titleEdited = _bodyEdited = false;
    if ((title == null && content == null) || _db.userId != _user) return null;
    if (content != null) {
      _original = delta!;
      _shown = content;
    }
    final db = _db, user = _user, notes = _notes, note = _note;
    return () async {
      if (db.userId == user) await notes.save(note, title: title, content: content);
    };
  }

  void _save() {
    _timer?.cancel();
    final save = _takeEdits();
    if (save != null) {
      _saving = true;
      final done = save(); // readers see it at once; the future is the disk
      _saving = false;
      _note = _db.notes.get(_id) ?? _note;
      _stored = true;
      done.then((_) {
        if (mounted && !_titleEdited && !_bodyEdited) setState(() => _saved = true);
      });
    }
    if (mounted) setState(_showChanges);
  }

  /// Brings the fields that aren't being edited up to date.
  void _showChanges() {
    final title = '${_note['title'] ?? ''}';
    if (!_titleEdited && _title.text != title) _title.text = title;
    if (!_bodyEdited && _note['content'] != _shown) _showBody();
  }

  /// Another device may have changed or deleted the note. What was typed here
  /// and isn't saved yet stays, and wins.
  void _dataChanged() {
    if (_saving || !_stored || _db.userId != _user) return;
    final now = _db.notes.get(_id);
    if (now == null) {
      if (!_titleEdited && !_bodyEdited) _close('This note was deleted.');
      return;
    }
    _note = now;
    setState(_showChanges);
  }

  // ── leaving ──────────────────────────────────────────────────────────

  void _close(String message, {VoidCallback? onUndo}) {
    notify(context, message, action: onUndo == null ? null : 'Undo', onAction: onUndo);
    _db.removeListener(_dataChanged);
    if (widget.onClosed case final onClosed?) {
      onClosed();
    } else if (ModalRoute.of(context) case final route? when route.isActive) {
      route.isCurrent ? Navigator.pop(context) : Navigator.removeRoute(context, route);
    }
  }

  void _delete() {
    _save();
    final notes = _notes, id = _id;
    _stored = false; // the change below is ours
    unawaited(notes.delete(id));
    _close('Note deleted', onUndo: () => notes.restore(id));
  }

  // ── screen ───────────────────────────────────────────────────────────

  String _status(BuildContext context) {
    if (_titleEdited || _bodyEdited) return 'Editing';
    if (_saved) return 'Saved';
    if (!_stored) return 'New note';
    final when = noteDate(context, _note['updated_at']);
    return when.isEmpty ? '' : 'Edited $when';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, reason = _source.readOnlyReason;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _save();
      },
      child: Scaffold(
        backgroundColor: c.surface,
        appBar: AppBar(
          backgroundColor: c.surface,
          automaticallyImplyLeading: widget.onClosed == null,
          title: Text(_status(context), style: context.text.bodySmall?.copyWith(color: c.faint)),
          actions: [
            if (_stored) IconButton(tooltip: 'Delete note', icon: const Icon(Icons.delete_outline), onPressed: _delete),
            const SizedBox(width: 4),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: LayoutBuilder(builder: (context, size) {
              final side = ((size.maxWidth - 760) / 2).clamp(20.0, double.infinity);
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: EdgeInsets.symmetric(horizontal: side), child: _titleField(context)),
                Expanded(child: reason == null ? _editor(context, side) : _reader(context, side, reason)),
              ]);
            }),
          ),
          if (reason == null) NoteToolbar(_body),
        ]),
      ),
    );
  }

  Widget _titleField(BuildContext context) => TextField(
        controller: _title,
        autofocus: !_stored,
        style: context.text.titleLarge,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          hintText: 'Title',
          filled: false,
          contentPadding: EdgeInsets.symmetric(vertical: 10),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
        onChanged: (_) {
          _titleEdited = true;
          _edited();
        },
        onSubmitted: (_) => _bodyFocus.requestFocus(),
      );

  Widget _editor(BuildContext context, double side) => QuillEditor(
        controller: _body,
        focusNode: _bodyFocus,
        scrollController: _bodyScroll,
        config: QuillEditorConfig(
          expands: true,
          placeholder: 'Start writing',
          padding: EdgeInsets.fromLTRB(side, 4, side, 24),
          customStyles: noteStyles(context),
          customStyleBuilder: (attribute) => extraNoteStyle(attribute, context.colors),
          keyboardAppearance: Theme.of(context).brightness,
          onLaunchUrl: _openLink,
        ),
      );

  Widget _reader(BuildContext context, double side, String reason) => ListView(
        padding: EdgeInsets.fromLTRB(side, 4, side, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: context.colors.raised, borderRadius: BorderRadius.circular(8)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.computer, size: 18, color: context.colors.muted),
              const SizedBox(width: 10),
              Expanded(child: Text('This note has $reason. Edit it on your computer.')),
            ]),
          ),
          HtmlWidget(
            readerHtml('${_note['content'] ?? ''}', context.colors),
            key: ValueKey((_note['content'], Theme.of(context).brightness)),
            textStyle: context.text.bodyLarge?.copyWith(height: 1.45),
            customStylesBuilder: (e) => switch (e.localName) {
              'a' => {'color': cssColor(context.colors.accent)},
              'td' || 'th' => {'border': '1px solid ${cssColor(context.colors.lineStrong)}'},
              'table' => {'border': 'none', 'border-collapse': 'collapse'},
              _ => null,
            },
            onTapUrl: (url) {
              _openLink(url);
              return true;
            },
          ),
        ],
      );

  Future<void> _openLink(String address) async {
    final link = linkFrom(address);
    var opened = false;
    try {
      opened = link != null && await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
    } catch (_) {
      // no app for it
    }
    if (!opened && mounted) notify(context, 'This link can\'t be opened on your phone.');
  }
}
