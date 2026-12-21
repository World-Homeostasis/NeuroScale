import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/exchange.dart';
import 'package:neuroscale/session.dart';
import 'package:neuroscale/store.dart';

Json example(String name) =>
    parseDefinition(File('examples/$name.scale.json').readAsStringSync());
void main() {
  test('任意量表包往返，独立版本，同次就诊，两种评分，长宽表', () async {
    final first = example('gallery-v1'), second = example('sorting-v1');
    final peer = Store(NativeDatabase.memory());
    expect(await peer.publish(parseDefinition(packageText(first))), true);
    final exchanged = packageText(await peer.active('gallery'));
    await peer.close();
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    expect(await db.publish(parseDefinition(exchanged)), true);
    expect(await db.publish(first), false);
    await db.patient('001', 'Demo');
    final patient = (await db.rows('select * from patients')).single['id'];
    final id = await db.start(patient, '初诊', scaleId: 'gallery');
    final s = Session.start(first);
    for (final q in first['items']) {
      s.answers[q['id']] = 'n0';
    }
    expect(s.calculate()['total'], 0);
    for (final q in first['items']) {
      s.answers[q['id']] = 'n4';
    }
    s.notes['s1'] = '=test';
    await db.save(id, s, submit: true);
    final initial = (await db.records()).single;
    await db.publish(example('gallery-v2'));
    await db.publish(parseDefinition(packageText(second)));
    expect((await db.active('gallery'))['version'], 2);
    expect((await db.active('sorting'))['version'], 1);
    final next = await db.start(
      patient,
      '',
      visit: initial['visit'],
      scaleId: 'sorting',
    );
    final t = Session.start(second)
      ..answers.addAll({'a': 'n3', 'b': 'n1', 'c': 'yes'});
    await db.save(next, t, submit: true);
    final records = await db.records();
    expect(records.last['body'], initial['body']);
    expect(records.map((r) => r['version_id']), ['sorting@1', 'gallery@1']);
    final json = jsonDecode(research(records, 2, pid: true))['assessments'];
    expect(json[0]['items'][1]['raw_score'], 1);
    expect(json[0]['items'][1]['score'], 3);
    expect(json[0]['total'], 2.67);
    expect(json[0]['dimensions'], {'准确': 6, '整理': 2});
    expect(json[1]['total'], 48);
    expect(json[1]['pid'], '001');
    expect(json[1].containsKey('name'), false);
    final wide = research(records, 1, pid: true),
        long = research(records, 0, pid: true, note: true);
    expect(wide.split('\r\n').length, 4);
    expect(long.split('\r\n').length, 17);
    expect(wide, contains('gallery@1.s1'));
    expect(wide, contains('sorting@1.s1'));
    expect(long, contains("'=test"));
    expect(research(records, 2), isNot(contains('=test')));
    expect(research(records, 0), isNot(contains('Demo')));
    expect(await db.rows('PRAGMA foreign_key_check'), isEmpty);
    if (const bool.fromEnvironment('SAMPLES')) {
      final dir = Directory('../验证样例')..createSync(recursive: true);
      File('${dir.path}/wide.csv').writeAsStringSync(wide);
      File('${dir.path}/long.csv').writeAsStringSync(long);
      File('${dir.path}/results.json')
          .writeAsStringSync(research(records, 2, pid: true, note: true));
    }
  });
  test('分支链、反向、零分、允许缺失、最高分与仅维度', () {
    final d = example('sorting-v1');
    final t = Session.start(d)
      ..answers.addAll({'a': 'n0', 'b': 'n0', 'c': 'no'});
    expect(t.calculate()['total'], 0);
    expect(t.calculate()['items'][1]['reason'], '条件跳过');
    t.answers['a'] = 'n4';
    t.answers.remove('c');
    expect(t.canSubmit, false);
    t.omissions['c'] = '拒答';
    expect(t.canSubmit, true);
    expect(t.calculate()['total'], null);
    expect(t.calculate()['dimensions'], {'准确': 8, '整理': null});
    t.answers['c'] = 'yes';
    d['scoring_rules'] = 'max';
    expect(t.calculate()['total'], 4);
    d['scoring_rules'] = 'dimensions_only';
    expect(t.calculate()['total'], null);
    d['items'][2]['when'] = {
      'id': 'b',
      'in': ['n0'],
    };
    validate(d);
    t.answers['a'] = 'n0';
    expect(t.visible.length, 1);
  });
  test('拒绝无效、过大、前向引用、未知规则和越界计分', () {
    for (final apply in <void Function(Json)>[
      (d) => d['scoring_rules'] = 'eval',
      (d) => d['items'][0]['when'] = {
        'id': 'b',
        'in': ['n1'],
      },
      (d) => d['items'][1]['when']['in'] = ['bad'],
      (d) => d['items'][1]['id'] = 'a',
      (d) => d['items'][1]['variable'] = 's1',
      (d) => d['response_options'][0]['score'] = 10001,
      (d) => d['items'][0]['script'] = 'run',
      (d) => d['items'] = [],
      (d) => d['items'][0]['dimension'] = 'absent',
      (d) => d['metadata']['name'] = '',
    ]) {
      final d = example('sorting-v1');
      apply(d);
      expect(() => parseDefinition(jsonEncode(d)), throwsFormatException);
    }
    expect(() => parseDefinition(' ' * 524289), throwsFormatException);
    expect(() => parseDefinition('not json'), throwsFormatException);
  });
  test('真实 SQLite v1 结构升级，原始结果和草稿保持，内部回滚副本可读', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/test.db');
    final raw = sqlite3.open(file.path);
    raw.execute("""PRAGMA user_version=1;
 CREATE TABLE patients(id TEXT PRIMARY KEY,pid TEXT NOT NULL UNIQUE COLLATE NOCASE,name TEXT NOT NULL);
 CREATE TABLE encounters(id TEXT PRIMARY KEY,patient TEXT NOT NULL REFERENCES patients(id),kind TEXT NOT NULL,started TEXT NOT NULL);
 CREATE TABLE versions(version INTEGER PRIMARY KEY,definition TEXT NOT NULL);
 CREATE TABLE assessments(id TEXT PRIMARY KEY,visit TEXT NOT NULL REFERENCES encounters(id),version INTEGER NOT NULL REFERENCES versions(version),started TEXT NOT NULL,submitted TEXT,body TEXT NOT NULL);
 CREATE INDEX by_visit ON assessments(visit);
 CREATE TABLE prefs(k TEXT PRIMARY KEY,v TEXT NOT NULL);
 INSERT INTO patients VALUES('p','001','Demo');
 INSERT INTO encounters VALUES('e','p','初诊','2026');
 INSERT INTO prefs VALUES('mode','dark');""");
    final d = jsonDecode(File('assets/demo.scale.json').readAsStringSync());
    raw.execute('INSERT INTO versions VALUES(1,?)', [jsonEncode(d)]);
    final old = {
      'scale': d,
      'engine': 1,
      'index': 1,
      'notes': {'q0': 'demo'},
      'answers': {'q0': 'none'},
    };
    final body = jsonEncode({
      ...old,
      'answers': {'q0': 'none', 'q2': 'one'},
      'result': {
        'total': 1,
        'dimensions': {'排列': 0, '配对': 1},
        'items': [],
      },
    });
    raw.execute(
      "INSERT INTO assessments VALUES('a','e',1,'2026','2026',?),('b','e',1,'2026',NULL,?)",
      [body, jsonEncode(old)],
    );
    raw.close();
    final db = openStore(file);
    addTearDown(db.close);
    final result = await db.records();
    expect(result.length, 2);
    expect(result.last['body'], body);
    expect(result.first['version_id'], 'tiles@1');
    final draft = Session(jsonDecode(result.first['body']));
    expect(draft.data['index'], 1);
    draft.answers['q2'] = 'both';
    await db.save('b', draft, submit: true);
    expect((await db.rows('select v from prefs')).single['v'], 'dark');
    final copy = sqlite3.open(
      dir.listSync().singleWhere((f) => f.path.endsWith('.backup')).path,
    );
    expect(copy.select('pragma user_version').single.values.first, 1);
    expect(
      copy.select('select count(*) from assessments').single.values.first,
      2,
    );
    copy.close();
  });
}
