import 'dart:async';

import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/models/remote.dart';
import 'package:taskpulse/models/repository.dart';
import 'package:taskpulse/models/sync.dart' show accountsCollection, deletedCollection;

class OldSync {
  OldSync(this.db);
  final AppDatabase db;
  String? _seen;

  Future<void> check(Remote remote) async {
    final seen = (await remote.find(accountsCollection, {'user_id': db.uid})).firstOrNull?['last_change'] as String?;
    if (seen == _seen && _seen != null) return;
    await syncWith(remote);
    _seen = seen;
  }

  Future<void> syncWith(Remote remote) async {
    final uid = db.uid;
    final gone = await _syncDeletions(remote, uid);
    var uploaded = false, changed = false;
    for (final repo in db.repositories) {
      final docs = await remote.find(repo.name, {'user_id': uid});
      if (uid != db.userId) return;
      final merged = _merge(repo, uid, docs, gone);
      changed |= merged.changed;
      uploaded |= merged.uploads.isNotEmpty;
      if (merged.uploads.isNotEmpty) await remote.upsertAll(repo.name, merged.uploads);
      if (merged.drops.isNotEmpty) await _deleteRemote(remote, repo, uid, merged.drops);
    }
    if (changed) db.changed();
    if (uploaded) await _announce(remote, uid);
  }

  ({List<Upsert> uploads, List<String> drops, bool changed}) _merge(
    Repository repo,
    String uid,
    List<Json> docs,
    Map<String, String> gone,
  ) {
    final theirs = {
      for (final d in docs)
        if (repo.keyOf(d) != null) repo.keyOf(d)!: d,
    };
    final ours = db.store.all(repo.name, uid);
    final uploads = <Upsert>[], drops = <String>[], remove = <String>[], save = <String, Json>{};
    for (final key in {...theirs.keys, ...ours.keys}) {
      final mine = ours[key], other = theirs[key];
      final Json winner;
      final bool upload, keep;
      if (repo is TaskRepository) {
        winner = mergeDay(mine, other)!;
        upload = !sameDay(winner, other);
        keep = sameDay(winner, mine);
      } else if (repo.name == 'habits') {
        winner = mergeHabit(mine, other)!;
        upload = !sameHabit(winner, other);
        keep = sameHabit(winner, mine);
      } else {
        winner = other == null || mine != null && stamp(mine).compareTo(stamp(other)) > 0 ? mine! : other;
        upload = identical(winner, mine);
        keep = sameJson(winner, mine);
      }
      final deletedAt = gone['${repo.name}/$key'];
      if (deletedAt != null && deletedAt.compareTo(stamp(winner)) >= 0) {
        if (mine != null) remove.add(key);
        if (other != null) drops.add(key);
        continue;
      }
      if (upload) uploads.add(_upsert(_keyField(repo), key, uid, winner));
      if (!keep) save[key] = winner;
    }
    if (save.isNotEmpty) unawaited(db.store.putAll(repo.name, uid, save));
    if (remove.isNotEmpty) unawaited(db.store.remove(repo.name, uid, remove));
    return (uploads: uploads, drops: drops, changed: save.isNotEmpty || remove.isNotEmpty);
  }

  Future<Map<String, String>> _syncDeletions(Remote remote, String uid) async {
    final theirs = {
      for (final d in await remote.find(deletedCollection, {'user_id': uid})) '${d['id']}': d,
    };
    final merged = {...theirs};
    db.store.all(deletedCollection, uid).forEach((id, entry) {
      final other = theirs[id];
      if (other == null || '${entry['deleted_at']}'.compareTo('${other['deleted_at']}') > 0) merged[id] = entry;
    });
    final old = merged.keys.where((id) => expired(merged[id]!['deleted_at'])).toList();
    old.forEach(merged.remove);
    unawaited(db.store.putAll(deletedCollection, uid, merged));
    unawaited(db.store.remove(deletedCollection, uid, old));
    final uploads = [
      for (final e in merged.entries)
        if (!sameJson(theirs[e.key], e.value)) _upsert('id', e.key, uid, e.value),
    ];
    if (uploads.isNotEmpty) await remote.upsertAll(deletedCollection, uploads);
    return {for (final e in merged.entries) e.key: '${e.value['deleted_at']}'};
  }

  static String _keyField(Repository repo) => repo is NestedRepository ? 'data.id' : repo.keyField;

  static Upsert _upsert(String field, String key, String uid, Json doc) =>
      (where: {field: key, 'user_id': uid}, set: doc);

  static Future<void> _deleteRemote(Remote remote, Repository repo, String uid, List<String> keys) =>
      remote.deleteMany(repo.name, {
        'user_id': uid,
        _keyField(repo): {r'$in': keys},
      });

  static Future<void> _announce(Remote remote, String uid) =>
      remote.update(accountsCollection, {'user_id': uid}, {'last_change': newId()});
}
