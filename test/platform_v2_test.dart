import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/catalog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuroscale/survey.dart';
import 'package:neuroscale/store.dart';
import 'package:neuroscale/registry.dart';
import 'package:drift/native.dart';
import 'package:crypto/crypto.dart';
import 'package:neuroscale/session.dart';
import 'package:neuroscale/exchange.dart';

import '../tools/check_vectors.dart';

void main() {
  final file = File('../NeuroScale-Library/examples/paper.json');
  testWidgets('报告明确区分均分、条目数量及只记录的边长', (t) async {
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    final d = parseDefinition(file.readAsStringSync());
    final s = Session.start(d)
      ..answers.addAll({'pattern': 'yes', 'red': 6, 'blue': 4, 'size': 20});
    s.data['result'] = s.calculate();
    await t.pumpWidget(
      MaterialApp(
        home: Survey(db, '', temporary: d, resume: {'session': s}),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('评估报告 · 每题均分 3.67'), findsOneWidget);
    expect(find.text('量表条目'), findsOneWidget);
    expect(find.text('仅记录'), findsOneWidget);
  }, skip: !file.existsSync());
  test('格式 2 从订阅安装到提交、备份、修订全程保持声明与分数', () async {
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    final bytes = file.readAsBytesSync();
    final original = parseDefinition(utf8.decode(bytes));
    final registry = Registry(db, fetch: (_, _) async => bytes);
    final source = {
      'url': 'https://example.org/index.json',
      'index': {'source_id': 'test'},
    };
    final Json entry = {
      ...original,
      'name': titleOf(original),
      'min_app': '1.0.0',
      'withdrawn': false,
      'url': 'https://example.org/paper.json',
      'size': bytes.length,
      'sha256': sha256.convert(bytes).toString(),
    };
    await registry.install(source, entry);
    final id = registry.key(source, entry);
    final d = await db.active(id);
    expect(registry.portable(d), original);
    await db.patient('SYN', '');
    final patient = (await db.rows('SELECT id FROM patients')).single['id'];
    final key = await db.start(patient, '初诊', scaleId: id);
    final s = Session.start(d)
      ..answers.addAll({'pattern': 'yes', 'red': 6, 'blue': 4, 'size': 20});
    expect(
      () => manualBody(d, {
        'source': 'sample',
        'answers': s.answers,
        'total': 11,
      }),
      throwsFormatException,
    );
    final validManual = {
      'source': 'sample',
      'answers': s.answers,
      'total': 3.67,
      'dimensions': {'制作': 11},
    };
    expect(jsonDecode(manualBody(d, validManual))['result']['total'], 3.67);
    expect(
      () => manualBody(d, {
        ...validManual,
        'dimensions': {'invalid': 1},
      }),
      throwsFormatException,
    );
    await db.save(key, s, submit: true);
    final snap = await db.snapshot();
    await db.restore(snap);
    expect(await db.snapshot(), snap);
    await db.correct(key, '合成回归');
    final rows = await db.records();
    expect(rows, hasLength(2));
    for (final r in rows) {
      final body = jsonDecode(r['body']);
      expect(body['scale'], d);
      expect(body['engine'], 4);
      if (r['submitted'] != null) expect(body['result']['total'], 3.67);
    }
  }, skip: !file.existsSync());
  test('同一份示例通过真实引擎、序列化、约束、分组和精度验证', () {
    expect(
      verifyVectors(
        file,
        File('../NeuroScale-Library/examples/paper.vectors.json'),
      ),
      8,
    );
    expect(
      File('tools/validator.py').readAsStringSync().replaceAll('\r', ''),
      File('../NeuroScale-Library/scripts/build.py')
          .readAsStringSync()
          .replaceAll('\r', ''),
    );
    final d = parseDefinition(file.readAsStringSync());
    expect(parseDefinition(packageText(d)), d);
    expect(matchesScale(d, '折纸'), isTrue);
    final s = Session.start(d);
    final q = d['items'][0];
    s.answers['pattern'] = 'yes';
    expect(s.group(q), 'print');
    s.switchGroup(q, 'plain');
    expect(s.answers, isEmpty);
    expect(Session(jsonDecode(s.encode())).group(q), 'plain');
    final Json reading = d['items'].last;
    expect(accepts({...reading, 'precision': 0}, 1.5), isFalse);
    final whole = {...reading, 'integer_only': true}..remove('precision');
    expect(accepts(whole, 1.5), isFalse);
    expect(accepts(whole, 2), isTrue);
    s.answers.addAll({'pattern': 'no', 'red': 1, 'blue': 2, 'size': 5.5});
    final extra = s.calculate()['items'].last;
    expect(extra['measurement'], 5.5);
    expect(extra['score'], isNull);
    for (final patch in [
      {'schema_version': 3},
      {'script': 'run'},
      {
        'constraints': [
          {'type': 'unsupported'},
        ],
      },
      {
        'constraints': [
          {
            'type': 'sum_max',
            'items': ['red', 'red'],
            'maximum': 10,
          },
        ],
      },
      {'missing_value_policy': 'require_visible'},
    ]) {
      expect(() => validate({...d, ...patch}), throwsFormatException);
    }
    for (final patch in [
      {'precision': 7},
      {'integer_only': true},
      {'maximum': 0},
      {'bands': []},
    ]) {
      expect(
        () => validate({
          ...d,
          'items': [
            ...d['items'].take(3),
            {...reading, ...patch},
          ],
        }),
        throwsFormatException,
      );
    }
  }, skip: !file.existsSync());
  test('编辑既有定义时把分支、缺失说明及配对限制保存到副本', () {
    for (final f in ['starter', 'common']) {
      for (final Json d in jsonDecode(
        File('assets/$f.json').readAsStringSync(),
      )) {
        final x = editableDefinition(d);
        validate(x);
        if (['ns_midas', 'ns_als', 'ns_nihss'].contains(d['scale_id'])) {
          expect(x['schema_version'], 2);
          expect(d['schema_version'], 2);
          expect(identical(x['items'], d['items']), isFalse);
          expect(limits(x), limits(d));
          for (final Json q in x['items']) {
            expect(optionGroups(x, q), optionGroups(d, q));
          }
        }
      }
    }
  });
}
