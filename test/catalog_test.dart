import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuroscale/main.dart' as app;
import 'package:neuroscale/store.dart';

import 'legacy_seed.dart';

void main() {
  testWidgets('完整离线目录小屏分类、切换、检索与临时评分', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 740);
    addTearDown(t.view.reset);
    final db = app.db = Store(NativeDatabase.memory());
    await t.runAsync(() async {
      await db.publish(
        jsonDecode(File('assets/demo.scale.json').readAsStringSync()),
      );
      await seedScales(db);
    });
    await t.pumpWidget(const ProviderScope(child: app.App()));
    await t.pumpAndSettle();
    await t.tap(find.text('量表'));
    await t.pumpAndSettle();
    expect(find.text('运动障碍 · 1'), findsOneWidget);
    await t.ensureVisible(find.text('运动障碍 · 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('运动障碍 · 1'));
    await t.pumpAndSettle();
    expect(find.text('1 个量表'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('catalog')), 'gcs');
    await t.pumpAndSettle();
    expect(find.text('格拉斯哥昏迷评分'), findsOneWidget);
    await t.tap(find.text('格拉斯哥昏迷评分'));
    await t.pumpAndSettle();
    expect(find.text('定位未答 (3)'), findsOneWidget);
    await t.runAsync(db.close);
  });
}
