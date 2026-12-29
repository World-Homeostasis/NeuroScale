import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/exchange.dart';
import 'package:neuroscale/store.dart';
import 'package:neuroscale/session.dart';
import 'package:neuroscale/main.dart' show dateOK;

void main() {
  test('外部解密后的独立恢复', () async {
    if (!const bool.fromEnvironment('RESTORED')) return;
    final source = jsonDecode(
      File(
        const String.fromEnvironment(
          'LEGACY_SNAPSHOT',
          defaultValue: '../../work/accept03/restored.json',
        ),
      ).readAsStringSync(),
    );
    final dir = Directory.systemTemp.createTempSync();
    final f = File('${dir.path}/restore.db');
    final db = openStore(f);
    await db.restore(source);
    await db.close();
    final reopened = openStore(f);
    expect(await reopened.snapshot(), source);
    await reopened.close();
    dir.deleteSync(recursive: true);
  }, skip: !const bool.fromEnvironment('RESTORED'));
  test('日期精度与闰年', () {
    for (final x in ['', '2000', '2024-02', '2024-02-29']) {
      expect(dateOK(x), true);
    }
    for (final x in ['2025-02-29', '2020-13', '2000-1', 'x']) {
      expect(dateOK(x), false);
    }
  });
  test('双患者复用、同次加测、修订与作废、历史补录、全量恢复', () async {
    final dir = Directory.systemTemp.createTempSync();
    final file = File('${dir.path}/source.db');
    var db = openStore(file);
    Json pack(String name) =>
        parseDefinition(File('examples/$name.scale.json').readAsStringSync());
    final a = pack('gallery-v1'), b = pack('sorting-v1');
    await db.publish(a);
    await db.publish(b);
    await db.pref('star.gallery', '1');
    await db.close();
    db = openStore(file);
    expect((await db.catalog()).length, 2);
    for (final pid in ['P001', 'P002']) {
      await db.patient(pid, 'Demo', {'出生日期': '2001-01', '研究项目': 'A,B'});
    }
    final pts = await db.rows('SELECT id FROM patients ORDER BY pid');
    final String p = pts.first['id'], q = pts.last['id'];
    Future<String> fill(String patient, int score, {String? at}) async {
      final id = await db.start(
        patient,
        at == null ? '初诊' : '随访',
        scaleId: 'gallery',
        assessed: at,
      );
      final row = (await db.records(patient)).singleWhere((r) => r['id'] == id);
      final s = Session(jsonDecode(row['body']));
      expect(s.answers, isEmpty);
      for (final item in a['items']) {
        s.answers[item['id']] = 'n$score';
      }
      await db.save(id, s, submit: true);
      return id;
    }

    final first = await fill(p, 4, at: '2025-01-01T09:00:00');
    final visit = (await db.records(p)).single['visit'];
    final other = await db.start(
      p,
      '初诊',
      scaleId: 'sorting',
      visit: visit,
      assessed: '2025-01-01T09:15:00',
    );
    await db.save(
      other,
      Session.start(b)..answers.addAll({'a': 'n3', 'b': 'n1', 'c': 'yes'}),
      submit: true,
    );
    await expectLater(
      db.start(q, '初诊', scaleId: 'gallery', visit: visit),
      throwsStateError,
    );
    await fill(q, 2);
    final second = await fill(p, 3, at: '2025-02-01T10:00:00');
    expect((await db.records(p)).map((r) => r['visit']).toSet().length, 2);
    await db.publish(pack('gallery-v2'));
    final n = await db.correct(second, '录入错误');
    expect((await db.records()).where(validRecord).length, 4);
    final s = Session(
      jsonDecode((await db.records()).singleWhere((r) => r['id'] == n)['body']),
    );
    s.answers[a['items'][0]['id']] = 'n0';
    await db.save(n!, s, submit: true);
    final hist = await db.start(
      p,
      '其他',
      scaleId: 'gallery',
      assessed: '2020-01-02T09:15:00',
      manual: {'source': '模拟资料', 'total': 0},
    );
    final invalid = await db.start(
      q,
      '其他',
      scaleId: 'gallery',
      manual: {'source': '模拟', 'total': 20},
    );
    await db.correct(invalid, '误选', voidIt: true);
    final rows = await db.records();
    expect(rows.last['id'], hist);
    expect(jsonDecode(rows.last['body'])['answers'], isEmpty);
    expect(rows.singleWhere((r) => r['id'] == first)['version'], 1);
    expect(rows.singleWhere((r) => r['id'] == n)['version'], 1);
    final results =
        jsonDecode(research(rows, 2, pid: true))['assessments'] as List;
    expect(results.length, 5);
    expect(
      results.any(
        (r) => r['assessment_id'] == invalid || r['assessment_id'] == second,
      ),
      false,
    );
    expect(results.singleWhere((r) => r['assessment_id'] == n)['total'], 33);
    await db.start(p, '随访', scaleId: 'gallery');
    final snapshot = await db.snapshot();
    if (const bool.fromEnvironment('EVIDENCE')) {
      final out = Directory('../../work/accept03')..createSync(recursive: true);
      for (final e in ['long.csv', 'wide.csv', 'results.json'].indexed) {
        File('${out.path}/${e.$2}')
            .writeAsStringSync(research(rows, e.$1, pid: true));
      }
      File('${out.path}/snapshot.json').writeAsStringSync(jsonEncode(snapshot));
    }
    await db.close();
    final target = openStore(File('${dir.path}/target.db'));
    await target.patient('initial', '');
    await target.restore(snapshot);
    expect(await target.snapshot(), snapshot);
    final broken = jsonDecode(jsonEncode(snapshot));
    broken['assessments'][0]['visit'] = 'missing';
    await expectLater(target.restore(broken), throwsA(anything));
    expect(await target.snapshot(), snapshot);
    await target.close();
    dir.deleteSync(recursive: true);
  });
}
