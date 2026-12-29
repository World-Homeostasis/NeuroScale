import 'dart:io';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/session.dart';
import 'package:neuroscale/store.dart';

Json scale() => jsonDecode(File('assets/demo.scale.json').readAsStringSync());
void main() {
  test('整表为默认，切换高级偏好仅影响之后新开的评估', () async {
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    await db.publish(scale());
    await db.patient('mock', '测试');
    final pid = (await db.rows('select id from patients')).single['id'];
    final first = await db.start(pid, '初诊', scaleId: 'tiles');
    await db.pref('view.single', '1');
    final second = await db.start(pid, '随访', scaleId: 'tiles');
    Future<bool> whole(String key) async => jsonDecode(
      (await db.rows('SELECT body FROM assessments WHERE id=?', [
        key,
      ])).single['body'],
    )['compact'];
    expect(await whole(first), true);
    expect(await whole(second), false);
    await db.pref('view.single', '0');
    expect(await whole(second), false);
    expect(await whole(await db.start(pid, '随访', scaleId: 'tiles')), true);
  });
  test('拒绝会话版本错配，允许旧草稿按原版本继续', () async {
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    await db.publish(scale());
    await db.patient('001', '虚拟甲');
    final p = (await db.rows('SELECT * FROM patients')).single['id'];
    final id = await db.start(p, '初诊', scaleId: 'tiles');
    final old = Session.start(await db.active('tiles'));
    await db.publish({...scale(), 'version': 2});
    await expectLater(
      db.save(id, Session.start(await db.active('tiles'))),
      throwsStateError,
    );
    old.answers.addAll({'q0': 'none', 'q2': 'none'});
    await db.save(id, old, submit: true);
    final row = (await db.records()).single;
    expect(row['version'], 1);
    expect(jsonDecode(row['body'])['result']['total'], 0);
  });
  test('0、跳过、缺失、最高与分项', () {
    final s = Session.start(scale());
    expect(s.calculate()['total'], isNull);
    s.answers.addAll({'q0': 'none', 'q1': 'both', 'q2': 'none'});
    expect(s.calculate()['total'], 0);
    expect(s.calculate()['items'][1]['reason'], '条件跳过');
    s.answers.addAll({'q0': 'both', 'q2': 'both'});
    expect(s.calculate()['total'], 6);
    expect(s.calculate()['dimensions'], {'排列': 4, '配对': 2});
    s.answers.remove('q1');
    expect(() => s.encode(submit: true), throwsStateError);
  });
  test('文件库重开、重复 PID、两次就诊、归属与历史冻结', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    Store open() => Store(NativeDatabase(File('${dir.path}/test.db')));
    var db = open();
    await db.publish(scale());
    await db.patient('001', '虚拟甲');
    await db.patient('002', '虚拟甲');
    await expectLater(db.patient('001', '乙'), throwsA(anything));
    final people = await db.rows('SELECT * FROM patients ORDER BY pid');
    final p = people.first['id'], other = people.last['id'];
    final id = await db.start(p, '初诊', scaleId: 'tiles');
    final s = Session.start(scale());
    s.answers['q0'] = 'none';
    s.notes['q0'] = '核对';
    s.data['index'] = 1;
    await db.save(id, s);
    await db.pref('color', 'green');
    await db.close();
    db = open();
    addTearDown(() => db.close());
    final a = (await db.records(p)).single;
    final restored = Session(jsonDecode(a['body']));
    expect(restored.data, s.data);
    expect((await db.rows('SELECT v FROM prefs')).single['v'], 'green');
    expect(restored.calculate()['total'], isNull);
    restored.answers['q2'] = 'one';
    await db.save(id, restored, submit: true);
    await expectLater(db.save(id, s), throwsA(anything));
    await expectLater(
      db.start(other, '随访', scaleId: 'tiles', visit: a['visit']),
      throwsStateError,
    );
    await db.publish({...scale(), 'version': 2});
    await expectLater(
      db.publish({...scale(), 'author': '变更'}),
      throwsStateError,
    );
    final next = await db.start(p, '随访', scaleId: 'tiles');
    await db.save(
      next,
      Session.start(await db.active('tiles'))
        ..answers.addAll({'q0': 'one', 'q1': 'both', 'q2': 'both'}),
      submit: true,
    );
    final list = await db.records(p);
    expect(list.map((r) => r['version']), [2, 1]);
    expect(list.map((r) => jsonDecode(r['body'])['result']['total']), [5, 1]);
    expect(list.first['visit'], isNot(list.last['visit']));
    expect(await db.records(other), isEmpty);
    await db.start(p, '', scaleId: 'tiles', visit: a['visit']);
    expect((await db.rows('SELECT * FROM encounters')).length, 2);
  });
}
