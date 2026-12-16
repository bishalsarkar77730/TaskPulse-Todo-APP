/// The same cryptography as the desktop software (see soft/SYNC.md), so
/// accounts and vaults work on both.
library;

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

const accountIterations = 600000;
const vaultIterations = 480000;
const _accountPrefix = r'pbkdf2_sha256$';
const vaultVerificationText = 'VAULT_VERIFIED';

final _random = Random.secure();

Uint8List randomBytes(int length) =>
    Uint8List.fromList(List.generate(length, (_) => _random.nextInt(256)));

Uint8List sha256(List<int> data) => SHA256Digest().process(Uint8List.fromList(data));

String toHex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List fromHex(String hex) => Uint8List.fromList(
    [for (var i = 0; i + 1 < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);

/// Compares without revealing where the difference is.
bool sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

// ── PBKDF2 ───────────────────────────────────────────────────────────────

/// PBKDF2-HMAC-SHA256 with a 32 byte result, off the UI thread: half a
/// million rounds take a moment on a phone.
Future<Uint8List> pbkdf2(String password, List<int> salt, int iterations) =>
    Isolate.run(() => pbkdf2Sync(password, salt, iterations));

/// Works on raw SHA-256 states. The general-purpose libraries allocate on
/// every round, which makes this many rounds several times slower.
Uint8List pbkdf2Sync(String password, List<int> salt, int iterations) {
  var key = utf8.encode(password);
  if (key.length > 64) key = sha256(key);
  Uint32List padded(int pad) {
    final block = Uint8List(64)..setAll(0, key);
    for (var i = 0; i < 64; i++) {
      block[i] ^= pad;
    }
    return _words(block);
  }

  final w = Uint32List(64);
  final inner = Uint32List.fromList(_initial), outer = Uint32List.fromList(_initial);
  _compress(inner, padded(0x36), w);
  _compress(outer, padded(0x5c), w);

  // First round: HMAC(password, salt + block number 1), any salt length.
  final mac = HMac(SHA256Digest(), 64)..init(KeyParameter(Uint8List.fromList(key)));
  final first = mac.process(Uint8List.fromList([...salt, 0, 0, 0, 1]));
  // Later rounds hash exactly 32 bytes after the 64 byte key block.
  final block = Uint32List(16)
    ..setAll(0, _words(first))
    ..[8] = 0x80000000
    ..[15] = (64 + 32) * 8;
  final result = Uint32List.fromList(_words(first));
  final state = Uint32List(8);
  for (var round = 1; round < iterations; round++) {
    state.setAll(0, inner);
    _compress(state, block, w);
    block.setAll(0, state);
    state.setAll(0, outer);
    _compress(state, block, w);
    block.setAll(0, state);
    for (var i = 0; i < 8; i++) {
      result[i] ^= state[i];
    }
  }
  final bytes = ByteData(32);
  for (var i = 0; i < 8; i++) {
    bytes.setUint32(i * 4, result[i]);
  }
  return bytes.buffer.asUint8List();
}

Uint32List _words(Uint8List bytes) {
  final view = ByteData.sublistView(bytes);
  return Uint32List.fromList([for (var i = 0; i < bytes.length; i += 4) view.getUint32(i)]);
}

const _initial = [
  0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19, //
];
final _k = Uint32List.fromList(const [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, //
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, //
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da, //
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, //
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, //
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, //
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3, //
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2, //
]);

void _compress(Uint32List state, Uint32List block, Uint32List w) {
  const mask = 0xffffffff;
  for (var i = 0; i < 16; i++) {
    w[i] = block[i];
  }
  for (var i = 16; i < 64; i++) {
    final x = w[i - 15], y = w[i - 2];
    final s0 = ((x >>> 7) | (x << 25)) ^ ((x >>> 18) | (x << 14)) ^ (x >>> 3);
    final s1 = ((y >>> 17) | (y << 15)) ^ ((y >>> 19) | (y << 13)) ^ (y >>> 10);
    w[i] = w[i - 16] + (s0 & mask) + w[i - 7] + (s1 & mask);
  }
  var a = state[0], b = state[1], c = state[2], d = state[3];
  var e = state[4], f = state[5], g = state[6], h = state[7];
  for (var i = 0; i < 64; i++) {
    final s1 = (((e >>> 6) | (e << 26)) ^ ((e >>> 11) | (e << 21)) ^ ((e >>> 25) | (e << 7))) & mask;
    final t1 = h + s1 + ((e & f) ^ (~e & mask & g)) + _k[i] + w[i];
    final s0 = (((a >>> 2) | (a << 30)) ^ ((a >>> 13) | (a << 19)) ^ ((a >>> 22) | (a << 10))) & mask;
    final t2 = s0 + ((a & b) ^ (a & c) ^ (b & c));
    h = g;
    g = f;
    f = e;
    e = (d + t1) & mask;
    d = c;
    c = b;
    b = a;
    a = (t1 + t2) & mask;
  }
  state[0] += a;
  state[1] += b;
  state[2] += c;
  state[3] += d;
  state[4] += e;
  state[5] += f;
  state[6] += g;
  state[7] += h;
}

// ── account passwords ────────────────────────────────────────────────────

Future<String> hashPassword(String password, {int iterations = accountIterations}) async {
  final salt = randomBytes(16);
  final digest = await pbkdf2(password, salt, iterations);
  return '$_accountPrefix$iterations\$${toHex(salt)}\$${toHex(digest)}';
}

Future<bool> verifyPassword(String password, Object? stored) async {
  if (stored is! String || stored.isEmpty) return false;
  if (!stored.startsWith(_accountPrefix)) {
    final legacy = sha256(utf8.encode(password));
    return sameBytes(utf8.encode(toHex(legacy)), utf8.encode(stored));
  }
  final parts = stored.split(r'$');
  final iterations = parts.length == 4 ? int.tryParse(parts[1]) : null;
  if (iterations == null || iterations < 1) return false;
  try {
    return sameBytes(await pbkdf2(password, fromHex(parts[2]), iterations), fromHex(parts[3]));
  } on FormatException {
    return false;
  }
}

bool isCurrentHash(Object? stored) => stored is String && stored.startsWith(_accountPrefix);

// ── Fernet ───────────────────────────────────────────────────────────────

class WrongKeyException implements Exception {
  const WrongKeyException();
}

/// Fernet tokens (AES-128-CBC + HMAC-SHA256), compatible with Python's
/// `cryptography.fernet`.
class Fernet {
  Fernet(List<int> key)
      : assert(key.length == 32),
        _signing = Uint8List.fromList(key.sublist(0, 16)),
        _encryption = Uint8List.fromList(key.sublist(16));

  /// The key derived from a vault's master password.
  static Future<Fernet> fromMaster(String master, List<int> salt) async =>
      Fernet(await pbkdf2(master, salt, vaultIterations));

  final Uint8List _signing, _encryption;

  Uint8List _mac(Uint8List data) =>
      (HMac(SHA256Digest(), 64)..init(KeyParameter(_signing))).process(data);

  Uint8List _aes(bool encrypt, Uint8List iv, Uint8List data) =>
      (PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
            ..init(encrypt, PaddedBlockCipherParameters(
                ParametersWithIV(KeyParameter(_encryption), iv), null)))
          .process(data);

  String encrypt(String plain) {
    final iv = randomBytes(16);
    final time = ByteData(8)..setUint64(0, DateTime.now().millisecondsSinceEpoch ~/ 1000);
    final body = Uint8List.fromList([
      0x80, ...time.buffer.asUint8List(), ...iv, //
      ..._aes(true, iv, Uint8List.fromList(utf8.encode(plain))),
    ]);
    return base64Url.encode([...body, ..._mac(body)]);
  }

  /// Throws [WrongKeyException] if the token wasn't made with this key.
  String decrypt(String token) {
    try {
      final raw = base64Url.decode(base64Url.normalize(token));
      if (raw.length < 73 || raw[0] != 0x80) throw const WrongKeyException();
      final body = Uint8List.sublistView(raw, 0, raw.length - 32);
      if (!sameBytes(_mac(body), raw.sublist(raw.length - 32))) throw const WrongKeyException();
      return utf8.decode(_aes(false, Uint8List.sublistView(body, 9, 25), Uint8List.sublistView(body, 25)));
    } on WrongKeyException {
      rethrow;
    } catch (_) {
      throw const WrongKeyException();
    }
  }
}
