import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/remote.dart';
import 'package:taskpulse/models/sync.dart';

import 'support.dart';

const uri = 'mongodb://mine';

void main() {
  late MemoryRemote server;
  final phones = <AppDatabase>[];

  Future<AppDatabase> phone() async {
    final db = await signedInPhone(openRemote: server.open);
    db.sync.configure(uri);
    phones.add(db);
    return db;
  }

  setUp(() => server = MemoryRemote());
  tearDown(() {
    for (final p in phones) {
      p.sync.dispose();
    }
    phones.clear();
  });

  test('changes are sent by themselves', () async {
    final a = await phone(), b = await phone();
    await a.sync.syncNow();
    await a.notes.save({'id': 'n', 'title': 'x'});
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(server.collections['notes'], hasLength(1));
    await b.sync.check();
    expect(b.notes.get('n')?['title'], 'x');
    await b.notes.delete('n');
    await Future<void>.delayed(const Duration(seconds: 1));
    await a.sync.check();
    expect(a.notes.get('n'), isNull);
    expect(server.collections['notes'], isEmpty);
  });

  test('offline changes wait and upload later', () async {
    final a = await phone();
    await a.sync.syncNow();
    server.offline = true;
    await a.notes.save({'id': 'n', 'title': 'offline'});
    await a.goals.save({'id': 'g', 'title': 'goal'});
    await a.goals.delete('g');
    expect(await a.sync.syncNow(), contains('kept on this phone'));
    expect(a.sync.state, SyncState.unreachable);
    expect(a.notes.get('n'), isNotNull);
    server.offline = false;
    await a.sync.check();
    expect(a.sync.state, SyncState.synced);
    expect(server.collections['notes']!.single['title'], 'offline');
    expect(server.collections['goals'] ?? [], isEmpty);
  });

  test('a cut connection is opened again', () async {
    final a = await phone();
    await a.sync.syncNow();
    server.offline = true; // the old connection fails...
    Future<void>.delayed(Duration.zero, () => server.offline = false);
    await a.notes.save({'id': 'n', 'title': 'x'});
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(await a.sync.syncNow(), isNull);
    expect(server.collections['notes'], hasLength(1));
  });

  test('nothing is sent when sync is off or after signing out', () async {
    final a = await phone();
    await a.sync.syncNow();
    a.sync.configure(uri, enabled: false);
    await a.notes.save({'id': 'n', 'title': 'x'});
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(server.collections['notes'] ?? [], isEmpty);
    await a.auth.signOut();
    await a.sync.check();
    expect(a.sync.state, SyncState.none);
  });

  test('settings follow the user', () async {
    final a = await phone(), b = await phone();
    await a.setSetting('currency', 'USD');
    await a.sync.syncNow();
    await b.sync.syncNow();
    expect(b.setting('currency'), 'USD');
    expect(server.collections.toString(), isNot(contains(uri)), reason: 'the address stays on the phone');
  });

  test('following the phone\'s theme stays on the phone', () async {
    final a = await phone(), b = await phone();
    await a.setSetting('theme', 'Dark');
    await a.sync.syncNow();
    await b.sync.syncNow();
    expect(b.setting('theme'), 'Dark');
    await b.setSetting('theme', systemTheme);
    await b.sync.syncNow();
    await a.setSetting('currency', 'EUR');
    await a.sync.syncNow();
    await b.sync.syncNow();
    expect((b.setting('theme'), b.setting('currency')), (systemTheme, 'EUR'));
    expect(a.setting('theme'), 'Dark');
  });

  test('connection strings', () {
    expect(withDatabase('mongodb+srv://u:p@c.x.mongodb.net/?appName=C'),
        'mongodb+srv://u:p@c.x.mongodb.net/todo_app?appName=C&authSource=admin');
    expect(withDatabase(' mongodb://u:p@a:1,b:2/mydb '), 'mongodb://u:p@a:1,b:2/todo_app?authSource=mydb');
    expect(withDatabase('mongodb://h/?authSource=x'), 'mongodb://h/todo_app?authSource=x');
    expect(withDatabase('mongodb://localhost'), 'mongodb://localhost/todo_app');
    expect(() => withDatabase('https://example.com'), throwsA(isA<RemoteException>()));
  });
}
