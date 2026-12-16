/// The password vault: master password, encryption, entries.
///
/// * `db.vault`: `{"key": "vault", "salt": <base64>, "verification": <Fernet token>}`
/// * `db.passwords`: `{"id", "service", "url", "username", "password": <Fernet
///   token>, "notes", "created_at", "updated_at"}`
///
/// Only the password is encrypted. The key is in memory only while the vault
/// is unlocked. Decrypted passwords are handed to the caller and never kept,
/// and nothing here may be logged.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../core/crypto.dart';
import '../models/database.dart';
import '../services/privacy.dart';
import '../models/merge.dart';
import '../models/sync.dart';

const minMasterLength = 8;
const _symbols = r'!@#$%^&*';

/// Why [password] is no good as a new master password, or null.
String? masterPasswordProblem(String password, [String? repeated]) {
  if (password.isEmpty) return 'Enter a password.';
  if (password.runes.length < minMasterLength) return 'Use at least $minMasterLength characters.';
  if (RegExp(r'^(\p{Nd}+|\p{L}+)$', unicode: true).hasMatch(password)) return 'Mix letters with numbers or symbols.';
  if (repeated != null && password != repeated) return 'The passwords do not match.';
  return null;
}

/// Something went wrong that the user can be told about.
class VaultException implements Exception {
  const VaultException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A page asked for something while the vault was, or just got, locked.
class VaultLocked extends VaultException {
  const VaultLocked() : super('The vault is locked.');
}

class VaultController extends ChangeNotifier {
  VaultController(
    this.db, {
    this.deriveKey = Fernet.fromMaster,
    this.autoLockAfter = const Duration(minutes: 5),
    this.clearClipboardAfter = const Duration(seconds: 30),
  }) {
    db.addListener(_check);
  }

  final AppDatabase db;
  final Duration autoLockAfter, clearClipboardAfter;

  /// Replaced in tests: the real one is slow on purpose.
  final Future<Fernet> Function(String master, List<int> salt) deriveKey;

  Fernet? _key;
  String? _user, _salt; // what the key belongs to
  var _attempt = 0; // grows when locking: an unlock under way then gives up
  Timer? _idle;

  // ── state ────────────────────────────────────────────────────────────

  Json? get _config => db.userId == null ? null : db.vault.get('vault');

  bool get isInitialised {
    final config = _config;
    return '${config?['salt'] ?? ''}'.isNotEmpty && '${config?['verification'] ?? ''}'.isNotEmpty;
  }

  bool get isUnlocked => _key != null && _user == db.userId && _salt == _config?['salt'];

  /// Why a vault can't be created right now, or null. Two vaults can never be
  /// combined, so first make sure the user's database doesn't have one.
  String? get createProblem => switch (db.sync.state) {
        SyncState.none || SyncState.synced => null,
        SyncState.off => 'Turn on sync first, so TaskPulse can check whether you already have a vault in your database.',
        _ => 'TaskPulse has to reach your database first, to check whether you already have a vault there.',
      };

  void lock() {
    _attempt++;
    _idle?.cancel();
    if (_key == null) return;
    _key = null;
    _user = _salt = null;
    notifyListeners();
  }

  /// Somebody is using the vault: puts off locking it.
  void touch() {
    if (_key == null) return;
    _idle?.cancel();
    _idle = Timer(autoLockAfter, lock);
  }

  /// Another account, or another vault came in through sync.
  void _check() {
    if (_key != null && !isUnlocked) lock();
  }

  Fernet _requireKey() {
    _check();
    final key = _key;
    if (key == null) throw const VaultLocked();
    touch();
    return key;
  }

  // ── master password ──────────────────────────────────────────────────

  /// Creates the vault and leaves it unlocked.
  Future<void> createMaster(String password) async {
    if (isInitialised) throw const VaultException('There is already a vault for this account.');
    final problem = masterPasswordProblem(password) ?? createProblem;
    if (problem != null) throw VaultException(problem);
    final salt = randomBytes(16), attempt = ++_attempt, user = db.userId;
    final key = await deriveKey(password, salt);
    if (attempt != _attempt || db.userId != user) throw const VaultLocked();
    if (isInitialised) {
      throw const VaultException('A vault from another device just arrived. Unlock it with its master password.');
    }
    final record = {
      ...?_config,
      'key': 'vault',
      'salt': base64.encode(salt),
      'verification': key.encrypt(vaultVerificationText),
    };
    _open(key, '${record['salt']}'); // first, so the vault is never seen as locked in between
    await db.vault.save(record);
  }

  /// Whether [password] was right. Throws [VaultLocked] if the vault was
  /// locked, or replaced, while checking.
  Future<bool> unlock(String password) async {
    final config = _config;
    if (password.isEmpty || !isInitialised) return false;
    final attempt = ++_attempt, user = db.userId;
    final Fernet key;
    try {
      key = await deriveKey(password, base64.decode('${config!['salt']}'));
      if (key.decrypt('${config['verification']}') != vaultVerificationText) return false;
    } on WrongKeyException {
      return false;
    } on FormatException {
      return false; // a damaged record
    }
    if (attempt != _attempt || db.userId != user || _config?['salt'] != config['salt']) throw const VaultLocked();
    _open(key, '${config['salt']}');
    await _scrubPlaintext();
    return true;
  }

  void _open(Fernet key, String salt) {
    _key = key;
    _user = db.userId;
    _salt = salt;
    touch();
    notifyListeners();
  }

