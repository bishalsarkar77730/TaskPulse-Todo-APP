/// Local storage: one encrypted box of JSON records.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:path_provider/path_provider.dart';

import '../core/crypto.dart';
import 'merge.dart';

/// Records are kept per collection and user; settings belong to the phone.
/// Everything is in memory, so reads are immediate, and writes are visible to
/// readers at once; the returned futures finish when they are on disk.
class LocalStore {
  LocalStore._(this._box);

  static const _keyName = 'taskpulse_store_key';
  static const _boxName = 'taskpulse';
  static const _settings = 'settings/-/';

  final Box<String> _box;

  /// Opens the app's store. Its key lives in the iOS Keychain / Android
  /// Keystore, so a copy of the file alone is useless.
  static Future<LocalStore> open() async {
    const secure = FlutterSecureStorage(
      iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
    );
    final folder = (await getApplicationSupportDirectory()).path;
    // If this throws (say, the phone was never unlocked since starting), let
    // it: the caller offers to try again. Nothing here may touch the data.
    final saved = await secure.read(key: _keyName);
    if (saved != null) return openAt(folder, key: base64.decode(saved));

    // No key: a new install, or the system dropped it. A file that can't be
    // read any more is moved aside, never deleted.
    final file = File('$folder/$_boxName.hive');
    if (await file.exists()) {
      await file.rename('$folder/$_boxName.${DateTime.now().millisecondsSinceEpoch}.unreadable');
    }
    final key = randomBytes(32);
    await secure.write(key: _keyName, value: base64.encode(key));
    return openAt(folder, key: key);
  }

  static Future<LocalStore> openAt(String folder, {List<int>? key, String name = _boxName}) async {
    return LocalStore._(await Hive.openBox<String>(
      name,
      path: folder,
      encryptionCipher: key == null ? null : HiveAesCipher(key),
    ));
  }

  Future<void> close() => _box.close();

  // Box keys must be short ASCII, but record keys can be anything (an account
  // named in Hindi, say). So the real key is kept in the value: [key, record].
  static String _slot(String collection, String userId, String key) {
    final safe = key.length <= 100 && key.codeUnits.every((c) => c > 32 && c < 127);
    return '$collection/$userId/${safe ? key : '#${toHex(sha256(utf8.encode(key)))}'}';
  }

  static String _encode(String key, Json value) => jsonEncode([key, value]);

  Json? get(String collection, String userId, String key) {
    final raw = _box.get(_slot(collection, userId, key));
    return raw == null ? null : (jsonDecode(raw) as List)[1] as Json;
  }

  /// All records of a user in [collection], by key.
  Map<String, Json> all(String collection, String userId) {
    final prefix = '$collection/$userId/';
    final result = <String, Json>{};
    for (final slot in _box.keys.cast<String>()) {
      if (!slot.startsWith(prefix)) continue;
      final entry = jsonDecode(_box.get(slot)!) as List;
      result[entry[0] as String] = entry[1] as Json;
    }
    return result;
  }

  Future<void> put(String collection, String userId, String key, Json value) =>
      putAll(collection, userId, {key: value});

  Future<void> putAll(String collection, String userId, Map<String, Json> values) => _box.putAll({
        for (final e in values.entries) _slot(collection, userId, e.key): _encode(e.key, e.value),
      });

  Future<void> remove(String collection, String userId, Iterable<String> keys) =>
      _box.deleteAll([for (final k in keys) _slot(collection, userId, k)]);

  List<String> _slotsOf(String userId) => [
        for (final slot in _box.keys.cast<String>())
          if (slot.split('/')[1] == userId) slot
      ];

  /// Erases everything that belongs to [userId].
  Future<void> removeUser(String userId) async {
    await _box.deleteAll(_slotsOf(userId));
    await _box.compact(); // drop the erased data from the file itself
  }

  /// Hands all records of [from] to [to].
  Future<void> moveUser(String from, String to) async {
    final slots = _slotsOf(from), moved = <String, String>{};
    for (final slot in slots) {
      final entry = jsonDecode(_box.get(slot)!) as List;
      moved[_slot(slot.split('/').first, to, entry[0] as String)] =
          _encode(entry[0] as String, (entry[1] as Json)..['user_id'] = to);
    }
    await _box.putAll(moved);
    await _box.deleteAll(slots);
  }

  dynamic setting(String key) {
    final raw = _box.get('$_settings$key');
    return raw == null ? null : jsonDecode(raw);
  }

  Future<void> setSetting(String key, Object? value) =>
      value == null ? _box.delete('$_settings$key') : _box.put('$_settings$key', jsonEncode(value));
}
