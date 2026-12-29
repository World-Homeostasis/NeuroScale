import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuroscale/catalog.dart';
import 'package:neuroscale/exchange.dart';
import 'package:neuroscale/session.dart';
import 'package:neuroscale/store.dart';
import 'package:neuroscale/survey.dart';

void main() {
  final defs = (jsonDecode(
    File('assets/common.json').readAsStringSync(),
  ) as List).cast<Json>();
  Json scale(String id) => defs.singleWhere((d) => d['scale_id'] == 'ns_$id');
  test('内置分类、缩写和来源', () {
    expect(defs.map((d) => d['scale_id']), hasLength(17));
    for (final d in defs) {
      validate(d);
      expect(d['references'].last, startsWith('https://'));
      expect(d['schema_version'], 2);
    }
    expect(shelves(defs).keys.first, '运动障碍');
    expect(matchesScale(scale('hy'), '帕金森'), isTrue);
    expect(matchesScale(scale('abcd2'), 'ABCD2'), isTrue);
    expect(matchesScale(scale('vasc'), 'cha2ds2vasc'), isTrue);
  });
  for (final e in {
    'gcs': (3, 15),
    'four': (0, 16),
    'ich': (0, 6),
    'abcd2': (0, 7),
    'aspects': (0, 10),
    'vasc': (0, 9),
    'hasbled': (0, 9),
  }.entries) {
    test('${e.key} 最低最高、漏项与补录边界', () {
      final d = scale(e.key);
      for (final high in [false, true]) {
        final s = Session.start(d);
        for (final Json item in d['items']) {
          expect(s.calculate()['total'], isNull);
          final o = choices(d, item);
          s.answers[item['id']] = (high ? o.last : o.first)['id'];
        }
        expect(s.calculate()['total'], high ? e.value.$2 : e.value.$1);
        expect(
          () => manualBody(d, {
            'source': '样例',
            'total': high ? e.value.$2 + 1 : e.value.$1 - 1,
            'answers': <String, dynamic>{},
          }),
          throwsFormatException,
        );
      }
    });
  }
  test('分级原样保留，不产生虚假零分；导出带答案', () {
    for (final d in defs.where(isGrade)) {
      final s = Session.start(d);
      for (final o in choices(d, d['items'].first)) {
        s.answers['grade'] = o['id'];
        final res = s.calculate();
        expect(res['total'], isNull);
        expect(res['items'].first['score'], isNull);
        expect(gradeLabel(res), o['label'].split(' · ').first);
        expect(
          research([
            {
              'body': s.encode(submit: true),
              'submitted': '2026',
              'version_id': versionId(d),
            },
          ], 1),
          contains(o['label']),
        );
      }
    }
  });
  test('任意标识和不同上限的合计约束同样作用于补录', () {
    final d = editableDefinition(scale('midas'))..['scale_id'] = 'synthetic';
    d['constraints'][0]['maximum'] = 10;
    validate(d);
    String record(int total) =>
        manualBody(d, {'source': 'synthetic', 'total': total});
    expect(record(194), isNotEmpty);
    expect(() => record(195), throwsFormatException);
  });
  test('部分评分与输入边界', () {
    final s = Session.start(scale('gcs'))
      ..answers.addAll({'eye': 'v3', 'motor': 'v5'});
    s.omissions['verbal'] = '无法评估';
    expect(s.canSubmit, isTrue);
    expect(s.calculate()['total'], isNull);
    final day = Session.start(scale('midas'));
    for (final item in day.scale['items']) {
      day.answers[item['id']] = 1;
    }
    expect(day.calculate()['total'], 5);
    day.answers['d1'] = 92;
    expect(day.canSubmit, isFalse);
    expect(day.calculate()['total'], isNull);
    for (final n in [-1, 1.5, 93]) {
      expect(accepts(day.scale['items'][0], n), isFalse);
    }
  });
  testWidgets('小屏独立分级及结果页', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 740);
    addTearDown(t.view.reset);
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    final d = scale('hy');
    await t.pumpWidget(MaterialApp(home: Survey(db, '', temporary: d)));
    await t.pumpAndSettle();
    final option = find.textContaining('1.5 期').first;
    await t.ensureVisible(option);
    await t.pumpAndSettle();
    await t.tap(option);
    await t.pumpAndSettle();
    await t.tap(find.text('查看结果'));
    await t.pumpAndSettle();
    expect(find.text('评估报告 · 1.5 期'), findsOneWidget);
    expect(find.text('维度得分'), findsNothing);
  });
}
