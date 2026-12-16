/// Accounts on this phone and the signed-in session. The same account works on
/// the desktop software through the user's own database (soft/SYNC.md).
library;

import '../core/crypto.dart';
import 'database.dart';
import 'merge.dart';
import 'remote.dart';
import 'repository.dart';
import 'sync.dart';

/// Something the user can act on; [message] is shown as is.
class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AuthService {
  AuthService(this._db, this._open);

  static const minPassword = 8;
  static const _accounts = 'accounts', _current = 'signed_in_user';
  static const _shared = ['user_id', 'name', 'email', 'created_at', 'updated_at', 'pwd_hash'];
  static const _maxFailures = 5, _window = Duration(minutes: 5);

  final AppDatabase _db;
  final OpenRemote _open;
  final _failures = <String, List<DateTime>>{};

  // ── accounts ─────────────────────────────────────────────────────────

  Map<String, Json> get _all => {
        for (final e in (_db.setting(_accounts) as Map? ?? const {}).entries) '${e.key}': Json.from(e.value as Map)
      };

  /// The signed-in account, or null.
  Json? get account => _db.userId == null ? null : _all[_db.userId];
  String get name => '${account?['name'] ?? ''}';
  String get email => '${account?['email'] ?? ''}';

  /// Whether anybody has used the app on this phone before.
  bool get hasAccounts => _all.isNotEmpty;

  Json? _find(String email) => _all.values.where((a) => a['email'] == email).firstOrNull;

  Future<void> _save(Json account) async {
    await _db.store.setSetting(_accounts, {..._all, '${account['user_id']}': account});
    _db.changed();
  }

  // ── session ──────────────────────────────────────────────────────────

  /// Continues the last session. False if somebody has to sign in.
  bool resume() {
    final account = _all[_db.setting(_current)];
    if (account == null) return false;
    _start(account);
    return true;
  }

  void _start(Json account) {
    _db.userId = '${account['user_id']}';
    _db.store.setSetting(_current, _db.userId);
    _db.sync.configure(account['mongodb_uri'] as String?, enabled: account['sync_enabled'] != false);
    _db.sync.resume();
    _db.changed();
  }

  Future<void> signOut() async {
    await _db.sync.pause();
    _db.sync.configure(null);
    _db.userId = null;
    await _db.store.setSetting(_current, null);
    _db.changed();
  }

  void _checkLimit(String key) {
    final recent = (_failures[key] ?? []).where((t) => DateTime.now().difference(t) < _window).toList();
    _failures[key] = recent;
    if (recent.length >= _maxFailures) {
      final wait = _window - DateTime.now().difference(recent.first);
      throw AuthException('Too many attempts. Try again in ${wait.inSeconds + 1} seconds.');
    }
  }

  Future<void> _checkPassword(String key, String password, Object? hash) async {
    if (!await verifyPassword(password, hash)) {
      _failures.putIfAbsent(key, () => []).add(DateTime.now());
      throw const AuthException('That password isn\'t right.');
    }
    _failures.remove(key);
  }

  Future<void> register(String name, String email, String password) async {
    email = email.trim().toLowerCase();
    if (_find(email) != null) {
      throw const AuthException('That email already has an account on this phone. Sign in instead.');
    }
    final hash = await hashPassword(password), now = nowIso();
    final account = <String, dynamic>{
      'user_id': newId(),
      'name': name.trim(),
      'email': email,
      'created_at': now,
      'updated_at': now,
      'pwd_hash': hash,
    };
    await _save(account);
    _start(account);
  }

  Future<void> signIn(String email, String password) async {
    email = email.trim().toLowerCase();
    _checkLimit(email);
    final account = _find(email);
    if (account == null) throw const AuthException('No account on this phone uses that email.');
    await _checkPassword(email, password, account['pwd_hash']);
    if (!isCurrentHash(account['pwd_hash'])) {
      account.addAll({'pwd_hash': await hashPassword(password), 'updated_at': nowIso()});
      await _save(account);
    }
    _start(account);
  }

  /// Signs in to an account made on the computer (or a lost phone), using the
  /// database it syncs to.
  Future<void> signInFromDatabase(String uri, String email, String password) async {
    email = email.trim().toLowerCase();
    _checkLimit(email);
    final remote = await _connect(uri);
    final Json? found;
    try {
      found = (await remote.find(accountsCollection, {'email': email})).firstOrNull;
    } catch (_) {
      throw const AuthException('Connected, but couldn\'t read from that database.');
    } finally {
      await remote.close();
    }
    if (found == null || found['user_id'] == null) {
      throw const AuthException('That database has no TaskPulse account with this email.');
    }
    await _checkPassword(email, password, found['pwd_hash']);
    final local = _find(email);
    if (local != null && local['user_id'] != found['user_id']) {
      throw const AuthException('This phone already has its own account with that email. Sign in to it, then '
          'connect the database in Settings to combine them.');
    }
    final account = {...?local, ..._sharedPart(found), 'mongodb_uri': uri.trim(), 'sync_enabled': true};
    await _save(account);
    _start(account);
  }

