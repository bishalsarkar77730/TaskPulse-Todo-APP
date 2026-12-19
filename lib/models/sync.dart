import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../core/crypto.dart' show sha256, toHex;
import 'database.dart';
import 'merge.dart';
import 'remote.dart';
import 'repository.dart';

const deletedCollection = 'deleted';
const accountsCollection = 'remote_users';
const syncedSettings = [
  'theme',
  'currency',
  'finance_budget_alerts',
  'weekly_review_done',
  'special_dates',
  'special_dates_reminders',
  'finance_money_reminders',
  'finance_summary_seen',
  'finance_networth',
  'finance_account_digits',
  'finance_saved_notes',
];
const settingsStamp = 'settings_updated_at';
const systemTheme = 'System';
const _workModeKey = 'work_mode';
const syncStateKey = 'sync_state';
const unsentKey = 'sync_unsent';
const _window = Duration(days: 3);
const _late = Duration(days: 1);
const _completeEvery = Duration(days: 1);
const _batch = 250;
const _batches = {'notes': 50, 'ink_pages': 20};
const _slice = 100;
const _unsentLimit = 300;
const _indexFrom = 200;

String _before(String moment, Duration span) => DateTime.parse(moment).subtract(span).toIso8601String();

({String? token, String written}) _splitMarker(String marker) {
  final parts = marker.split('.');
  return parts.length == 3 ? (token: parts[1], written: parts[2]) : (token: null, written: '');
}

Iterable<List<T>> _chunks<T>(Iterable<T> items, int size) sync* {
  final list = items.toList();
  for (var at = 0; at < list.length; at += size) {
    yield list.sublist(at, at + size > list.length ? list.length : at + size);
  }
}

typedef _Print = ({Object? Function(Json doc) look, Map<String, Object> fields});

Object? _printDay(Json doc) => [
  stamp(doc),
  [for (final t in doc['tasks'] as List? ?? const []) (t as Map)['updated_at']],
  doc['removed'] ?? const {},
  doc['replicated_to_tomorrow'] == true,
];

Object? _printHabit(Json doc) => [
  stamp(doc),
  {...?doc['data'] as Map?}..remove('checkins'),
];

const _prints = <String, _Print>{
  'todos': (
    look: _printDay,
    fields: {
      '_id': 0,
      'date': 1,
      'updated_at': 1,
      'last_updated': 1,
      'removed': 1,
      'replicated_to_tomorrow': 1,
      'tasks.updated_at': 1,
    },
  ),
  'habits': (look: _printHabit, fields: {'_id': 0, 'data.checkins': 0}),
};

class _Stopped implements Exception {
  const _Stopped();
}

enum SyncState { none, off, connecting, synced, unreachable, failed }

class SyncService extends ChangeNotifier {
  SyncService(this._db, this._open);

  static const checkEvery = Duration(minutes: 1);
  static const _fullEvery = 15;
  static const _sendAfter = Duration(milliseconds: 800);

  static int small = 1500;

  final AppDatabase _db;
  final OpenRemote _open;

  String? _uri;
  bool _enabled = true;
  Remote? _remote;
  SyncState _state = SyncState.none;
  SyncState get state => _state;
  DateTime? lastSync;
  String? lastError;

  String? _unsentOwner;
  final _unsent = <String, Map<String, Object>>{};
  Json? _known;
  bool _announceLate = false;
  bool _owesNews = false;
  bool _onScreen = false;
  int _forgotten = 0;
  int _checks = 0;
  int _session = 0;
  Timer? _sendTimer, _checkTimer;
  Future<void> _lane = Future.value();

  bool get hasDatabase => _uri != null;
  bool get enabled => _enabled;
  bool get _active => _uri != null && _enabled && _db.userId != null;

  void configure(String? uri, {bool enabled = true}) {
    _session++;
    _uri = (uri == null || uri.isEmpty) ? null : uri;
    _enabled = enabled;
    _sendTimer?.cancel();
    _checkTimer?.cancel();
    lastSync = null;
    lastError = null;
    _dropConnection();
    _set(
      _uri == null
          ? SyncState.none
          : _enabled
          ? SyncState.connecting
          : SyncState.off,
    );
  }

