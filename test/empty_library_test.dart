import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/main.dart' as app;
import 'package:neuroscale/session.dart';
import 'package:neuroscale/store.dart';
import 'package:neuroscale/protected.dart';
import 'package:neuroscale/exchange.dart';

void main() {
  final all = [
    for (final f in ['starter', 'common'])
      ...(jsonDecode(File('assets/$f.json').readAsStringSync()) as List)
          .cast<Json>(),
  ];
  test('空库与只有档案的库均可加密重开和整库恢复，缺失定义回滚', () async {
    final dir = Directory.systemTemp.createTempSync('blank');
    addTearDown(() => dir.deleteSync(recursive: true));
    final first = await unlockDatabase(dir, 'synth', null);
    expect(await first.catalog(), isEmpty);
    final empty = await first.snapshot();
    await first.patient('SYN', '');
    final one = await first.snapshot();
    await first.close();
    final db = await unlockDatabase(dir, 'synth', null);
    addTearDown(db.close);
    expect(await db.snapshot(), one);
    await db.restore(empty);
    await db.restore(one);
    await db.publish(all.first);
    await db.start(
      one['patients'][0]['id'],
      '初诊',
      scaleId: all.first['scale_id'],
    );
    final full = await db.snapshot();
    await expectLater(
      db.restore({...full, 'versions': [], 'scales': []}),
      throwsA(anything),
    );
    expect(await db.snapshot(), full);
  });
  test('批量重复、版本冲突、整批回滚', () async {
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    expect(
      () => parseCollection(utf8.encode(jsonEncode([all.first, all.first]))),
      throwsFormatException,
    );
    await db.publish(all[1]);
    await expectLater(
      db.installCollection([
        all[0],
        {...all[1], 'author': 'changed'},
      ]),
      throwsStateError,
    );
    expect(await db.catalog(), [all[1]]);
    expect(await db.installCollection(all), 23);
    expect(await db.installCollection(all), 0);
  });
  final package = File('../NeuroScale-1.0-local/NeuroScale-24.json');
  test('24 份定义、逐份文件、最低和最高分对照', () async {
    final defs = parseCollection(package.readAsBytesSync());
    expect(defs, all);
    expect(defs, hasLength(24));
    const maxima = [
      24,
      39,
      48,
      42,
      35,
      23,
      26, // 两个部位互斥，只计相应的体积项。
      null,
      null,
      null,
      15,
      16,
      7,
      6,
      10,
      9,
      9,
      null,
      null,
      null,
      null,
      null,
      null,
      276,
    ];
    for (final (i, d) in defs.indexed) {
      final one = File(
        '${package.parent.path}/individual/${versionId(d)}.json',
      );
      expect(parseDefinition(one.readAsStringSync()), d);
      for (final high in [false, true]) {
        final s = Session.start(d);
        for (final Json q in d['items']) {
          if (kindOf(q) == 'count') {
            s.answers[q['id']] = high && ['d1', 'd3', 'd5'].contains(q['id'])
                ? 92
                : 0;
          } else {
            final sorted = choices(d, q).toList()
              ..sort((a, b) => a['score'].compareTo(b['score']));
            s.answers[q['id']] = (high ? sorted.last : sorted.first)['id'];
          }
        }
        expect(s.canSubmit, isTrue, reason: versionId(d));
        expect(
          s.calculate()['total'],
          high
              ? maxima[i]
              : maxima[i] == null
              ? null
              : i == 10
              ? 3
              : 0,
          reason: versionId(d),
        );
        expect(
          s.calculate(),
          (Session.start(all[i])..answers.addAll(s.answers)).calculate(),
        );
      }
    }
  }, skip: !package.existsSync());
  for (final disabled in [false, true]) {
    testWidgets(disabled ? '停用全部后仍可从首页恢复' : '空库首次离线多选导入', (t) async {
      final db = app.db = Store(NativeDatabase.memory());
      addTearDown(db.close);
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        files,
        (c) async =>
            Uint8List.fromList(utf8.encode(jsonEncode(all.take(2).toList()))),
      );
      addTearDown(() => messenger.setMockMethodCallHandler(files, null));
      if (disabled) {
        await t.runAsync(() async {
          await db.publish(all.first);
          await db.pref('off.${all.first["scale_id"]}', '1');
        });
      }
      await t.pumpWidget(const ProviderScope(child: app.App()));
      await t.pumpAndSettle();
      for (final label in ['从本地导入', '创建量表', '量表中心']) {
        expect(find.text(label), findsOneWidget);
      }
      await t.tap(find.text(disabled ? '查看并恢复量表' : '从本地导入'));
      await t.pumpAndSettle();
      if (!disabled) {
        await t.tap(find.text('确认导入'));
        await t.pumpAndSettle();
        expect((await db.catalog()).length, 2);
      }
      expect(find.textContaining(titleOf(all.first)), findsWidgets);
      expect(t.takeException(), isNull);
    });
  }
}
