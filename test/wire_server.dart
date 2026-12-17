import 'dart:io';
import 'dart:typed_data';

import 'package:mongo_dart/mongo_dart.dart' show BsonBinary, BsonCodec, BsonLong;
import 'package:taskpulse/models/merge.dart';

import 'support.dart';

class WireServer {
  WireServer._(this._server) {
    _server.listen(_serve);
  }

  static Future<WireServer> start() async => WireServer._(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));

  final ServerSocket _server;
  final data = MemoryRemote();
  final commands = <String>[];
  final _clients = <Socket>{};
  final refused = <String>{};
  var _ids = 0;

  String get uri => 'mongodb://127.0.0.1:${_server.port}';

  Future<void> stop() async {
    dropClients();
    await _server.close();
  }

  void dropClients() {
    for (final c in _clients.toList()) {
      c.destroy();
    }
    _clients.clear();
  }

  void _serve(Socket client) {
    _clients.add(client);
    client.done.ignore();
    var waiting = Uint8List(0);
    client.listen(
      (bytes) async {
        waiting = Uint8List.fromList([...waiting, ...bytes]);
        while (waiting.length >= 16) {
          final size = ByteData.sublistView(waiting).getInt32(0, Endian.little);
          if (waiting.length < size) return;
          final message = waiting.sublist(0, size);
          waiting = waiting.sublist(size);
          client.add(await _answer(message));
        }
      },
      onError: (_) {},
      onDone: () => _clients.remove(client),
    );
  }

  static Json _document(Uint8List bytes, int at, int size) =>
      Json.from(BsonCodec.deserialize(BsonBinary.from(bytes.sublist(at, at + size))));

  Future<List<int>> _answer(Uint8List message) async {
    final view = ByteData.sublistView(message);
    if (view.getInt32(12, Endian.little) != 2013) throw StateError('Unexpected message');
    final command = <String, dynamic>{};
    var at = 20;
    while (at < message.length) {
      final kind = message[at++], size = view.getInt32(at, Endian.little);
      if (kind == 0) {
        command.addAll(_document(message, at, size));
      } else {
        var from = at + 4;
        final name = message.indexOf(0, from), documents = <Json>[];
        final key = String.fromCharCodes(message.sublist(from, name));
        from = name + 1;
        while (from < at + size) {
          final length = view.getInt32(from, Endian.little);
          documents.add(_document(message, from, length));
          from += length;
        }
        command[key] = documents;
      }
      at += size;
    }
    final body = BsonCodec.serialize(await _run(command)).byteList;
    final head = ByteData(21)
      ..setInt32(0, 21 + body.length, Endian.little)
      ..setInt32(4, ++_ids, Endian.little)
      ..setInt32(8, view.getInt32(4, Endian.little), Endian.little)
      ..setInt32(12, 2013, Endian.little);
    return [...head.buffer.asUint8List(), ...body];
  }

  Future<Json> _run(Json command) async {
    final name = command.keys.first, target = '${command[name]}';
    commands.add(name);
    if (refused.contains(name)) return {'ok': 0.0, 'errmsg': 'not allowed', 'code': 13, 'codeName': 'Unauthorized'};
    switch (name) {
      case 'hello':
        return {'isWritablePrimary': true, 'minWireVersion': 0, 'maxWireVersion': 21, 'ok': 1.0};
      case 'find':
        final fields = command['projection'] as Map?;
        final docs = await data.find(
          target,
          Json.from(command['filter'] as Map? ?? const {}),
          fields: fields == null ? null : {for (final e in fields.entries) '${e.key}': e.value as Object},
        );
        return {
          'cursor': {'firstBatch': docs, 'id': BsonLong.fromInt(0).value, 'ns': 'todo_app.$target'},
          'ok': 1.0,
        };
      case 'count':
        return {'n': await data.count(target, Json.from(command['query'] as Map? ?? const {})), 'ok': 1.0};
      case 'update':
        var matched = 0;
        final added = <Json>[];
        for (final (i, u) in (command['updates'] as List).indexed) {
          final where = Json.from(u['q'] as Map), set = Json.from(u['u'][r'$set'] as Map);
          if (await data.update(target, where, set)) {
            matched++;
          } else if (u['upsert'] == true) {
            await data.upsertAll(target, [(where: where, set: set)]);
            added.add({'index': i, '_id': 'new-${_ids++}'});
          }
        }
        return {'n': matched + added.length, 'nModified': matched, if (added.isNotEmpty) 'upserted': added, 'ok': 1.0};
      case 'delete':
        final before = data.collections[target]?.length ?? 0;
        for (final d in command['deletes'] as List) {
          await data.deleteMany(target, Json.from(d['q'] as Map));
        }
        return {'n': before - (data.collections[target]?.length ?? 0), 'ok': 1.0};
      default:
        return {'ok': 1.0};
    }
  }
}
