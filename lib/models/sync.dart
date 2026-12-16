/// Two-way sync with the user's own database. The rules are in soft/SYNC.md
/// and shared with the desktop software.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'database.dart';
import 'merge.dart';
import 'remote.dart';
import 'repository.dart';

const deletedCollection = 'deleted';
const accountsCollection = 'remote_users';
const syncedSettings = ['theme', 'currency', 'finance_budget_alerts'];
const settingsStamp = 'settings_updated_at';

/// Value of the `theme` setting that follows the phone's own light/dark mode.
const systemTheme = 'System';
const _workModeKey = 'work_mode';

enum SyncState {
  /// No database connected: data lives on this phone only.
  none,
  off,
  connecting,
  synced,
  unreachable,
}

class SyncService extends ChangeNotifier {
  SyncService(this._db, this._open);

  static const checkEvery = Duration(minutes: 1);
  static const _fullEvery = 15; // checks; catches programs that don't announce
  static const _sendAfter = Duration(milliseconds: 800);

  final AppDatabase _db;
  final OpenRemote _open;

  String? _uri;
  bool _enabled = true;
  Remote? _remote;
  SyncState _state = SyncState.none;
  SyncState get state => _state;
  DateTime? lastSync;
  String? lastError;

  final _dirty = <String, Set<String>>{};
  bool _needsFull = true;
  String? _seen;
  int _checks = 0;
  int _session = 0; // grows when the account or database changes
  Timer? _sendTimer, _checkTimer;
  Future<void> _lane = Future.value();

  bool get hasDatabase => _uri != null;
  bool get enabled => _enabled;
  bool get _active => _uri != null && _enabled && _db.userId != null;

  // ── lifecycle ────────────────────────────────────────────────────────

  /// Points sync at the signed-in account's database (or none).
  void configure(String? uri, {bool enabled = true}) {
    _session++;
    _uri = (uri == null || uri.isEmpty) ? null : uri;
    _enabled = enabled;
    _dirty.clear();
    _sendTimer?.cancel();
    _checkTimer?.cancel();
    _needsFull = true;
    _seen = null;
    lastSync = null;
    lastError = null;
    _dropConnection();
    _set(_uri == null
        ? SyncState.none
        : _enabled
            ? SyncState.connecting
            : SyncState.off);
  }

  /// Regular checks while the app is on screen.
  void resume() {
    _checkTimer?.cancel();
    if (!_active) return;
    _checkTimer = Timer.periodic(checkEvery, (_) => check());
    check();
  }

  /// Sends what is waiting and stops checking: phones cut the connections of
  /// apps in the background.
  Future<void> pause() async {
    _checkTimer?.cancel();
    _sendTimer?.cancel();
    if (_dirty.isNotEmpty) await _run(_send);
  }

  void _set(SyncState state) {
    _state = state;
    notifyListeners();
  }

  void _dropConnection() {
    final old = _remote;
    _remote = null;
    if (old != null) unawaited(old.close());
  }

  // ── triggers ─────────────────────────────────────────────────────────

  /// Called by the repositories after a local change.
  void localChange(String collection, Iterable<String> keys) {
    if (!_active) return;
    _dirty.putIfAbsent(collection, () => {}).addAll(keys);
    _sendTimer?.cancel();
    _sendTimer = Timer(_sendAfter, () => _run(_send));
  }

  void requestFullSync() {
    if (!_active) return;
    _needsFull = true;
    _sendTimer?.cancel();
    _sendTimer = Timer(_sendAfter, check);
  }

  /// Syncs if another device wrote something, or if anything is still waiting.
  Future<void> check() => _run((remote) async {
        final full = ++_checks % _fullEvery == 0;
        if (_needsFull || full || await _lastChange(remote) != _seen) {
          await _fullSync(remote);
        } else if (_dirty.isNotEmpty) {
          await _send(remote);
        }
      });

  /// "Sync now". Returns null when done, or what went wrong.
  Future<String?> syncNow() async {
    if (!_active) return 'No database is connected.';
    await _run(_fullSync);
    return lastError;
  }

  /// Runs [job] after earlier ones, reconnecting once if the line was cut.
  Future<void> _run(Future<void> Function(Remote) job) {
    final session = _session;
    return _lane = _lane.then((_) async {
      for (var attempt = 0; attempt < 2; attempt++) {
        if (session != _session || !_active) return;
        final reused = _remote != null;
        try {
          if (_remote == null) {
            if (_state != SyncState.synced) _set(SyncState.connecting);
            final remote = await _open(_uri!);
            if (session != _session) {
              unawaited(remote.close());
              return;
            }
            _remote = remote;
          }
          await job(_remote!);
          if (session == _session) {
            lastError = null;
            _set(SyncState.synced);
          }
          return;
        } catch (error) {
          if (session != _session) return;
          debugPrint('Sync failed: ${error.runtimeType}');
          _dropConnection();
          _needsFull = true;
          lastError = error is RemoteException
              ? error.message
              : 'Couldn\'t reach your database. Changes are kept on this phone and sync later.';
          if (!reused) break;
        }
      }
      if (session == _session) _set(SyncState.unreachable);
    });
  }