  /// The first desktop version could leave an unencrypted copy of a password.
  Future<void> _scrubPlaintext() async {
    for (final entry in db.passwords.all()) {
      if ('${entry['_plain'] ?? ''}'.isNotEmpty) await db.passwords.save(entry..['_plain'] = null);
    }
  }

  // ── entries ──────────────────────────────────────────────────────────

  static Json _public(Json record) => {
        for (final field in const ['id', 'service', 'url', 'username', 'notes', 'created_at', 'updated_at'])
          field: '${record[field] ?? ''}'
      };

  int get count => db.passwords.all().length;

  /// Everything but the passwords, sorted by service.
  List<Json> entries([String query = '']) {
    if (!isUnlocked) return const [];
    final words = query.trim().toLowerCase();
    String order(Json e) => '${e['service']}\u0000${e['username']}'.toLowerCase();
    return [
      for (final record in db.passwords.all().map(_public))
        if (['service', 'username', 'url'].any((f) => '${record[f]}'.toLowerCase().contains(words))) record
    ]..sort((a, b) => order(a).compareTo(order(b)));
  }

  Json? entry(String id) {
    final record = isUnlocked ? db.passwords.get(id) : null;
    return record == null ? null : _public(record);
  }

  /// The password itself. Show it briefly and forget it.
  String reveal(String id) {
    final key = _requireKey();
    final record = db.passwords.get(id);
    if (record == null) throw const VaultException('This entry was deleted.');
    try {
      return key.decrypt('${record['password'] ?? ''}');
    } on WrongKeyException {
      throw const VaultException('This password can\'t be decrypted with your master password.');
    }
  }

  static void _validate(String service, String username) {
    if (service.trim().isEmpty) throw const VaultException('Enter a service name.');
    if (username.trim().isEmpty) throw const VaultException('Enter a username or email.');
  }

  Future<String> addEntry(
      {required String service, required String username, required String password, String url = '', String notes = ''}) async {
    final key = _requireKey();
    _validate(service, username);
    if (password.isEmpty) throw const VaultException('Enter a password, or generate one.');
    final record = await db.passwords.save({
      'service': service.trim(),
      'url': url.trim(),
      'username': username.trim(),
      'password': key.encrypt(password),
      'notes': notes.trim(),
      'created_at': nowIso(),
    });
    return '${record['id']}';
  }

  /// Changes the given fields; null leaves a field as it is.
  Future<void> updateEntry(String id,
      {String? service, String? username, String? password, String? url, String? notes}) async {
    final key = _requireKey();
    final record = db.passwords.get(id);
    if (record == null) throw const VaultException('This entry was deleted.');
    _validate(service ?? '${record['service'] ?? ''}', username ?? '${record['username'] ?? ''}');
    if (password != null && password.isEmpty) throw const VaultException('Enter a password, or generate one.');
    await db.passwords.save({
      ...record,
      'service': ?service?.trim(),
      'username': ?username?.trim(),
      'url': ?url?.trim(),
      'notes': ?notes?.trim(),
      if (password != null) 'password': key.encrypt(password),
      if (record.containsKey('_plain')) '_plain': null,
    });
  }

  /// Moves the entry, still encrypted, to Recently deleted.
  Future<void> deleteEntry(String id) async {
    _requireKey();
    await db.passwords.delete(id);
  }

  /// Undoes [deleteEntry].
  Future<void> restoreEntry(String id) async {
    for (final item in db.trash.all()) {
      if (item['type'] == 'password' && (item['payload'] as Map?)?['id'] == id) {
        await db.trash.restore('${item['id']}');
        return;
      }
    }
  }

  /// A random password with small and capital letters, digits and symbols.
  static String generatePassword({int length = 18, bool symbols = true}) {
    final random = Random.secure();
    const letters = 'abcdefghijklmnopqrstuvwxyz', digits = '0123456789';
    final groups = [letters, letters.toUpperCase(), digits, if (symbols) _symbols];
    final alphabet = groups.join();
    while (true) {
      final password = [for (var i = 0; i < max(8, length); i++) alphabet[random.nextInt(alphabet.length)]].join();
      if (groups.every((g) => g.split('').any(password.contains))) return password;
    }
  }

  // ── clipboard ────────────────────────────────────────────────────────

  Timer? _clipboardTimer;
  AppLifecycleListener? _lifecycle;
  Uint8List? _copied; // a hash is enough to recognise it

  Future<void> copyPassword(String id) async {
    final password = reveal(id);
    await copySecret(password);
    _copied = sha256(utf8.encode(password));
    _clipboardTimer?.cancel();
    _clipboardTimer = Timer(clearClipboardAfter, _clearClipboard);
  }

  Future<void> copyUsername(String id) async {
    touch();
    await Clipboard.setData(ClipboardData(text: '${entry(id)?['username'] ?? ''}'));
  }

  /// Empties the clipboard unless something else was copied since.
  Future<void> _clearClipboard() async {
    final copied = _copied;
    if (copied == null) return;
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (copied != _copied) return; // another password was copied meanwhile
    if (text == null || text.isEmpty) {
      // Apps in the background can't see the clipboard: look again on return.
      _lifecycle ??= AppLifecycleListener(onResume: _clearClipboard);
      return;
    }
    _copied = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    if (sameBytes(sha256(utf8.encode(text)), copied)) await Clipboard.setData(const ClipboardData(text: ''));
  }

  @override
  void dispose() {
    db.removeListener(_check);
    _idle?.cancel();
    _clipboardTimer?.cancel();
    _lifecycle?.dispose();
    _attempt++;
    _key = null;
    super.dispose();
  }
}
