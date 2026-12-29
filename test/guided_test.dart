import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'legacy_seed.dart';

import 'package:neuroscale/session.dart';
import 'package:neuroscale/store.dart';
import 'package:neuroscale/survey.dart';

void main() {
  final scales = (jsonDecode(
    File('assets/starter.json').readAsStringSync(),
  ) as List).cast<Json>().take(4);
  test('每项均有提示和分档说明', () {
    for (final d in scales) {
      validate(d);
      for (final q in d['items']) {
        expect(q['help'], isNotEmpty);
        for (final o in choices(d, q)) {
          expect(o['label'], matches(RegExp('[一-龥]')));
        }
      }
    }
  });
  test('升级保留旧定义，默认启用新版', () async {
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    final old = {...scales.first, 'version': 1};
    await db.publish(old);
    await seedScales(db);
    expect(
      (await db.active(old['scale_id']))['version'],
      scales.first['version'],
    );
    expect(
      await db.rows('SELECT 1 FROM versions WHERE scale_id=?', [
        old['scale_id'],
      ]),
      hasLength(2),
    );
  });
  test('缺失原因与标签只由题目定义决定', () {
    final d = editableDefinition(
      scales.firstWhere((d) => d['scale_id'] == 'ns_nihss'),
    );
    d['scale_id'] = 'anonymous';
    final Json q = d['items'].firstWhere((x) => x['allowed_omissions'] != null);
    expect(reasonText(d, q, '无法评估'), 'UN · 无法评估');
    q.remove('allowed_omissions');
    validate(d);
    expect(reasonText(d, q, '无法评估'), '无法评估');
  });
  testWidgets('ALS 第五题切换后清除旧分', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 740);
    addTearDown(t.view.reset);
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    final d = editableDefinition(
      scales.firstWhere((d) => d['scale_id'] == 'ns_als'),
    )..['scale_id'] = 'anonymous';
    await t.pumpWidget(MaterialApp(home: Survey(db, '', temporary: d)));
    await t.pumpAndSettle();
    Future<void> select(String label) async {
      final f = find.text(label);
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await select('5a · 餐具操作');
    await select('5a · 需别人喂食');
    expect(find.text('定位未答 (11)'), findsOneWidget);
    await select('5b · 胃造瘘操作');
    expect(find.text('5a · 需别人喂食'), findsNothing);
    expect(find.text('定位未答 (12)'), findsOneWidget);
    final q = (d['items'] as List).firstWhere((q) => q['id'] == 'meals');
    await select(choices(d, q).last['label']);
    expect(find.text('定位未答 (11)'), findsOneWidget);
  });
}
