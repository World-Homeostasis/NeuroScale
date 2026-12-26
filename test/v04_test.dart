import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuroscale/protected.dart';
import 'package:neuroscale/store.dart';
import 'package:neuroscale/survey.dart';
import 'package:neuroscale/session.dart';
import 'package:neuroscale/exchange.dart';
import 'package:drift/native.dart';

Json sample(String id) =>
    parseDefinition(File('examples/$id.scale.json').readAsStringSync());
void main() {
  test('加密迁移、两次组合复用、断点重开、原始值和研究导出', () async {
    final dir = Directory.systemTemp.createTempSync();
    final legacy = File(
      '${dir.path}/neuroscale.db.v1-12345678-1234-1234-1234-1234567890ab.backup',
    );
    legacy.writeAsStringSync('Synthetic backup');
    final plain = File('${dir.path}/neuroscale.db');
    final demo = parseDefinition(
      File('assets/demo.scale.json').readAsStringSync(),
    );
    var db = openStore(plain);
    await db.publish(demo);
    await db.patient('004', '虚拟工位', {'主要诊断': '模拟分类'});
    final id = (await db.rows('SELECT id FROM patients')).single['id'];
    await db.close();
    const pw = "demo-only'040";
    db = await unlockDatabase(dir, pw, demo);
    expect(plain.existsSync(), false);
    expect(legacy.existsSync(), false);
    expect(File('${legacy.path}.secure').existsSync(), true);
    final bytes = File('${dir.path}/neuroscale.secure').readAsBytesSync();
    expect(
      ascii.decode(bytes.take(6).toList(), allowInvalid: true),
      isNot('SQLite'),
    );
    expect((await db.rows('PRAGMA cipher_version')), isNotEmpty);
    expect((await db.rows('SELECT id FROM patients')).single['id'], id);
    final a = sample('sorting-v1'), b = sample('bench-v1');
    await db.publish(a);
    await db.publish(b);
    final pack = {
      'name': '组合练习',
      'ids': ['sorting', 'bench'],
    };
    await db.pref('pack.test', jsonEncode(pack));
    for (int n = 0; n < 2; n++) {
      final day = ['2026-01-05', '2026-02-02'][n];
      final run = await db.beginRound(
        pack,
        id,
        n == 0 ? '初诊' : '随访',
        '${day}T09:30:00',
        day,
        n == 0 ? '基线' : '4周',
      );
      final entries = run['entries'];
      final initial = (await db.records())
          .where((r) => entries.contains(r['id']))
          .toList();
      expect(initial.map((r) => r['visit']).toSet().length, 1);
      for (final r in initial) {
        expect(jsonDecode(r['body'])['answers'], isEmpty);
      }
      final x = Session.start(a)
        ..answers.addAll({'a': 'n3', 'b': n == 0 ? 'n1' : 'n2', 'c': 'yes'});
      x.data['node'] = run['node'];
      await db.save(entries[0], x, submit: true);
      final y = Session.start(b)..answers['left'] = n == 0 ? 4.5 : 6.5;
      y.data['node'] = run['node'];
      y.data['compact'] = true;
      y.notes['left'] = '虚拟备注';
      await db.save(entries[1], y);
      await db.close();
      await expectLater(
        unlockDatabase(dir, 'wrong-demo', demo),
        throwsStateError,
      );
      db = await unlockDatabase(dir, pw, demo);
      final saved = jsonDecode(
        (await db.rows('SELECT v FROM prefs WHERE k=?', [
          run['key'],
        ])).single['v'],
      );
      expect(saved['entries'], entries);
      final restored = Session(
        jsonDecode(
          (await db.records()).firstWhere((r) => r['id'] == entries[1])['body'],
        ),
      );
      expect(restored.data['compact'], true);
      expect(restored.answers['left'], n == 0 ? 4.5 : 6.5);
      restored.answers.addAll({
        'right': 10,
        'elapsed': n == 0 ? 7.75 : 11.2,
        'tools': ['ruler', 'pen'],
        'memo': 'PRIVATE',
        'day': day,
      });
      expect(restored.calculate()['total'], n == 0 ? 6 : 8);
      await db.save(entries[1], restored, submit: true);
    }
    final rows = await db.records();
    expect(rows.length, 4);
    expect(
      filterResearch(
        rows,
        disease: '模拟',
        from: DateTime(2026, 2),
        to: DateTime(2026, 2, 2),
      ).length,
      2,
    );
    expect(research(rows, 2), isNot(contains('PRIVATE')));
    expect(research(rows, 0), contains('7.75'));
    expect(research(rows, 3), contains('bench@1.left.raw'));
    if (const bool.fromEnvironment('SAMPLES04')) {
      final out = Directory('../0.4.0-验证样例')..createSync(recursive: true);
      for (final s in ['sorting', 'bench']) {
        final sub = filterResearch(rows, series: s);
        File('${out.path}/$s-wide.csv')
            .writeAsStringSync(research(sub, 1, pid: true));
      }
      for (final e in {
        0: 'items.csv',
        2: 'results.json',
        3: 'data_dictionary.csv',
      }.entries) {
        File('${out.path}/${e.value}')
            .writeAsStringSync(research(rows, e.key, pid: true));
      }
    }
    await db.publish(sample('gallery-v1'));
    await db.publish(sample('gallery-v2'));
    await db.activate('gallery', 'gallery@1');
    expect((await db.active('gallery'))['version'], 1);
    await db.activate('gallery', null);
    expect((await db.active('gallery'))['version'], 2);
    final snap = await db.snapshot();
    await db.close();
    final other = keyed(File('${dir.path}/other.secure'), 'second-demo');
    await other.restore(snap);
    expect(await other.snapshot(), snap);
    await other.close();
    dir.deleteSync(recursive: true);
  });
  test('无效区间、日期、隐藏和空测量', () {
    final b = sample('bench-v1');
    final s = Session.start(b);
    s.answers.addAll({
      'left': 0,
      'right': -1,
      'day': '2025-02-29',
      'tools': [],
    });
    expect(s.missing.length, 5);
    expect(s.calculate()['total'], isNull);
    b['items'][0]['bands'][1]['min'] = 0;
    expect(() => validate(b), throwsFormatException);
  });
  testWidgets('免建档临时评分，两种视图共用答案，退出没有记录', (t) async {
    final db = Store(NativeDatabase.memory());
    await t.runAsync(() => db.publish(sample('sorting-v1')));
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(440, 1100);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(home: Survey(db, '', temporary: sample('sorting-v1'))),
    );
    await t.pumpAndSettle();
    Future<void> tap(String v) async {
      final f = find.text(v).first;
      await t.ensureVisible(f);
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap('3 件 · 3');
    await tap('切换到逐题');
    await tap('下一题');
    await tap('1 件');
    await tap('切换到整表');
    await tap('已完成 · 2');
    await tap('查看结果');
    expect(find.text('评估报告 · 总分 2.67'), findsOneWidget);
    await tap('不保存并退出');
    await t.runAsync(() async {
      expect(await db.records(), isEmpty);
      await db.close();
    });
  });
}
