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

String? masterPasswordProblem(String password, [String? repeated]) {
  if (password.isEmpty) return 'Enter a password.';
  if (password.runes.length < minMasterLength) return 'Use at least $minMasterLength characters.';
  if (RegExp(r'^(\p{Nd}+|\p{L}+)$', unicode: true).hasMatch(password)) return 'Mix letters with numbers or symbols.';
  if (repeated != null && password != repeated) return 'The passwords do not match.';
  return null;
}

class VaultException implements Exception {
  const VaultException(this.message);
  final String message;
  @override
  String toString() => message;
}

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
  final Future<Fernet> Function(String master, List<int> salt) deriveKey;

  Fernet? _key;
  String? _user, _salt;
  var _attempt = 0;
  Timer? _idle;

  Json? get _config => db.userId == null ? null : db.vault.get('vault');

  bool get isInitialised {
    final config = _config;
    return '${config?['salt'] ?? ''}'.isNotEmpty && '${config?['verification'] ?? ''}'.isNotEmpty;
  }

  bool get isUnlocked => _key != null && _user == db.userId && _salt == _config?['salt'];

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

  void touch() {
    if (_key == null) return;
    _idle?.cancel();
    _idle = Timer(autoLockAfter, lock);
  }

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
    _open(key, '${record['salt']}');
    await db.vault.save(record);
  }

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
      return false;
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

  Future<void> _scrubPlaintext() async {
    for (final entry in db.passwords.all()) {
      if ('${entry['_plain'] ?? ''}'.isNotEmpty) await db.passwords.save(entry..['_plain'] = null);
    }
  }

  static Json _public(Json record) => {
    for (final field in const [
      'id',
      'service',
      'url',
      'username',
      'notes',
      'created_at',
      'updated_at',
      'password_changed_at',
    ])
      field: '${record[field] ?? ''}',
  };

  List<Json> entries([String query = '']) {
    if (!isUnlocked) return const [];
    final words = query.trim().toLowerCase();
    String order(Json e) => '${e['service']}\u0000${e['username']}'.toLowerCase();
    return [
      for (final record in db.passwords.all().map(_public))
        if (['service', 'username', 'url'].any((f) => '${record[f]}'.toLowerCase().contains(words))) record,
    ]..sort((a, b) => order(a).compareTo(order(b)));
  }

  Json? entry(String id) {
    final record = isUnlocked ? db.passwords.get(id) : null;
    return record == null ? null : _public(record);
  }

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

  Future<String> addEntry({
    required String service,
    required String username,
    required String password,
    String url = '',
    String notes = '',
  }) async {
    final key = _requireKey();
    _validate(service, username);
    if (password.isEmpty) throw const VaultException('Enter a password, or generate one.');
    final now = nowIso();
    final record = await db.passwords.save({
      'service': service.trim(),
      'url': url.trim(),
      'username': username.trim(),
      'password': key.encrypt(password),
      'notes': notes.trim(),
      'created_at': now,
      'password_changed_at': now,
    });
    return '${record['id']}';
  }

  Future<void> updateEntry(
    String id, {
    String? service,
    String? username,
    String? password,
    String? url,
    String? notes,
  }) async {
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
      if (password != null && _changed(key, record, password)) 'password_changed_at': nowIso(),
      if (record.containsKey('_plain')) '_plain': null,
    });
  }

  static bool _changed(Fernet key, Json record, String password) {
    try {
      return key.decrypt('${record['password'] ?? ''}') != password;
    } on WrongKeyException {
      return true;
    } on FormatException {
      return true;
    }
  }

  Future<void> deleteEntry(String id) async {
    _requireKey();
    await db.passwords.delete(id);
  }

  Future<void> restoreEntry(String id) async {
    for (final item in db.trash.all()) {
      if (item['type'] == 'password' && (item['payload'] as Map?)?['id'] == id) {
        await db.trash.restore('${item['id']}');
        return;
      }
    }
  }

  static String generatePassword({int length = 18}) {
    final random = Random.secure();
    const letters = 'abcdefghijklmnopqrstuvwxyz', digits = '0123456789';
    final groups = [letters, letters.toUpperCase(), digits, _symbols];
    final alphabet = groups.join();
    while (true) {
      final password = [for (var i = 0; i < max(8, length); i++) alphabet[random.nextInt(alphabet.length)]].join();
      if (groups.every((g) => g.split('').any(password.contains))) return password;
    }
  }

  Timer? _clipboardTimer;
  AppLifecycleListener? _lifecycle;
  Uint8List? _copied;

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

  Future<void> _clearClipboard() async {
    final copied = _copied;
    if (copied == null) return;
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (copied != _copied) return;
    if (text == null || text.isEmpty) {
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
