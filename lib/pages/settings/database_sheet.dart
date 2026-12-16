import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../models/database.dart';
import '../../widgets/widgets.dart';
import '../auth/forms.dart';

const databaseHelpUrl = 'https://www.mongodb.com/docs/atlas/getting-started/';

Future<void> connectDatabase(BuildContext context) =>
    showFormSheet<void>(context, title: 'Connect your database', builder: (_) => const [_DatabaseForm()]);

class _DatabaseForm extends StatefulWidget {
  const _DatabaseForm();

  @override
  State<_DatabaseForm> createState() => _DatabaseFormState();
}

class _DatabaseFormState extends State<_DatabaseForm> {
  final _uri = TextEditingController();
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _uri.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_busy) return;
    if (databaseProblem(_uri.text) case final problem?) return setState(() => _problem = problem);
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _problem = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    void tell(String text) => messenger.showSnackBar(SnackBar(content: Text(text)));
    try {
      await context.read<AppDatabase>().auth.connectDatabase(_uri.text);
      if (mounted) Navigator.pop(context);
      tell('Connected. Your data is in your database too.');
    } catch (error) {
      if (!mounted) return tell(problemText(error));
      setState(() {
        _busy = false;
        _problem = problemText(error);
      });
    }
  }

  Future<void> _help() async {
    bool opened;
    try {
      opened = await launchUrl(Uri.parse(databaseHelpUrl), mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) setState(() => _problem = 'Couldn\'t open your browser. The guide is at $databaseHelpUrl');
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: context.colors.muted);
    return PopScope(
      canPop: !_busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Paste the connection string of a MongoDB database you own. TaskPulse copies your data there and keeps '
            'it in sync. If you already use this database on your computer, the data from both is combined.',
            style: muted,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _help,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.only(right: 8)),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('How to get a free one'),
            ),
          ),
          const SizedBox(height: 8),
          Field(
            'Connection string',
            child: SecretField(
              controller: _uri,
              enabled: !_busy,
              what: 'connection string',
              hint: 'mongodb+srv://…',
              pasteable: true,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() => _problem = null),
              onSubmitted: (_) => _connect(),
            ),
          ),
          Text(
            'In MongoDB Atlas, Network Access must allow access from anywhere (0.0.0.0/0), because a phone\'s address '
            'keeps changing. Only the database password then protects your data, so use a long, random one.',
            style: muted,
          ),
          const SizedBox(height: 16),
          FormProblem(_problem),
          SubmitButton(
            'Connect',
            busyLabel: 'Combining your data…',
            busy: _busy,
            onPressed: _uri.text.trim().isEmpty ? null : _connect,
          ),
          if (_busy)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('This can take a minute.', style: muted, textAlign: TextAlign.center),
            ),
        ],
      ),
    );
  }
}
