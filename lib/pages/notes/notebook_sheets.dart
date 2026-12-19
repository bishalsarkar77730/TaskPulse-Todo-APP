import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme.dart';
import '../../widgets/widgets.dart';

enum NewNote { text, notebook, whiteboard, pdf }

Future<NewNote?> chooseNewNote(BuildContext context) => showFormSheet<NewNote>(
  context,
  title: 'New',
  builder: (context) {
    Widget option(NewNote value, IconData icon, String title, String detail) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: context.colors.accent),
      title: Text(title),
      subtitle: Text(detail),
      onTap: () => Navigator.pop(context, value),
    );
    return [
      option(NewNote.text, Icons.notes, 'Note', 'Type with formatting'),
      option(NewNote.notebook, Icons.draw_outlined, 'Handwritten notebook', 'Write with a pen or finger on pages'),
      option(NewNote.whiteboard, Icons.dashboard_outlined, 'Whiteboard', 'A big board to sketch and plan'),
      option(
        NewNote.pdf,
        Icons.picture_as_pdf_outlined,
        'Import PDF',
        'Write on a PDF. For slides, save them as PDF first.',
      ),
    ];
  },
);

Future<String?> chooseNotebook(BuildContext context, {required List<String> notebooks, required String current}) =>
    showFormSheet<String>(
      context,
      title: 'Move to notebook',
      builder: (context) => [_NotebookForm(notebooks: notebooks, current: current)],
    );

class _NotebookForm extends StatefulWidget {
  const _NotebookForm({required this.notebooks, required this.current});
  final List<String> notebooks;
  final String current;

  @override
  State<_NotebookForm> createState() => _NotebookFormState();
}

class _NotebookFormState extends State<_NotebookForm> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget choice(String value, String label) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        value == widget.current ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        color: value == widget.current ? context.colors.accent : context.colors.faint,
      ),
      title: Text(label),
      onTap: () => Navigator.pop(context, value),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        choice('', 'No notebook'),
        for (final name in widget.notebooks) choice(name, name),
        const SizedBox(height: 8),
        Field(
          'New notebook',
          child: TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Name'),
            onSubmitted: (_) => _save(),
          ),
        ),
        FilledButton(onPressed: _save, child: const Text('Move')),
      ],
    );
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, name);
  }
}

Future<String?> askTitle(BuildContext context, String current) =>
    showFormSheet<String>(context, title: 'Rename', builder: (context) => [_TitleForm(current)]);

class _TitleForm extends StatefulWidget {
  const _TitleForm(this.current);
  final String current;

  @override
  State<_TitleForm> createState() => _TitleFormState();
}

class _TitleFormState extends State<_TitleForm> {
  late final _title = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Field(
        'Title',
        child: TextField(
          controller: _title,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => Navigator.pop(context, _title.text.trim()),
        ),
      ),
      FilledButton(onPressed: () => Navigator.pop(context, _title.text.trim()), child: const Text('Save')),
    ],
  );
}

Future<bool> saveOrShare(
  BuildContext context, {
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
  required String title,
}) async {
  final share = await showFormSheet<bool>(
    context,
    title: title,
    builder: (context) => [
      FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Save to a folder')),
      const SizedBox(height: 10),
      OutlinedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Share')),
    ],
  );
  if (share == null) return false;
  if (!share) return await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mimeType) != null;
  final file = File('${(await getTemporaryDirectory()).path}/$fileName');
  try {
    await file.writeAsBytes(bytes);
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mimeType)],
        subject: fileName,
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  } finally {
    if (await file.exists()) await file.delete();
  }
}

String safeFileName(String title, String extension) {
  final clean = title.replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return '${clean.isEmpty ? 'Handwritten note' : clean}.$extension';
}
