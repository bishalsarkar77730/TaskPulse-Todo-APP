import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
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
    final entries = context.read<AppDatabase>().cached(('passwords', words), () => vault.entries(words));
    final none = entries.isEmpty && words.isEmpty;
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
              if (i == 0) return none ? const SizedBox() : _searchField();
              if (none) {
                return const EmptyState(
                  icon: Icons.key_outlined,
                  title: 'No passwords saved',
                  message: 'Add your first login. Its password is encrypted before it is saved.',
                );
              }
              if (entries.isEmpty) {
                return const EmptyState(
                  icon: Icons.search,
                  title: 'No matches',
                  message: 'Try a different service, username or website.',
                );
              }
              return _row(context, entries[i - 1]);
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

  Widget _row(BuildContext context, Json entry) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Card(
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 14, right: 4),
        title: Text('${entry['service']}', maxLines: 1, overflow: TextOverflow.ellipsis),
        titleTextStyle: context.text.titleMedium,
        subtitle: Text('${entry['username']}', maxLines: 1, overflow: TextOverflow.ellipsis),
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
