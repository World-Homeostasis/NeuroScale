import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/registry.dart';
import 'package:neuroscale/session.dart';
import 'package:neuroscale/store.dart';

void main() {
  test('0.7.0: manualBody 拒绝全空维度，接受有效维度分', () {
    final d =
        jsonDecode(File('assets/demo.scale.json').readAsStringSync()) as Json;
    expect(
      () => manualBody(d, {
        'source': '旧病历',
        'total': null,
        'dimensions': {for (final dim in d['dimensions']) dim: null},
        'answers': <String, dynamic>{},
      }),
      throwsA(isA<FormatException>()),
    );
    final ok = manualBody(d, {
      'source': '旧病历',
      'total': null,
      'dimensions': {'排列': 2, '配对': null},
      'answers': <String, dynamic>{},
    });
    expect(jsonDecode(ok)['result']['dimensions']['排列'], 2);
  });

  test('0.7.0: discardRevisionDraft 仅删除未提交修订草稿并解除原记录锁定', () async {
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    final d =
        jsonDecode(File('assets/demo.scale.json').readAsStringSync()) as Json;
    await db.publish(d);
    await db.patient('P-070', '虚拟');
    final pid =
        (await db.rows('SELECT id FROM patients')).single['id'] as String;
    final id = await db.start(pid, '初诊');
    final s = Session.start(d)..answers.addAll({'q0': 'none', 'q2': 'one'});
    await db.save(id, s, submit: true);

    await expectLater(() => db.discardRevisionDraft(id), throwsStateError);

    final rev = (await db.correct(id, '录入更正'))!;
    await expectLater(() => db.correct(id, '重复修订'), throwsFormatException);

    await db.discardRevisionDraft(rev);
    expect(
      await db.rows('SELECT id FROM assessments WHERE id=?', [rev]),
      isEmpty,
    );

    final rev2 = (await db.correct(id, '重新发起'))!;
    expect(rev2, isNot(equals(rev)));
    expect(
      await db.rows('SELECT id FROM assessments WHERE id=?', [id]),
      hasLength(1),
    );
  });

  test('0.7.0: refreshAll 自动同步失败时不推进 net.last，成功后更新', () async {
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    final bytes = File('test/fixtures/index.json').readAsBytesSync();
    var fail = true;
    final r = Registry(
      db,
      fetch: (_, _) async {
        if (fail) throw const SocketException('offline');
        return bytes;
      },
    );
    await r.load();
    await r.refreshAll(automatic: true);
    expect(r.prefs.containsKey('net.last'), isFalse);

    await r.refreshAll();
    await r.load();
    expect(r.prefs.containsKey('net.last'), isFalse);
    fail = false;
    await r.refreshAll(automatic: true);
    expect(r.prefs.containsKey('net.last'), isTrue);
  });

  test('空源或部分失败不能推迟下次同步，且失败后继续请求其他源', () async {
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    final bytes = File('test/fixtures/index.json').readAsBytesSync();
    final r = Registry(
      db,
      fetch: (url, _) async {
        if (url == official) throw const SocketException('offline');
        return bytes;
      },
    );
    await r.load();
    r.sources.single['enabled'] = false;
    await r.refreshAll();
    expect(r.prefs['net.last'], isNull);
    r.sources.single['enabled'] = true;
    r.sources.add({'url': 'https://example.org/index.json', 'enabled': true});
    await r.refreshAll(automatic: true);
    await r.load();
    expect(r.prefs['net.last'], isNull);
    expect(r.cache(r.sources.last), isNotNull);
  });

  test('0.7.0: registry appVersion 与当前版本一致', () {
    final version = RegExp(
      r'^version:\s*([\d.]+)',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())!;
    expect(appVersion, version.group(1));
  });
}
