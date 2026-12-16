import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:path_provider/path_provider.dart';

import '../core/crypto.dart';
import 'merge.dart';

class _DeferredCipher implements HiveCipher {
  _DeferredCipher(this._cipher);
  final HiveCipher _cipher;

  List<Uint8List>? _kept = [];

  @override
  int calculateKeyCrc() => _cipher.calculateKeyCrc();

  @override
  int maxEncryptedSize(Uint8List inp) => _cipher.maxEncryptedSize(inp);

  @override
  int encrypt(Uint8List inp, int inpOff, int inpLength, Uint8List out, int outOff) =>
      _cipher.encrypt(inp, inpOff, inpLength, out, outOff);

  @override
  int decrypt(Uint8List inp, int inpOff, int inpLength, Uint8List out, int outOff) {
    final kept = _kept;
    if (kept == null) return _cipher.decrypt(inp, inpOff, inpLength, out, outOff);
    ByteData.sublistView(out, outOff)
      ..setUint8(0, _intValue)
      ..setFloat64(1, kept.length.toDouble(), Endian.little);
    kept.add(inp.sublist(inpOff, inpOff + inpLength));
    return 9;
  }

  static const _intValue = 1;

  List<Uint8List> takeKept() {
    final kept = _kept!;
    _kept = null;
    return kept;
  }

  Uint8List open(Uint8List secret) {
    final plain = Uint8List(secret.length), length = _cipher.decrypt(secret, 0, secret.length, plain, 0);
    return plain.sublist(5, length);
  }
}

class _Entry {
  _Entry.text(String this._data) : _secret = false, _stays = false;
  _Entry.secret(Uint8List this._data, this._stays) : _secret = true;

  Object _data;
  bool _secret;
  final bool _stays;
  String? _stamp;
  Json? _view;

  static final _decoder = const Utf8Decoder().fuse(const JsonDecoder());

  Object _plain(_DeferredCipher? cipher) {
    if (!_secret) return _data;
    final plain = cipher!.open(_data as Uint8List);
    if (_stays) return plain;
    _secret = false;
    return _data = plain;
  }

  void decrypt(_DeferredCipher? cipher) {
    if (!_stays) _plain(cipher);
  }

  Object? decode(_DeferredCipher? cipher) => switch (_plain(cipher)) {
    final String text => jsonDecode(text),
    final plain => _decoder.convert(plain as Uint8List),
  };

  (String, Json) record(_DeferredCipher? cipher) {
    final record = decode(cipher) as List, value = record[1] as Json;
    _stamp ??= '${value['updated_at'] ?? ''}';
    return (record[0] as String, value);
  }

  String stamp(_DeferredCipher? cipher) => _stamp ?? (record(cipher), _stamp!).$2;
  Json view(_DeferredCipher? cipher) => _view ??= record(cipher).$2;

  bool mentions(_Needle wanted, _DeferredCipher? cipher) => switch (_plain(cipher)) {
    final String text => text.contains(wanted.text),
    final plain => wanted.isIn(plain as Uint8List),
  };
}

class _Needle {
  _Needle(this.text) : _bytes = utf8.encode(text) {
    _skips.fillRange(0, 256, _bytes.length);
    for (var i = 0; i < _bytes.length - 1; i++) {
      _skips[_bytes[i]] = _bytes.length - 1 - i;
    }
  }

  final String text;
  final Uint8List _bytes;
  final _skips = Uint32List(256);

  bool isIn(Uint8List bytes) {
    final last = _bytes.length - 1;
    for (var end = last; end < bytes.length; end += _skips[bytes[end]]) {
      var k = 0;
      while (k <= last && bytes[end - k] == _bytes[last - k]) {
        k++;
      }
      if (k > last) return true;
    }
    return false;
  }
}

class _Shelf {
  final entries = <String, _Entry>{};
  List<String>? _order;

  List<String> get order => _order ??= entries.keys.toList()..sort();

  void put(String slot, _Entry entry) {
    if (!entries.containsKey(slot)) {
      final order = _order;
      if (order != null) order.insert(lowerBound(order, slot), slot);
    }
    entries[slot] = entry;
  }

  void remove(String slot) {
    if (entries.remove(slot) == null) return;
    final order = _order;
    if (order != null) order.removeAt(lowerBound(order, slot));
  }
}

class LocalStore {
  LocalStore._(this._box, this._cipher) {
    final kept = _cipher?.takeKept();
    for (final MapEntry(key: slot as String, :value) in _box.toMap().entries) {
      final stays = _staysSecret(slot);
      _shelfOf(slot).put(
        slot,
        value is int
            ? _Entry.secret(kept![value], stays && kept[value].length > _longRecord)
            : _Entry.text(value as String),
      );
    }
  }

  final _DeferredCipher? _cipher;
  final _shelves = <String, _Shelf>{};

  static const _longRecord = 4096;
  static bool _staysSecret(String slot) => slot.startsWith('notes/') || slot.startsWith('trash/');

  static String _shelfName(String slot) => slot.substring(0, slot.indexOf('/', slot.indexOf('/') + 1));
  _Shelf _shelfOf(String slot) => _shelves.putIfAbsent(_shelfName(slot), _Shelf.new);

  static const _keyName = 'taskpulse_store_key';
  static const _boxName = 'taskpulse';
  static const _settings = 'settings/-/';

  final Box<dynamic> _box;

