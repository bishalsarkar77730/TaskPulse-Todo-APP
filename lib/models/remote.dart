/// The user's own MongoDB database, behind the few operations sync needs.
library;

import 'package:mongo_dart/mongo_dart.dart' show Db;

import 'merge.dart';

const databaseName = 'todo_app';

/// One "update if present, insert if not".
typedef Upsert = ({Json where, Json set});

abstract interface class Remote {
  Future<List<Json>> find(String collection, Json where);
  Future<void> upsertAll(String collection, List<Upsert> items);

  /// Changes one existing document; does nothing if there is none.
  Future<void> update(String collection, Json where, Json set);
  Future<void> deleteMany(String collection, Json where);
  Future<void> close();
}

typedef OpenRemote = Future<Remote> Function(String uri);

class RemoteException implements Exception {
  const RemoteException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// [uri] pointed at TaskPulse's database. The path normally also decides where
/// the user is checked, so that is kept in `authSource`.
String withDatabase(String uri) {
  // By hand: Dart's Uri can't represent an address with several hosts.
  final match = RegExp(r'^(mongodb(?:\+srv)?://[^/?]+)(?:/([^?]*))?(?:\?(.*))?$').firstMatch(uri.trim());
  if (match == null) throw const RemoteException('That isn\'t a MongoDB connection string.');
  final path = match[2] ?? '', query = match[3] ?? '';
  final options = [
    if (query.isNotEmpty) query,
    if (match[1]!.contains('@') && !query.contains('authSource=')) 'authSource=${path.isEmpty ? 'admin' : path}',
  ];
  return '${match[1]}/$databaseName${options.isEmpty ? '' : '?${options.join('&')}'}';
}

class MongoRemote implements Remote {
  MongoRemote._(this._db);

  static const _timeout = Duration(seconds: 20);
  final Db _db;

  static Future<Remote> open(String uri) async {
    final db = await Db.create(withDatabase(uri)).timeout(_timeout);
    try {
      await db.open().timeout(_timeout);
    } catch (_) {
      await _quietly(db.close);
      rethrow;
    }
    return MongoRemote._(db);
  }

  static Future<void> _quietly(Future<dynamic> Function() action) async {
    try {
      await action().timeout(const Duration(seconds: 3));
    } catch (_) {
      // the connection is being thrown away anyway
    }
  }

  @override
  Future<List<Json>> find(String collection, Json where) async {
    final docs = await _db.collection(collection).find(where).toList().timeout(_timeout);
    return [for (final d in docs) plain(d) as Json];
  }

  @override
  Future<void> upsertAll(String collection, List<Upsert> items) async {
    for (var i = 0; i < items.length; i += 200) {
      final result = await _db.collection(collection).bulkWrite([
        for (final item in items.skip(i).take(200))
          {
            'updateOne': <String, Object>{
              'filter': item.where,
              'update': <String, Object>{r'$set': item.set},
              'upsert': true,
            }
          }
      ], ordered: false).timeout(_timeout);
      if (!result.isSuccess) throw RemoteException('The database refused some changes to $collection.');
    }
  }

  @override
  Future<void> update(String collection, Json where, Json set) async {
    final result = await _db.collection(collection).updateOne(where, {r'$set': set}).timeout(_timeout);
    if (result.hasWriteErrors) throw RemoteException('The database refused a change to $collection.');
  }

  @override
  Future<void> deleteMany(String collection, Json where) async {
    final result = await _db.collection(collection).deleteMany(where).timeout(_timeout);
    if (result.hasWriteErrors) throw RemoteException('The database refused a deletion in $collection.');
  }

  @override
  Future<void> close() => _quietly(_db.close);
}