  // ── sending single changes ───────────────────────────────────────────

  Future<void> _send(Remote remote) async {
    if (_dirty.isEmpty) return;
    final uid = _db.uid;
    final batch = {for (final e in _dirty.entries) e.key: e.value.toList()};
    _dirty.clear();
    for (final repo in _db.repositories) {
      final keys = batch[repo.name];
      if (keys == null) continue;
      final remoteDays = {
        if (repo is TaskRepository)
          for (final d in await remote.find(repo.name, {
            'user_id': uid,
            'date': {r'$in': keys}
          }))
            '${d['date']}': d
      };
      final uploads = <Upsert>[], deletions = <Upsert>[], gone = <String>[];
      for (final key in keys) {
        var doc = _db.store.get(repo.name, uid, key);
        if (doc == null) {
          final entry = _db.store.get(deletedCollection, uid, '${repo.name}/$key');
          if (entry != null) deletions.add(_upsert('id', '${entry['id']}', uid, entry));
          gone.add(key);
          continue;
        }
        if (repo is TaskRepository) {
          final merged = mergeDay(doc, remoteDays[key])!;
          if (!sameDay(merged, doc)) {
            unawaited(_db.store.put(repo.name, uid, key, merged));
            _db.changed();
          }
          doc = merged;
        }
        uploads.add(_upsert(_keyField(repo), key, uid, doc));
      }
      if (deletions.isNotEmpty) await remote.upsertAll(deletedCollection, deletions);
      if (gone.isNotEmpty) await _deleteRemote(remote, repo, uid, gone);
      if (uploads.isNotEmpty) await remote.upsertAll(repo.name, uploads);
    }
    await _announce(remote, uid);
  }

  static String _keyField(Repository repo) => repo is NestedRepository ? 'data.id' : repo.keyField;

  static Upsert _upsert(String field, String key, String uid, Json doc) =>
      (where: {field: key, 'user_id': uid}, set: doc);

  static Future<void> _deleteRemote(Remote remote, Repository repo, String uid, List<String> keys) =>
      remote.deleteMany(repo.name, {
        'user_id': uid,
        _keyField(repo): {r'$in': keys}
      });

  Future<String?> _lastChange(Remote remote) async =>
      (await remote.find(accountsCollection, {'user_id': _db.uid})).firstOrNull?['last_change'] as String?;

  static Future<void> _announce(Remote remote, String uid) =>
      remote.update(accountsCollection, {'user_id': uid}, {'last_change': newId()});

  // ── full sync ────────────────────────────────────────────────────────

  Future<void> _fullSync(Remote remote) async {
    // Taken before reading anything, so a write in the middle is seen later.
    final seen = await _lastChange(remote);
    _needsFull = false;
    _dirty.clear(); // all of it is covered below
    await syncWith(remote);
    _seen = seen;
    lastSync = DateTime.now();
  }

  /// Makes this phone and [remote] the same.
  Future<void> syncWith(Remote remote) async {
    final uid = _db.uid;
    await _db.auth.syncAccount(remote);
    await _syncSettings(remote, uid);
    await _syncWorkMode(remote, uid);
    final gone = await _syncDeletions(remote, uid);
    var uploaded = false, changed = false;
    for (final repo in _db.repositories) {
      final docs = await remote.find(repo.name, {'user_id': uid});
      if (uid != _db.userId) return; // signed out meanwhile
      final merged = _merge(repo, uid, docs, gone);
      changed |= merged.changed;
      uploaded |= merged.uploads.isNotEmpty;
      if (merged.uploads.isNotEmpty) await remote.upsertAll(repo.name, merged.uploads);
      if (merged.drops.isNotEmpty) await _deleteRemote(remote, repo, uid, merged.drops);
    }
    if (changed) _db.changed();
    if (uploaded) await _announce(remote, uid);
  }

