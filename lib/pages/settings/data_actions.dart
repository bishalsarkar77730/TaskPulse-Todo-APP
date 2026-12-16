/// Exporting and importing, with everything the user sees of it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../controllers/export.dart';
import '../../controllers/safety.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../widgets/widgets.dart';

/// Offers to share an export or save it to a folder.
Future<void> exportData(BuildContext context) async {
  final db = context.read<AppDatabase>();
  final share = await showFormSheet<bool>(context, title: 'Export data', builder: (context) => [
        const Text('This makes one file with everything in your account. TaskPulse can import it on a computer or '
            'another phone.'),
        const SizedBox(height: 10),
        Text(
            'The file isn\'t protected: anyone who has it can read your tasks, notes and money records. Only saved '
            'passwords stay encrypted.',
            style: TextStyle(color: context.colors.warning)),
        const SizedBox(height: 20),
        FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Save to a folder')),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Share')),
      ]);
  if (share == null || !context.mounted) return;
  final box = context.findRenderObject() as RenderBox?;
  // Tablets open the share sheet next to this.
  final origin = box == null ? null : box.localToGlobal(Offset.zero) & Size(box.size.width, 1);
  try {
    final text = ExportController(db).export();
    if (!(share ? await _share(text, origin) : await _save(text))) return;
    await SafetyController(db).dismiss(); // there is a copy elsewhere now
    if (context.mounted) notify(context, share ? 'Export shared' : 'Export saved');
  } catch (_) {
    if (context.mounted) notify(context, 'The export didn\'t work. Check the space left on your phone and try again.');
  }
}

Future<bool> _save(String text) async =>
    await FilePicker.saveFile(
        fileName: ExportController.fileName(), bytes: utf8.encode(text), mimeType: 'application/json') !=
    null;

Future<bool> _share(String text, Rect? origin) async {
  final file = File('${(await getTemporaryDirectory()).path}/${ExportController.fileName()}');
  try {
    await file.writeAsString(text);
    final result = await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'TaskPulse export',
        sharePositionOrigin: origin));
    return result.status != ShareResultStatus.dismissed;
  } finally {
    if (await file.exists()) await file.delete(); // it isn't encrypted
  }
}

/// Lets the user pick an export and adds what is missing here.
Future<void> importData(BuildContext context) async {
  final db = context.read<AppDatabase>();
  String title = 'Import failed', message;
  try {
    // Any type: some phones don't recognise .json and would grey it out.
    final file = await FilePicker.pickFile();
    if (file == null) return;
    final result = await ExportController(db).import(await file.readAsBytes());
    title = 'Import finished';
    message = [
      result.added.isEmpty
          ? 'Everything in that file is already here.'
          : 'Added:\n${[for (final e in result.added.entries) '${e.value} ${e.key}'].join('\n')}',
      if (result.vaultSkipped)
        'The saved passwords in that file were skipped because they use a different master password.',
    ].join('\n\n');
  } on ImportException catch (error) {
    message = error.message;
  } catch (_) {
    message = 'That file couldn\'t be opened.';
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: Text(message),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    ),
  );
}
