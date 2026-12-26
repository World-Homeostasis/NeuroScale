import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:drift/native.dart';
import 'package:neuroscale/center.dart';
import 'package:neuroscale/store.dart';
import 'package:neuroscale/registry.dart';

void main() {
  testWidgets('browse cached catalog and inspect source', (tester) async {
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    final r = Registry(db);
    await tester.runAsync(() async {
      await r.load();
      r.sources.single['index'] = parseIndex(
        File('test/fixtures/index.json').readAsBytesSync(),
      );
    });
    await tester.pumpWidget(MaterialApp(home: CenterPage(r)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('帕金森病分部量表'));
    await tester.pumpAndSettle();
    expect(find.text('Ⅲ · 运动检查'), findsNWidgets(2));
    await tester.tap(find.text('Ⅲ · 运动检查').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('mds_updrs_p3'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('在线量表'));
    await tester.pumpAndSettle();
    expect(find.text('灯笼配色练习'), findsOneWidget);
    await tester.tap(find.text('灯笼配色练习'));
    await tester.pumpAndSettle();
    expect(find.textContaining('计分可能变化'), findsOneWidget);
    await tester.tap(find.text('订阅源'));
    await tester.pumpAndSettle();
    expect(find.textContaining('World-Homeostasis'), findsOneWidget);
  });
}