  void resume() {
    _checkTimer?.cancel();
    _onScreen = true;
    if (!_active) return;
    _checkTimer = Timer.periodic(checkEvery, (_) => check());
    check();
  }

  Future<void> pause() async {
    _checkTimer?.cancel();
    _sendTimer?.cancel();
    _onScreen = false;
    if (_waiting.isNotEmpty) await _run(_send);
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

  void localChange(String collection, Iterable<String> keys) {
    if (_uri == null || _db.userId == null) return;
    _remember(collection, keys);
    if (!_active) return;
    _sendTimer?.cancel();
    _sendTimer = Timer(_sendAfter, () => _run(_send));
  }

  void requestFullSync() {
    if (!_active) return;
    _sendTimer?.cancel();
    _sendTimer = Timer(_sendAfter, check);
  }

  Future<void> check() => _run((remote) async {
    final uid = _db.uid, all = ++_checks % _fullEvery == 0;
    final account = await _account(remote, uid);
    await _syncShared(remote, uid, account);
    final marker = '${account?['last_change'] ?? ''}', state = _stateFor(_address(_uri!));
    if (all || marker != state?['seen'] || _onScreen && _needsComplete(state, marker, nowIso())) {
      await _syncRecords(remote, uid, marker, _address(_uri!));
    } else {
      await _send(remote);
    }
    lastSync = DateTime.now();
  });

  Future<String?> syncNow() async {
    if (!_active) return 'No database is connected.';
    await _run((remote) async {
      await syncWith(remote);
      lastSync = DateTime.now();
    });
    return lastError;
  }

  Future<bool> remoteJob(Future<void> Function(Remote remote) job) async {
    if (!_active) return false;
    var done = false;
    await _run((remote) async {
      await job(remote);
      done = true;
    });
    return done;
  }

  Future<void> _run(Future<void> Function(Remote) job) {
    final session = _session;
    return _lane = _lane.then((_) async {
      var offline = true;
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
          debugPrint('Sync failed: ${error.runtimeType} ${withoutSecrets(error)}');
          final problem = problemOf(error, connected: _remote != null);
          _dropConnection();
          lastError = problem.message;
          offline = problem.offline;
          if (!reused) break;
        }
      }
      if (session == _session) _set(offline ? SyncState.unreachable : SyncState.failed);
    });
  }

  String _address(String uri) => toHex(sha256(utf8.encode(uri))).substring(0, 16);

  void forget() {
    _forgotten++;
    _known = null;
    _unsentOwner = _db.userId;
    _unsent.clear();
    unawaited(_db.store.setSetting(syncStateKey, null));
    unawaited(_db.store.setSetting(unsentKey, null));
  }

  Json? _stateFor(String address) {
    final state = _known ??= _db.setting(syncStateKey) as Json?;
    return state?['user_id'] == _db.userId && state?['database'] == address ? state : null;
  }

  void _saveState(Json state) {
    _known = state;
    unawaited(_db.store.setSetting(syncStateKey, state));
  }

  Map<String, Map<String, Object>> get _waiting {
    final uid = _db.userId;
    if (uid == null || _unsentOwner == uid) return _unsent;
    _unsent.clear();
    final saved = _db.setting(unsentKey) as Json?;
    if (saved?['user_id'] == uid) {
      (saved!['keys'] as Json).forEach((name, keys) => _unsent[name] = {for (final k in keys as List) '$k': Object()});
    } else if (saved != null) {
      forget();
    }
    _unsentOwner = uid;
    return _unsent;
  }

  void _remember(String collection, Iterable<String> keys) {
    final waiting = _waiting.putIfAbsent(collection, () => {});
    final before = waiting.length;
    for (final key in keys) {
      waiting[key] = Object();
    }
    if (waiting.length == before) return;
    if (waiting.length > _unsentLimit && _known?.isNotEmpty != false) {
      _forgotten++;
      _known = const {};
      unawaited(_db.store.setSetting(syncStateKey, null));
    }
    if (waiting.length <= _unsentLimit) _saveUnsent();
  }

  void _saveUnsent() => unawaited(
    _db.store.setSetting(
      unsentKey,
      _unsent.isEmpty
          ? null
          : {
              'user_id': _unsentOwner,
              'keys': {for (final e in _unsent.entries) e.key: e.value.keys.take(_unsentLimit).toList()},
            },
    ),
  );

  Map<String, Map<String, Object>> _snapshot() => {
    for (final e in _waiting.entries) e.key: {...e.value},
  };

  void _sent(Map<String, Map<String, Object>> sent) {
    if (sent.isEmpty) return;
    for (final e in sent.entries) {
      final waiting = _unsent[e.key];
      waiting?.removeWhere((key, change) => identical(change, e.value[key]));
      if (waiting?.isEmpty ?? false) _unsent.remove(e.key);
    }
    _saveUnsent();
  }

  Future<void> _send(Remote remote) async {
    if (_waiting.isEmpty && !_owesNews) return;
    final uid = _db.uid, sending = _snapshot(), outcome = _Outcome();
    await _sendDeletions(remote, uid, sending);
    for (final repo in _db.repositories) {
      if (sending[repo.name] case final keys?) await _exchange(remote, repo, uid, keys.keys, outcome);
    }
    if (outcome.changed) _db.changed();
    await _announce(remote, uid);
    _sent(sending);
  }

  static String _keyField(Repository repo) => repo is NestedRepository ? 'data.id' : repo.keyField;

  static Upsert _upsert(String field, String key, String uid, Json doc) =>
      (where: {field: key, 'user_id': uid}, set: doc);

  Future<void> _upload(Remote remote, String collection, List<Upsert> uploads) async {
    for (final some in _chunks(uploads, _batches[collection] ?? _batch)) {
      _owesNews = true;
      await remote.upsertAll(collection, some);
    }
  }

  Future<void> _sendDeletions(Remote remote, String uid, Map<String, Map<String, Object>> sending) async {
    final entries = <String, Json>{};
    for (final e in sending.entries) {
      for (final key in e.value.keys) {
        if (_db.store.get(e.key, uid, key) != null) continue;
        final id = '${e.key}/$key', entry = _db.store.get(deletedCollection, uid, id);
        if (entry != null) entries[id] = entry;
      }
    }
    for (final ids in _chunks(entries.keys, _batch)) {
      final theirs = {
        for (final d in await remote.find(deletedCollection, {
          'user_id': uid,
          'id': {r'$in': ids},
        }))
          '${d['id']}': '${d['deleted_at']}',
      };
      final uploads = <Upsert>[];
      for (final id in ids) {
        final at = '${entries[id]!['deleted_at']}';
        if (at.compareTo(theirs[id] ?? '') <= 0) continue;
        _announceLate |= at.compareTo(_before(nowIso(), _late)) < 0;
        uploads.add(_upsert('id', id, uid, entries[id]!));
      }
      await _upload(remote, deletedCollection, uploads);
    }
  }

  Future<Json?> _account(Remote remote, String uid) async =>
      (await remote.find(accountsCollection, {'user_id': uid})).firstOrNull;

  void _noteLate(Json doc, Json? theirs) {
    if (stamp(doc).compareTo(_before(nowIso(), _late)) < 0 || theirs != null && stamp(theirs) == stamp(doc)) {
      _announceLate = true;
    }
  }

  static String _marker(String token) => '${newId().replaceAll('-', '')}.$token.${nowIso().substring(0, 16)}';

  static String _newToken() => newId().replaceAll('-', '').substring(0, 12);

  Future<void> _announce(Remote remote, String uid, [Json? known]) async {
    final late = _announceLate, who = {'user_id': uid};
    _announceLate = false;
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        final account = await _account(remote, uid);
        if (account == null) return;
        final current = account['last_change'] as String?;
        final token = late ? null : _splitMarker(current ?? '').token;
        final marker = _marker(token ?? _newToken());
        if (!await remote.update(accountsCollection, {...who, 'last_change': current}, {'last_change': marker})) {
          continue;
        }
        final state = _known;
        if (state != null && state['user_id'] == uid && state['seen'] == (current ?? '')) {
          _saveState({...state, 'seen': marker, 'late': _splitMarker(marker).token});
        }
        _owesNews = false;
        if (known != null && known['last_change'] == current) known['last_change'] = marker;
        return;
      }
      await remote.update(accountsCollection, who, {'last_change': _marker(_newToken())});
      _owesNews = false;
    } catch (_) {
      _announceLate |= late;
      rethrow;
    }
  }

  bool _needsComplete(Json? state, String marker, String now) {
    if (state == null || '${state['at']}'.compareTo(now) > 0) return true;
    final last = '${state['complete_at']}';
    if (last.compareTo(now) > 0 || last.compareTo(_before(now, _completeEvery)) <= 0) return true;
    if (marker == state['seen']) return false;
    final (:token, :written) = _splitMarker(marker);
    if (token == null || token != state['late']) return true;
    return written.compareTo(_before('${state['at']}', _late)) < 0 ||
        written.compareTo(DateTime.parse(now).add(_late).toIso8601String()) > 0;
  }

  Future<void> syncWith(Remote remote, {String? uri}) async {
    final uid = _db.uid, account = await _account(remote, uid);
    await _syncShared(remote, uid, account);
    await _syncRecords(remote, uid, '${account?['last_change'] ?? ''}', _address(uri ?? _uri ?? ''));
  }

  Future<void> _syncShared(Remote remote, String uid, Json? account) async {
    await _db.auth.syncAccount(remote, account);
    await _syncSettings(remote, uid, account);
    await _syncWorkMode(remote, uid, account);
  }

  void _stillSignedIn(String uid) {
    if (uid != _db.userId) throw const _Stopped();
  }

  Future<void> _syncRecords(Remote remote, String uid, String marker, String address) async {
    final started = nowIso(), forgotten = _forgotten, sending = _snapshot(), outcome = _Outcome();
    final state = _stateFor(address);
    final isSmall = _db.repositories.fold(0, (sum, r) => sum + _db.store.count(r.name, uid)) <= small;
    final complete = isSmall || state == null || _onScreen && _needsComplete(state, marker, started);
    final unsure = !complete && _needsComplete({...state, 'complete_at': started}, marker, started);
    final since = complete ? null : _before('${state['at']}', _window);

    final touched = await _syncDeletions(remote, uid, since);
    if (!complete) await _sendDeletions(remote, uid, sending);
    final extra = <String, int>{};
    if (complete) {
      for (final repo in _db.repositories) {
        await _compare(remote, repo, uid, touched[repo.name] ?? const {}, outcome);
        if (!isSmall) extra[repo.name] = await _difference(remote, repo.name, uid);
      }
    } else {
      final recent = await Future.wait([
        for (final repo in _db.repositories)
          remote.find(
            repo.name,
            {
              'user_id': uid,
              'updated_at': {r'$gte': since},
            },
            fields: {'_id': 0, _keyField(repo): 1, 'updated_at': 1, 'last_updated': 1},
          ),
      ]);
      for (final (i, repo) in _db.repositories.indexed) {
        _stillSignedIn(uid);
        final keys = <String>{}, repeated = <String>{};
        final looked = <String>{};
        for (final doc in recent[i]) {
          final key = repo.keyOf(doc);
          if (key == null) continue;
          if (!looked.add(key)) repeated.add(key);
          if (stamp(_db.store.get(repo.name, uid, key)) != stamp(doc)) keys.add(key);
        }
        keys.addAll(sending[repo.name]?.keys ?? const []);
        keys.addAll(touched[repo.name] ?? const {});
        await _combine(remote, repo, uid, repeated);
        await _exchange(remote, repo, uid, keys.followedBy(repeated), outcome);
      }
      final differences = await Future.wait([for (final repo in _db.repositories) _difference(remote, repo.name, uid)]);
      var everyDeletion = false;
      for (final (i, repo) in _db.repositories.indexed) {
        extra[repo.name] = differences[i];
        if (differences[i] == ((state['extra'] as Map)[repo.name] ?? 0)) continue;
        if (!everyDeletion) {
          touched.addAll(await _syncDeletions(remote, uid, null));
          everyDeletion = true;
        }
        await _compare(remote, repo, uid, touched[repo.name] ?? const {}, outcome);
        extra[repo.name] = await _difference(remote, repo.name, uid);
      }
    }
    _stillSignedIn(uid);
    if (outcome.changed) _db.changed();
    final saves = !unsure && forgotten == _forgotten;
    if (saves) {
      final found = {
        for (final e in extra.entries)
          if (e.value != 0) e.key: e.value,
      };
      _known = {
        'user_id': uid,
        'database': address,
        'at': started,
        'seen': marker,
        'late': _splitMarker(marker).token,
        'extra': found,
        'complete_at': complete ? started : state['complete_at'],
        'indexed': state?['indexed'] ?? const [],
      };
    }
    if (_owesNews || sending.isNotEmpty) await _announce(remote, uid);
    if (saves && _onScreen && forgotten == _forgotten) await _addIndexes(remote, uid);
    if (_known case final state? when saves && forgotten == _forgotten) _saveState(state);
    _sent(sending);
  }

  Future<int> _difference(Remote remote, String collection, String uid) async =>
      await remote.count(collection, {'user_id': uid}) - _db.store.count(collection, uid);

  Future<void> _addIndexes(Remote remote, String uid) async {
    final done = [...?_known?['indexed'] as List?];
    final fields = {for (final r in _db.repositories) r.name: _keyField(r), deletedCollection: 'id'};
    for (final MapEntry(key: name, value: key) in fields.entries) {
      if (done.contains(name) || _db.store.count(name, uid) < _indexFrom) continue;
      try {
        await remote.addIndex(name, 'taskpulse_key', ['user_id', key]);
        await remote.addIndex(name, 'taskpulse_changed', [
          'user_id',
          name == deletedCollection ? 'deleted_at' : 'updated_at',
        ]);
      } catch (error) {
        debugPrint('No index: ${error.runtimeType}');
      }
      done.add(name);
    }
    _known = {...?_known, 'indexed': done};
  }

  Future<void> _compare(Remote remote, Repository repo, String uid, Iterable<String> also, _Outcome outcome) async {
    final print =
        _prints[repo.name] ?? (look: stamp, fields: {'_id': 0, _keyField(repo): 1, 'updated_at': 1, 'last_updated': 1});
    final theirs = <String, Object?>{}, repeated = <String>{};
    for (final doc in await remote.find(repo.name, {'user_id': uid}, fields: print.fields)) {
      final key = repo.keyOf(doc);
      if (key == null) continue;
      if (theirs.containsKey(key)) repeated.add(key);
      theirs[key] = print.look(doc);
    }
    _stillSignedIn(uid);
    final differing = <String>[], onlyOurs = <String>[];
    var looked = 0;
    final ours = _prints.containsKey(repo.name)
        ? _db.store.each(repo.name, uid).map((e) => (e.key, print.look(e.value)))
        : _db.store.stamps(repo.name, uid);
    for (final (key, look) in ours) {
      if (++looked % _slice == 0) {
        await Future<void>.delayed(Duration.zero);
        _stillSignedIn(uid);
      }
      if (!theirs.containsKey(key)) {
        onlyOurs.add(key);
      } else if (!sameJson(theirs.remove(key), look)) {
        differing.add(key);
      }
    }
    await _combine(remote, repo, uid, repeated);
    await _exchange(remote, repo, uid, {...theirs.keys, ...differing, ...onlyOurs, ...repeated, ...also}, outcome);
  }

  Future<void> _combine(Remote remote, Repository repo, String uid, Iterable<String> keys) async {
    for (final key in keys) {
      await remote.combine(repo.name, {
        'user_id': uid,
        _keyField(repo): key,
      }, (copies) => copies.reduce((a, b) => _winner(repo, a, b)));
      _announceLate = _owesNews = true;
    }
  }

  static Json _winner(Repository repo, Json? ours, Json? theirs) => switch (repo.name) {
    'todos' => mergeDay(ours, theirs)!,
    'habits' => mergeHabit(ours, theirs)!,
    _ => theirs == null || ours != null && stamp(ours).compareTo(stamp(theirs)) > 0 ? ours! : theirs,
  };

  Future<void> _exchange(Remote remote, Repository repo, String uid, Iterable<String> keys, _Outcome outcome) async {
    for (final (i, some) in _chunks(keys.toSet(), _batches[repo.name] ?? _batch).indexed) {
      if (i > 0) await Future<void>.delayed(Duration.zero);
      final docs = await remote.find(repo.name, {
        'user_id': uid,
        _keyField(repo): {r'$in': some},
      });
      _stillSignedIn(uid);
      final (:uploads, :drops) = _merge(repo, uid, docs, some, outcome);
      await _upload(remote, repo.name, uploads);
      if (drops.isNotEmpty) {
        await remote.deleteMany(repo.name, {
          'user_id': uid,
          _keyField(repo): {r'$in': drops},
        });
        _owesNews = true;
      }
    }
  }

  ({List<Upsert> uploads, List<String> drops}) _merge(
    Repository repo,
    String uid,
    List<Json> docs,
    List<String> keys,
    _Outcome outcome,
  ) {
    final theirs = {for (final d in docs) repo.keyOf(d): d};
    final uploads = <Upsert>[], drops = <String>[], remove = <String>[], save = <String, Json>{};
    final same = switch (repo.name) {
      'todos' => sameDay,
      'habits' => sameHabit,
      _ => null,
    };
    for (final key in keys) {
      final mine = _db.store.get(repo.name, uid, key), other = theirs[key];
      if (mine == null && other == null) continue;
      var winner = _winner(repo, mine, other);
      final bool upload, keep;
      if (same != null) {
        upload = !same(winner, other) || stamp(winner) != stamp(other);
        keep = same(winner, mine) && stamp(winner) == stamp(mine);
        outcome.changed |= !same(winner, mine);
      } else {
        upload = identical(winner, mine);
        if (upload && other != null && other.keys.any((k) => !mine!.containsKey(k))) winner = {...other, ...winner};
        keep = sameJson(winner, mine);
        outcome.changed |= !keep;
      }
      final deleted = '${_db.store.get(deletedCollection, uid, '${repo.name}/$key')?['deleted_at'] ?? ''}';
      if (deleted.isNotEmpty && deleted.compareTo(stamp(winner)) >= 0) {
        if (mine != null) remove.add(key);
        if (other != null) drops.add(key);
        outcome.changed |= mine != null;
        continue;
      }
      if (upload) {
        _noteLate(winner, other);
        uploads.add(_upsert(_keyField(repo), key, uid, winner));
      }
      if (!keep) save[key] = winner;
    }
    if (save.isNotEmpty) unawaited(_db.store.putAll(repo.name, uid, save));
    if (remove.isNotEmpty) unawaited(_db.store.remove(repo.name, uid, remove));
    return (uploads: uploads, drops: drops);
  }

  Future<Map<String, Set<String>>> _syncDeletions(Remote remote, String uid, String? since) async {
    final theirs = <String, Json>{}, touched = <String, Set<String>>{};
    var outdated = false;
    for (final entry in await remote.find(deletedCollection, {
      'user_id': uid,
      if (since != null) 'deleted_at': {r'$gte': since},
    })) {
      final id = '${entry['id']}', at = '${entry['deleted_at']}';
      if (expired(at)) {
        outdated = true;
      } else if (at.compareTo('${theirs[id]?['deleted_at'] ?? ''}') > 0) {
        theirs[id] = entry;
      }
    }
    _stillSignedIn(uid);
    void touch(Json entry) => touched.putIfAbsent('${entry['collection']}', () => {}).add('${entry['key']}');

    final uploads = <Upsert>[], old = <String>[], save = <String, Json>{};
    if (since == null) {
      for (final MapEntry(key: id, value: entry) in _db.store.each(deletedCollection, uid)) {
        final at = '${entry['deleted_at']}';
        if (expired(at)) {
          old.add(id);
        } else if (at.compareTo('${theirs[id]?['deleted_at'] ?? ''}') > 0) {
          uploads.add(_upsert('id', id, uid, entry));
          touch(entry);
          _announceLate |= at.compareTo(_before(nowIso(), _late)) < 0;
        }
      }
    }
    theirs.forEach((id, entry) {
      final ours = _db.store.get(deletedCollection, uid, id);
      if ('${entry['deleted_at']}'.compareTo('${ours?['deleted_at'] ?? ''}') > 0) {
        save[id] = entry;
        touch(entry);
      }
    });
    if (save.isNotEmpty) unawaited(_db.store.putAll(deletedCollection, uid, save));
    if (old.isNotEmpty) unawaited(_db.store.remove(deletedCollection, uid, old));
    await _upload(remote, deletedCollection, uploads);
    if (outdated) {
      await remote.deleteMany(deletedCollection, {
        'user_id': uid,
        'deleted_at': {r'$lt': _before(nowIso(), keepDeletions)},
      });
    }
    return touched;
  }

  Future<void> _syncSettings(Remote remote, String uid, Json? account) async {
    final theirs = '${account?[settingsStamp] ?? ''}', ours = '${_db.setting(settingsStamp) ?? ''}';
    final values = account?['settings'];
    if (values is Map && theirs.compareTo(ours) >= 0) {
      var changed = false;
      for (final key in syncedSettings) {
        if (values.containsKey(key) && !_same(values[key], _db.setting(key)) && !_phoneOnly(key)) {
          await _db.store.setSetting(key, values[key]);
          changed = true;
        }
      }
      if (theirs != ours) await _db.store.setSetting(settingsStamp, theirs);
      if (changed) _db.changed();
      return;
    }
    final mine = {
      for (final key in syncedSettings)
        if (_db.setting(key) != null && !_phoneOnly(key)) 'settings.$key': _db.setting(key),
    };
    if (mine.isNotEmpty) {
      await remote.update(accountsCollection, {'user_id': uid}, {...mine, settingsStamp: ours});
      await _announce(remote, uid, account);
    }
  }

  static bool _same(Object? a, Object? b) => const DeepCollectionEquality().equals(a, b);

  bool _phoneOnly(String key) => key == 'theme' && _db.setting(key) == systemTheme;

  void Function(Json state)? onWorkMode;

  Json? get _workMode {
    final state = _db.setting(_workModeKey) as Json?;
    return state?['user_id'] == _db.userId ? state : null;
  }

  Future<void> shareWorkMode(Json state) async {
    final known = '${_workMode?['changed_at'] ?? ''}';
    if (_db.userId == null || '${state['changed_at']}'.compareTo(known) <= 0) return;
    await _db.store.setSetting(_workModeKey, {...state, 'user_id': _db.uid});
    if (_active) await _run((remote) async => _syncWorkMode(remote, _db.uid, await _account(remote, _db.uid)));
  }

  Future<void> _syncWorkMode(Remote remote, String uid, Json? account) async {
    final theirs = account?['work_mode'] as Json?;
    final ours = _workMode;
    final order = '${theirs?['changed_at'] ?? ''}'.compareTo('${ours?['changed_at'] ?? ''}');
    if (order > 0) {
      await _db.store.setSetting(_workModeKey, {...theirs!, 'user_id': uid});
      onWorkMode?.call(theirs);
    } else if (order < 0) {
      await remote.update(
        accountsCollection,
        {'user_id': uid},
        {
          'work_mode': {...ours!}..remove('user_id'),
        },
      );
      await _announce(remote, uid, account);
    }
  }

  @override
  void dispose() {
    _session++;
    _uri = null;
    _dropConnection();
    _sendTimer?.cancel();
    _checkTimer?.cancel();
    super.dispose();
  }
}

class _Outcome {
  bool changed = false;
}
