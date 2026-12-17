import 'dart:async';
import 'dart:io';

import 'package:mongo_dart/mongo_dart.dart' show ConnectionException, Db, FindOptions, MongoDartError;

import 'merge.dart';

const databaseName = 'todo_app';
typedef Upsert = ({Json where, Json set});

abstract interface class Remote {
  Future<List<Json>> find(String collection, Json where, {Map<String, Object>? fields});
  Future<int> count(String collection, Json where);
  Future<void> upsertAll(String collection, List<Upsert> items);
  Future<bool> update(String collection, Json where, Json set);
  Future<void> combine(String collection, Json where, Json Function(List<Json> copies) merge);
  Future<void> addIndex(String collection, String name, List<String> fields);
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

typedef SyncProblem = ({bool offline, String message});

const _lostConnection = ['No master connection', 'wrong state', 'DB is not open', 'Invalid Connection manager'];

SyncProblem problemOf(Object error, {required bool connected}) {
  const offline = (
    offline: true,
    message: 'Couldn\'t reach your database. Changes are kept on this phone and sync later.',
  );
  if (error is RemoteException) return (offline: false, message: error.message);
  if (error is IOException || error is TimeoutException || error is ConnectionException) return offline;
  if (error is MongoDartError) {
    if (error.mongoCode == 18 || RegExp('auth', caseSensitive: false).hasMatch(error.message)) {
      return (
        offline: false,
        message:
            'Your database refused the sign-in. Check the user name and password in its connection string. '
            'Changes are kept on this phone.',
      );
    }
    if (_lostConnection.any(error.message.contains)) return offline;
  }
  if (!connected) return offline;
  return (
    offline: false,
    message:
        'Your database is connected, but some changes couldn\'t be synced. '
        'They are kept on this phone and TaskPulse will try again.',
  );
}

String withoutSecrets(Object error) {
  final text = '$error'
      .replaceAll(RegExp(r'//[^/\s]*@'), '//')
      .replaceAll(RegExp(r'[\w-]+(\.[\w-]+)+'), '<address>')
      .replaceAll(RegExp(r'\s+'), ' ');
  return text.length > 200 ? text.substring(0, 200) : text;
}

String withDatabase(String uri) {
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
  static const _page = 1000;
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
    } catch (_) {}
  }

  @override
  Future<List<Json>> find(String collection, Json where, {Map<String, Object>? fields}) async {
    final docs = _db
        .collection(collection)
        .modernFind(
          filter: where,
          projection: fields,
          findOptions: FindOptions(batchSize: _page),
        )
        .timeout(_timeout);
    return [await for (final d in docs) plain(d) as Json];
  }

  @override
  Future<int> count(String collection, Json where) async =>
      (await _db.collection(collection).modernCount(filter: where).timeout(_timeout)).count;

  @override
  Future<void> upsertAll(String collection, List<Upsert> items) async {
    for (var i = 0; i < items.length; i += 200) {
      final result = await _db
          .collection(collection)
          .bulkWrite([
            for (final item in items.skip(i).take(200))
              {
                'updateOne': <String, Object>{
                  'filter': <String, Object>{for (final e in item.where.entries) e.key: e.value as Object},
                  'update': <String, Object>{r'$set': item.set},
                  'upsert': true,
                },
              },
          ], ordered: false)
          .timeout(_timeout);
      if (!result.isSuccess) throw RemoteException('The database refused some changes to $collection.');
    }
  }

  @override
  Future<bool> update(String collection, Json where, Json set) async {
    final result = await _db.collection(collection).updateOne(where, {r'$set': set}).timeout(_timeout);
    if (result.hasWriteErrors) throw RemoteException('The database refused a change to $collection.');
    return result.nMatched > 0;
  }

  @override
  Future<void> combine(String collection, Json where, Json Function(List<Json> copies) merge) async {
    final found = await _db.collection(collection).modernFind(filter: where).toList().timeout(_timeout);
    if (found.length < 2) return;
    found.sort((a, b) => '${a['_id']}'.compareTo('${b['_id']}'));
    await update(collection, {'_id': found.first['_id']}, merge([for (final d in found) plain(d) as Json]));
    await deleteMany(collection, {
      '_id': {
        r'$in': [for (final d in found.skip(1)) d['_id']],
      },
    });
  }

  @override
  Future<void> addIndex(String collection, String name, List<String> fields) => _db
      .collection(collection)
      .createIndex(keys: {for (final f in fields) f: 1}, name: name, background: true)
      .timeout(_timeout);

  @override
  Future<void> deleteMany(String collection, Json where) async {
    final result = await _db.collection(collection).deleteMany(where).timeout(_timeout);
    if (result.hasWriteErrors) throw RemoteException('The database refused a deletion in $collection.');
  }

  @override
  Future<void> close() => _quietly(_db.close);
}