  static Future<LocalStore> open() async {
    const secure = FlutterSecureStorage(
      iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
    );
    final folder = (await getApplicationSupportDirectory()).path;
    final saved = await secure.read(key: _keyName);
    if (saved != null) return openAt(folder, key: base64.decode(saved));
    final file = File('$folder/$_boxName.hive');
    if (await file.exists()) {
      await file.rename('$folder/$_boxName.${DateTime.now().millisecondsSinceEpoch}.unreadable');
    }
    final key = randomBytes(32);
    await secure.write(key: _keyName, value: base64.encode(key));
    return openAt(folder, key: key);
  }

  static Future<LocalStore> openAt(String folder, {List<int>? key, String name = _boxName}) async {
    final cipher = key == null ? null : _DeferredCipher(HiveAesCipher(key));
    return LocalStore._(await Hive.openBox<dynamic>(name, path: folder, encryptionCipher: cipher), cipher);
  }

  Future<void> close() => _box.close();

  static String _slot(String collection, String userId, String key) {
    final safe = key.length <= 100 && key.codeUnits.every((c) => c > 32 && c < 127);
    return '$collection/$userId/${safe ? key : '#${toHex(sha256(utf8.encode(key)))}'}';
  }

  static String _encode(String key, Json value) => jsonEncode([key, value]);

  _Entry? _find(String slot) => _shelves[_shelfName(slot)]?.entries[slot];

  Json? get(String collection, String userId, String key) => _find(_slot(collection, userId, key))?.record(_cipher).$2;

  Iterable<(String, _Entry)> _entries(String collection, String userId, [String? mentioning]) sync* {
    final shelf = _shelves['$collection/$userId'];
    if (shelf == null) return;
    final wanted = mentioning == null ? null : _Needle(mentioning);
    for (final slot in [...shelf.order]) {
      final entry = shelf.entries[slot];
      if (entry != null && (wanted == null || entry.mentions(wanted, _cipher))) yield (slot, entry);
    }
  }

  Map<String, Json> all(String collection, String userId) => Map.fromEntries(each(collection, userId));

  Iterable<MapEntry<String, Json>> each(String collection, String userId, {String? mentioning}) sync* {
    for (final (_, entry) in _entries(collection, userId, mentioning)) {
      final (key, value) = entry.record(_cipher);
      yield MapEntry(key, value);
    }
  }

  Iterable<Json> views(String collection, String userId, {String? mentioning}) sync* {
    for (final (_, entry) in _entries(collection, userId, mentioning)) {
      yield entry.view(_cipher);
    }
  }

  Iterable<(String, String)> stamps(String collection, String userId) sync* {
    for (final (slot, entry) in _entries(collection, userId)) {
      yield (_keyIn(slot, entry), entry.stamp(_cipher));
    }
  }

  Iterable<void> decrypt(String collection, String userId, {String? viewing}) sync* {
    final wanted = viewing == null ? null : _Needle(viewing);
    for (final (_, entry) in _entries(collection, userId)) {
      entry.decrypt(_cipher);
      if (wanted != null && entry.mentions(wanted, _cipher)) entry.view(_cipher);
      yield null;
    }
  }

  String _keyIn(String slot, _Entry entry) {
    final key = slot.substring(_shelfName(slot).length + 1);
    return key.startsWith('#') ? entry.record(_cipher).$1 : key;
  }

  List<String> keys(String collection, String userId) => [
    for (final (slot, entry) in _entries(collection, userId)) _keyIn(slot, entry),
  ];

  int count(String collection, String userId) => _shelves['$collection/$userId']?.entries.length ?? 0;

  Future<void> put(String collection, String userId, String key, Json value) =>
      putAll(collection, userId, {key: value});

  Future<void> putAll(String collection, String userId, Map<String, Json> values) =>
      _write({for (final e in values.entries) _slot(collection, userId, e.key): _encode(e.key, e.value)});

  Future<void> remove(String collection, String userId, Iterable<String> keys) =>
      _erase([for (final k in keys) _slot(collection, userId, k)]);

  Future<void> _write(Map<String, String> values) async {
    final before = {for (final slot in values.keys) slot: _find(slot)};
    final now = {for (final e in values.entries) e.key: _Entry.text(e.value)};
    now.forEach((slot, entry) => _shelfOf(slot).put(slot, entry));
    try {
      await _box.putAll(values);
    } catch (_) {
      before.forEach((slot, entry) {
        if (_find(slot) != now[slot]) return;
        entry == null ? _shelfOf(slot).remove(slot) : _shelfOf(slot).put(slot, entry);
      });
      rethrow;
    }
  }

  Future<void> _erase(List<String> slots) async {
    final before = {for (final slot in slots) slot: ?_find(slot)};
    for (final slot in slots) {
      _shelves[_shelfName(slot)]?.remove(slot);
    }
    try {
      await _box.deleteAll(slots);
    } catch (_) {
      before.forEach((slot, entry) {
        if (_find(slot) == null) _shelfOf(slot).put(slot, entry);
      });
      rethrow;
    }
  }

  List<String> _slotsOf(String userId) => [
    for (final MapEntry(key: name, value: shelf) in _shelves.entries)
      if (name.split('/')[1] == userId) ...shelf.order,
  ];

  Future<void> removeUser(String userId) async {
    await _erase(_slotsOf(userId));
    await _box.compact();
  }

  Future<void> moveUser(String from, String to) async {
    final slots = _slotsOf(from), moved = <String, String>{};
    for (final slot in slots) {
      final (key, value) = _find(slot)!.record(_cipher);
      moved[_slot(slot.split('/').first, to, key)] = _encode(key, value..['user_id'] = to);
    }
    await _write(moved);
    await _erase(slots);
  }

  dynamic setting(String key) => _find('$_settings$key')?.decode(_cipher);

  Future<void> setSetting(String key, Object? value) =>
      value == null ? _erase(['$_settings$key']) : _write({'$_settings$key': jsonEncode(value)});
}
