import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:neuroscale/registry.dart';
import 'package:neuroscale/store.dart';
import 'package:neuroscale/session.dart';

void main() {
  late Store db;
  late Registry r;
  late Json s, a, b;
  int calls = 0;
  String failure = '';
  setUp(() async {
    calls = 0;
    failure = '';
    db = Store(NativeDatabase.memory());
    r = Registry(
      db,
      fetch: (url, limit) async {
        calls++;
        if (failure == 'offline') throw const SocketException('offline');
        final data = File('test/fixtures/${Uri.parse(url).pathSegments.last}')
            .readAsBytesSync();
        if (failure == 'short') return data.sublist(0, 12);
        if (failure == 'bad') data[0] = 0;
        return data;
      },
    );
    await r.load();
    s = r.sources.single;
    await r.refreshAll();
    final list = r.cache(s)!['scales'];
    a = list[0];
    b = list[1];
  });
  tearDown(() async => db.close());
  test('旧版同步偏好不会让加载目录联网，手动刷新仍可用', () async {
    await r.put('net.auto', '1');
    await r.load();
    expect(calls, 1);
    await r.refreshAll();
    expect(calls, 2);
    expect(r.cache(r.sources.single), isNotNull);
  });
  test('preserve cache offline', () async {
    failure = 'offline';
    await r.refreshAll();
    await r.load();
    expect(r.sources.single['status'], contains('失败'));
    expect(r.cache(r.sources.single)!['scales'], hasLength(2));
  });
  test(
    'install, update, retain submitted score, downgrade and remove source',
    () async {
      expect(b['scoring_changed'], true);
      await r.install(s, a);
      final id = r.key(s, a);
      await db.patient('mock', '虚构演示');
      final pid = (await db.rows('select id from patients')).single['id'];
      final record = await db.start(pid, 'demo', scaleId: id);
      final session = Session.start(await db.active(id));
      session.answers.addAll({'q0': 'yes', 'q1': 'yes'});
      await db.save(record, session, submit: true);
      final original = (await db.records()).single['body'];
      expect(jsonDecode(original)['result']['total'], 2);
      await r.install(s, b);
      final updated = Session.start(await db.active(id));
      updated.answers.addAll(session.answers);
      expect(updated.calculate()['total'], 4);
      await r.install(s, a);
      expect((await db.active(id))['version'], 1);
      r.sources.clear();
      await r.save();
      await r.load();
      expect(r.sources, isEmpty);
      expect((await db.active(id))['version'], 1);
      expect((await db.records()).single['body'], original);
    },
  );
  test('same id separate origins', () async {
    await r.install(s, a);
    await r.install({...s, 'url': 'https://second.example/index.json'}, b);
    expect(await db.catalog(), hasLength(2));
  });
  test('reject incompatible withdrawn corrupt and interrupted', () async {
    for (final d in [
      {...a, 'withdrawn': true},
      {...a, 'min_app': '99.0.0'},
      {...a, 'schema_version': 2},
    ]) {
      await expectLater(r.install(s, d), throwsFormatException);
    }
    for (failure in ['bad', 'short']) {
      await expectLater(r.install(s, a), throwsFormatException);
    }
    expect(await db.catalog(), isEmpty);
  });
  test('rollback on activation failure', () async {
    await db.customStatement(
      "CREATE TRIGGER fail BEFORE INSERT ON prefs WHEN NEW.k LIKE 'active.%' BEGIN SELECT RAISE(ABORT,'test'); END",
    );
    await expectLater(r.install(s, a), throwsA(anything));
    expect(await db.catalog(), isEmpty);
  });
  test('preserve user revision during version collision', () async {
    await r.install(s, a);
    final x = await r.preview(s, b);
    x['metadata']['name'] = '私人修订';
    await db.publish(x);
    await db.activate(x['scale_id'], versionId(x));
    await expectLater(r.install(s, b), throwsStateError);
    expect(titleOf(await db.active(x['scale_id'])), '私人修订');
  });
}
