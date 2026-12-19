import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import '../settings/rows.dart';
import 'labels.dart';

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
  final bool pausing;

  @override
  State<AppPickerPage> createState() => _AppPickerPageState();
}

class _AppPickerPageState extends State<AppPickerPage> {
  late Set<String> _selected = widget.selected;
  late Future<List<PhoneApp>> _loading = _load();
  String _query = '';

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
    appBar: GlassAppBar(large: false, title: Text(widget.title)),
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
            return CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(Space.page, 8, Space.page, 0),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          onChanged: (text) => setState(() => _query = text.trim().toLowerCase()),
                          decoration: const InputDecoration(
                            hintText: 'Search apps',
                            prefixIcon: Icon(Icons.search, size: 20),
                          ),
                        ),
                        GroupLabel(
                          found.isEmpty
                              ? 'No app with that name'
                              : count(_selected.length, 'app chosen', 'apps chosen'),
                          top: 18,
                        ),
                      ],
                    ),
                  ),
                ),
                LazyRows(
                  count: found.length,
                  keyOf: (i) => ValueKey(found[i].id),
                  padding: EdgeInsets.fromLTRB(Space.page, 0, Space.page, 32 + MediaQuery.paddingOf(context).bottom),
                  row: (context, i) {
                    final app = found[i];
                    return CheckboxListTile(
                      contentPadding: const EdgeInsets.only(left: 14, right: 10),
                      secondary: AppIcon(app),
                      title: Text(app.name),
                      value: _selected.contains(app.id),
                      onChanged: (on) => _toggle(app.id, on!),
                    );
                  },
                ),
              ],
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
    final fallback = Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: context.colors.fill, borderRadius: BorderRadius.circular(9)),
      child: Icon(Icons.android, size: 20, color: context.colors.faint),
    );
    return switch (app?.icon) {
      final icon? => Image.memory(
        icon,
        width: 32,
        height: 32,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => fallback,
      ),
      null => fallback,
    };
  }
}