  /// No awaits in here, so nothing can be edited halfway through a merge.
  ({List<Upsert> uploads, List<String> drops, bool changed}) _merge(
      Repository repo, String uid, List<Json> docs, Map<String, String> gone) {
    final theirs = {
      for (final d in docs)
        if (repo.keyOf(d) != null) repo.keyOf(d)!: d
    };
    final ours = _db.store.all(repo.name, uid);
    final uploads = <Upsert>[], drops = <String>[], remove = <String>[], save = <String, Json>{};
    for (final key in {...theirs.keys, ...ours.keys}) {
      final mine = ours[key], other = theirs[key];
      final Json winner;
      final bool upload, keep;
      if (repo is TaskRepository) {
        winner = mergeDay(mine, other)!;
        upload = !sameDay(winner, other);
        keep = sameDay(winner, mine);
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
    if (save.isNotEmpty) unawaited(_db.store.putAll(repo.name, uid, save));
    if (remove.isNotEmpty) unawaited(_db.store.remove(repo.name, uid, remove));
    return (uploads: uploads, drops: drops, changed: save.isNotEmpty || remove.isNotEmpty);
  }

  /// Combines both lists of deletions. Returns `collection/key` -> when.
  Future<Map<String, String>> _syncDeletions(Remote remote, String uid) async {
    final theirs = {for (final d in await remote.find(deletedCollection, {'user_id': uid})) '${d['id']}': d};
    final merged = {...theirs};
    _db.store.all(deletedCollection, uid).forEach((id, entry) {
      final other = theirs[id];
      if (other == null || '${entry['deleted_at']}'.compareTo('${other['deleted_at']}') > 0) merged[id] = entry;
    });
    final old = merged.keys.where((id) => expired(merged[id]!['deleted_at'])).toList();
    old.forEach(merged.remove);
    unawaited(_db.store.putAll(deletedCollection, uid, merged));
    unawaited(_db.store.remove(deletedCollection, uid, old));
    final uploads = [
      for (final e in merged.entries)
        if (!sameJson(theirs[e.key], e.value)) _upsert('id', e.key, uid, e.value)
    ];
    if (uploads.isNotEmpty) await remote.upsertAll(deletedCollection, uploads);
    return {for (final e in merged.entries) e.key: '${e.value['deleted_at']}'};
  }

  Future<void> _syncSettings(Remote remote, String uid) async {
    final account = (await remote.find(accountsCollection, {'user_id': uid})).firstOrNull;
    final theirs = '${account?[settingsStamp] ?? ''}', ours = '${_db.setting(settingsStamp) ?? ''}';
    final values = account?['settings'];
    if (values is Map && theirs.compareTo(ours) >= 0) {
      var changed = false;
      for (final key in syncedSettings) {
        if (values.containsKey(key) && values[key] != _db.setting(key) && !_phoneOnly(key)) {
          await _db.store.setSetting(key, values[key]);
          changed = true;
        }
      }
      await _db.store.setSetting(settingsStamp, theirs);
      if (changed) _db.changed();
      return;
    }
    final mine = {
      for (final key in syncedSettings)
        if (_db.setting(key) != null && !_phoneOnly(key)) 'settings.$key': _db.setting(key)
    };
    if (mine.isNotEmpty) {
      await remote.update(accountsCollection, {'user_id': uid}, {...mine, settingsStamp: ours, 'last_change': newId()});
    }
  }

  /// "Same as the phone" makes no sense on a computer, so it stays here.
  bool _phoneOnly(String key) => key == 'theme' && _db.setting(key) == systemTheme;

  // ── work mode ────────────────────────────────────────────────────────

  /// Told about sessions the user started or stopped on another device.
  void Function(Json state)? onWorkMode;

  Json? get _workMode {
    final state = _db.setting(_workModeKey) as Json?;
    return state?['user_id'] == _db.userId ? state : null;
  }

  /// Shares a session the user started or stopped on this phone.
  Future<void> shareWorkMode(Json state) async {
    final known = '${_workMode?['changed_at'] ?? ''}';
    if (_db.userId == null || '${state['changed_at']}'.compareTo(known) <= 0) return;
    await _db.store.setSetting(_workModeKey, {...state, 'user_id': _db.uid});
    if (_active) await _run((remote) => _syncWorkMode(remote, _db.uid));
  }

  Future<void> _syncWorkMode(Remote remote, String uid) async {
    final theirs = (await remote.find(accountsCollection, {'user_id': uid})).firstOrNull?['work_mode'] as Json?;
    final ours = _workMode;
    final order = '${theirs?['changed_at'] ?? ''}'.compareTo('${ours?['changed_at'] ?? ''}');
    if (order > 0) {
      await _db.store.setSetting(_workModeKey, {...theirs!, 'user_id': uid});
      onWorkMode?.call(theirs);
    } else if (order < 0) {
      await remote.update(accountsCollection, {'user_id': uid}, {
        'work_mode': {...ours!}..remove('user_id'),
        'last_change': newId(),
      });
    }
  }

  @override
  void dispose() {
    _session++; // whatever is still running gives up quietly
    _uri = null;
    _dropConnection();
    _sendTimer?.cancel();
    _checkTimer?.cancel();
    super.dispose();
  }
}