  Future<Remote> _connect(String uri) async {
    try {
      return await _open(uri);
    } on RemoteException catch (e) {
      throw AuthException(e.message);
    } catch (_) {
      throw const AuthException('Couldn\'t connect to that database. Check the connection string and your internet. '
          'In MongoDB Atlas, also check that Network Access allows your phone.');
    }
  }

  // ── changes ──────────────────────────────────────────────────────────

  Future<void> updateProfile({String? name, String? email, String? password}) async {
    final hash = password == null ? null : await hashPassword(password);
    final account = this.account!;
    if (email != null) {
      email = email.trim().toLowerCase();
      final other = _find(email);
      if (other != null && other['user_id'] != account['user_id']) {
        throw const AuthException('Another account on this phone uses that email.');
      }
      account['email'] = email;
    }
    if (name != null) account['name'] = name.trim();
    if (hash != null) account['pwd_hash'] = hash;
    account['updated_at'] = nowIso();
    await _save(account);
    _db.sync.requestFullSync();
  }

  Future<void> setSyncEnabled(bool enabled) async {
    final account = this.account!..['sync_enabled'] = enabled;
    await _save(account);
    _start(account);
  }

  /// Keeps the data on this phone and stops syncing.
  Future<void> disconnectDatabase() async {
    final account = this.account!..remove('mongodb_uri');
    await _save(account);
    _start(account);
  }

  /// Combines this account with [uri] and syncs to it from now on. If the
  /// database has an account with the same email, this phone joins it.
  Future<void> connectDatabase(String uri) async {
    uri = uri.trim();
    final remote = await _connect(uri);
    try {
      if ((await remote.find(accountsCollection, {'user_id': _db.uid})).isEmpty) {
        final same = (await remote.find(accountsCollection, {'email': email})).firstOrNull?['user_id'];
        if (same != null) await _join('$same', remote);
      }
      await _db.sync.syncWith(remote);
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException('The database stopped responding. Nothing was lost; try again.');
    } finally {
      await remote.close();
    }
    final connected = account!..addAll({'mongodb_uri': uri, 'sync_enabled': true});
    await _save(connected);
    _start(connected);
  }

  Future<void> _join(String id, Remote remote) async {
    final theirVault = await remote.find('vault', {'user_id': id});
    final theirPasswords = await remote.find('passwords', {'user_id': id});
    final vault = _db.vault.get('vault');
    if (vault != null && theirVault.isNotEmpty) {
      // A vault opens only with its own master password, so two can't mix.
      if (_db.passwords.all().isEmpty) {
        await _db.store.remove('vault', _db.uid, ['vault']);
      } else if (theirPasswords.isNotEmpty) {
        throw const AuthException('Both this phone and the database have saved passwords with different master '
            'passwords, so they can\'t be combined. Delete the saved passwords on one of them first.');
      } else {
        await _db.vault.save(vault); // newest, so ours is kept
      }
    }
    final account = this.account!, old = _db.uid;
    await _db.store.moveUser(old, id);
    final accounts = _all..remove(old);
    accounts[id] = account..addAll({'user_id': id, 'updated_at': nowIso()});
    await _db.store.setSetting(_accounts, accounts);
    await _db.store.setSetting(_current, id);
    _db.userId = id;
  }

  static Json _sharedPart(Json account) => {
        for (final k in _shared)
          if (account[k] != null) k: account[k]
      };

  /// Same account on both sides; the copy changed last wins.
  Future<void> syncAccount(Remote remote) async {
    final mine = account;
    if (mine == null) return;
    final where = {'user_id': mine['user_id']};
    final theirs = (await remote.find(accountsCollection, where)).firstOrNull;
    if (theirs != null && stamp(theirs).compareTo(stamp(mine)) > 0) {
      await _save({...mine, ..._sharedPart(theirs)});
    } else if (theirs == null || !sameJson(_sharedPart(theirs), _sharedPart(mine))) {
      await remote.upsertAll(accountsCollection, [(where: where, set: _sharedPart(mine))]);
    }
  }

  /// Erases the account and all its data from this phone, and from the user's
  /// database if [everywhere].
  Future<void> deleteAccount(String password, {required bool everywhere}) async {
    final account = this.account!, id = _db.uid;
    _checkLimit('delete:$id');
    await _checkPassword('delete:$id', password, account['pwd_hash']);
    final uri = account['mongodb_uri'] as String?;
    if (everywhere && uri != null) {
      final remote = await _connect(uri);
      _db.sync.configure(null); // or a waiting change could bring records back
      try {
        for (final repo in _db.repositories) {
          await remote.deleteMany(repo.name, {'user_id': id});
        }
        await remote.deleteMany(deletedCollection, {'user_id': id});
        await remote.deleteMany(accountsCollection, {'user_id': id});
      } catch (_) {
        _start(account);
        throw const AuthException('Your database stopped responding part-way. Nothing on this phone was deleted. '
            'Try again to finish.');
      } finally {
        await remote.close();
      }
    }
    _db.sync.configure(null);
    _db.userId = null;
    await _db.store.setSetting(_accounts, _all..remove(id));
    await _db.store.setSetting(_current, null);
    await _db.store.removeUser(id);
    _db.changed();
  }
}
