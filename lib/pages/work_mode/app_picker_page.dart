import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import 'labels.dart';

/// Ticking apps on this phone. Saved with each tick.
class AppPickerPage extends StatefulWidget {
  const AppPickerPage({
    super.key,
    required this.title,
    required this.selected,
    required this.onChanged,
    this.pausing = false,
  });
  final String title;
  final Set<String> selected;
  final void Function(Set<String>) onChanged;

  /// Leaves out apps that can't be paused.
  final bool pausing;

  @override
  State<AppPickerPage> createState() => _AppPickerPageState();
}

class _AppPickerPageState extends State<AppPickerPage> {
  late Set<String> _selected = widget.selected;
  late Future<List<PhoneApp>> _loading = _load();
  String _query = '';

  /// The chosen ones first, as they were when the page opened.
  Future<List<PhoneApp>> _load() async {
    final all = await context.read<WorkMode>().listApps();
    final usable = all.where((a) => !widget.pausing || a.canPause).toList(), first = widget.selected;
    return [...usable.where((a) => first.contains(a.id)), ...usable.where((a) => !first.contains(a.id))];
  }

  void _toggle(String id, bool on) {
    setState(() => _selected = on ? {..._selected, id} : ({..._selected}..remove(id)));
    widget.onChanged(_selected);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: FutureBuilder(
              future: _loading,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return SingleChildScrollView(
                    child: EmptyState(
                      icon: Icons.apps,
                      title: 'The apps couldn\'t be read',
                      message: 'Your choices haven\'t changed.',
                      action: OutlinedButton(
                        onPressed: () => setState(() => _loading = _load()),
                        child: const Text('Try again'),
                      ),
                    ),
                  );
                }
                final apps = snapshot.data;
                if (apps == null) return const Center(child: CircularProgressIndicator());
                final found = apps.where((a) => a.name.toLowerCase().contains(_query)).toList();
                return ListView.builder(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.only(bottom: 32),
                  itemCount: found.length + 2,
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: TextField(
                          onChanged: (text) => setState(() => _query = text.trim().toLowerCase()),
                          decoration: const InputDecoration(hintText: 'Search apps', prefixIcon: Icon(Icons.search)),
                        ),
                      );
                    }
                    if (i == 1) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                        child: Text(
                          found.isEmpty ? 'No app with that name' : count(_selected.length, 'app chosen', 'apps chosen'),
                          style: TextStyle(color: context.colors.muted),
                        ),
                      );
                    }
                    final app = found[i - 2];
                    return CheckboxListTile(
                      key: ValueKey(app.id),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                      secondary: AppIcon(app),
                      title: Text(app.name),
                      value: _selected.contains(app.id),
                      onChanged: (on) => _toggle(app.id, on!),
                    );
                  },
                );
              },
            ),
          ),
        ),
      );
}

class AppIcon extends StatelessWidget {
  const AppIcon(this.app, {super.key});
  final PhoneApp? app;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(Icons.android, size: 32, color: context.colors.faint);
    return switch (app?.icon) {
      final icon? => Image.memory(icon,
          width: 32, height: 32, gaplessPlayback: true, excludeFromSemantics: true, errorBuilder: (_, _, _) => fallback),
      null => fallback,
    };
  }
}
