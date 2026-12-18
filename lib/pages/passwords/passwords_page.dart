import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/password_health.dart';
import '../../controllers/vault.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../services/privacy.dart';
import '../../widgets/widgets.dart';
import 'entry_sheets.dart';
import 'lock_screen.dart';

class PasswordsPage extends StatelessWidget {
  const PasswordsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final vault = context.watch<VaultController>();
    context.watch<AppDatabase>();
    return PrivateScreen(
      child: vault.isUnlocked
          ? Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => vault.touch(),
              child: _EntryList(vault),
            )
          : LockScreen(vault, key: ValueKey(vault.isInitialised)),
    );
  }
}

class _EntryList extends StatefulWidget {
  const _EntryList(this.vault);
  final VaultController vault;

  @override
  State<_EntryList> createState() => _EntryListState();
}

class _EntryListState extends State<_EntryList> {
  final _search = TextEditingController();
  PasswordFlag? _only;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _copy(String id) async {
    try {
      await widget.vault.copyPassword(id);
      if (mounted) notify(context, 'Password copied. ${clipboardNote(widget.vault)}');
    } on VaultException catch (error) {
      if (mounted) notify(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vault = widget.vault, words = _search.text.trim();
    final db = context.read<AppDatabase>();
    final health = db.cached(('password_health',), vault.health);
    final only = _only;
    final found = db.cached(('passwords', words), () => vault.entries(words));
    final entries = only == null ? found : [...found.where((e) => health['${e['id']}']?.contains(only) ?? false)];
    final none = found.isEmpty && words.isEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Passwords'),
        actions: [
          IconButton(tooltip: 'Lock', icon: const Icon(Icons.lock_outline), onPressed: vault.lock),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        tooltip: 'Add password',
        onPressed: () => showEntryForm(context, vault),
        child: const Icon(Icons.add),
      ),
      body: LayoutBuilder(
        builder: (context, size) {
          final side = ((size.maxWidth - 720) / 2).clamp(0.0, double.infinity);
          return ListView.builder(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: pagePadding + EdgeInsets.symmetric(horizontal: side),
            itemCount: entries.isEmpty ? 2 : entries.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return none
                    ? const SizedBox()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [_healthCard(context, healthCounts(health)), _searchField()],
                      );
              }
              if (none) {
                return const EmptyState(
                  icon: Icons.key_outlined,
                  title: 'No passwords saved',
                  message: 'Add your first login. Its password is encrypted before it is saved.',
                );
              }
              if (entries.isEmpty && only != null) {
                return EmptyState(
                  icon: Icons.verified_user_outlined,
                  title: 'Nothing to fix here',
                  message: 'No ${only.label.toLowerCase()} passwords match.',
                  action: TextButton(onPressed: () => setState(() => _only = null), child: const Text('Show all')),
                );
              }
              if (entries.isEmpty) {
                return const EmptyState(
                  icon: Icons.search,
                  title: 'No matches',
                  message: 'Try a different service, username or website.',
                );
              }
              final entry = entries[i - 1];
              return _row(context, entry, health['${entry['id']}'] ?? const {});
            },
          );
        },
      ),
    );
  }

  Widget _searchField() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: _search,
      autocorrect: false,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search passwords',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => setState(_search.clear),
              ),
      ),
      onChanged: (_) {
        widget.vault.touch();
        setState(() {});
      },
    ),
  );

  Widget _healthCard(BuildContext context, Map<PasswordFlag, int> counts) {
    final c = context.colors, problems = counts.values.any((n) => n > 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    problems ? Icons.shield_outlined : Icons.verified_user_outlined,
                    size: 20,
                    color: problems ? c.warning : c.positive,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Password health', style: context.text.titleMedium)),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                problems ? healthSummary(counts) : 'No reused, weak or old passwords.',
                style: context.text.bodyMedium?.copyWith(color: c.muted),
              ),
              if (problems) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final flag in PasswordFlag.values)
                      if ((counts[flag] ?? 0) > 0 || _only == flag)
                        FilterChip(
                          label: Text('${flag.label} ${counts[flag] ?? 0}'),
                          tooltip: 'Show only ${flag.label.toLowerCase()} passwords',
                          selected: _only == flag,
                          onSelected: (on) {
                            widget.vault.touch();
                            setState(() => _only = on ? flag : null);
                          },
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

  Widget _row(BuildContext context, Json entry, Set<PasswordFlag> flags) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Card(
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 14, right: 4),
        title: Text('${entry['service']}', maxLines: 1, overflow: TextOverflow.ellipsis),
        titleTextStyle: context.text.titleMedium,
        subtitle: flags.isEmpty
            ? Text('${entry['username']}', maxLines: 1, overflow: TextOverflow.ellipsis)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${entry['username']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final flag in PasswordFlag.values)
                        if (flags.contains(flag))
                          Tag(flag.label, tone: flag == PasswordFlag.old ? Tone.warning : Tone.negative),
                    ],
                  ),
                ],
              ),
        subtitleTextStyle: context.text.bodyMedium?.copyWith(color: context.colors.muted),
        trailing: IconButton(
          tooltip: 'Copy password',
          icon: const Icon(Icons.copy, size: 20),
          onPressed: () => _copy('${entry['id']}'),
        ),
        onTap: () => showEntry(context, widget.vault, '${entry['id']}'),
      ),
    ),
  );
}
