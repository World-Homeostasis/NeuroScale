import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuroscale/main.dart' as app;
import 'package:neuroscale/store.dart';
import 'package:neuroscale/exchange.dart';

void main() {
  testWidgets('文件通道替身：导入、确认、直接施测、导出、编辑新版、复制、创建', (t) async {
    final db = app.db = Store(NativeDatabase.memory());
    final source = File('examples/sorting-v1.scale.json').readAsBytesSync();
    Map? saved;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(files, (
      call,
    ) async {
      if (call.method == 'open') return source;
      saved = call.arguments;
      return true;
    });
    await t.runAsync(() async {
      await db.publish(
        jsonDecode(File('assets/demo.scale.json').readAsStringSync()),
      );
      await db.patient('001', 'Demo');
      await db.pref('ui.advanced', '1');
    });
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(430, 950);
    addTearDown(t.view.reset);
    await t.pumpWidget(const ProviderScope(child: app.App()));
    await t.pumpAndSettle();
    Future<void> tap(String label) async {
      final f = find.text(label).first;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap('量表');
    await tap('量表工具');
    await tap('导入量表');
    await tap('确认发布');
    Future<void> menu() async {
      final button = find.byKey(const ValueKey('manage.sorting'));
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
    }

    await menu();
    await tap('导出量表');
    expect(saved!['name'], 'sorting-v1.scale.json');
    expect(
      jsonDecode(utf8.decode(saved!['bytes'])),
      jsonDecode(utf8.decode(source)),
    );
    await menu();
    await t.tap(find.text('开始评估').first);
    await t.pumpAndSettle();
    await tap('001  Demo');
    await tap('新建初诊');
    expect(find.text('下一题'), findsNothing);
    expect(find.text('已完成 · 2'), findsOneWidget);
    await tap('3 件 · 3');
    await tap('定位未答 (2)');
    await t.ensureVisible(find.text('1 件 · 1').last);
    await t.tap(find.text('1 件 · 1').last);
    await t.pumpAndSettle();
    await tap('已完成 · 2');
    await tap('提交评估');
    expect(find.text('评估报告 · 总分 2.67'), findsOneWidget);
    await tap('返回列表');
    await menu();
    await tap('编辑新版');
    await tap('预览发布');
    await tap('确认发布');
    expect((await db.active('sorting'))['version'], 2);
    await menu();
    await tap('复制');
    await tap('预览发布');
    await tap('确认发布');
    expect((await db.catalog()).length, 3);
    await tap('量表工具');
    await tap('创建量表');
    await t.enterText(find.byType(TextFormField).first, '新练习');
    await t.dragUntilVisible(
      find.text('题干'),
      find.byType(ListView).last,
      const Offset(0, -300),
    );
    await t.enterText(find.widgetWithText(TextFormField, '题干'), '样例选择');
    await tap('预览发布');
    await tap('确认发布');
    expect((await db.catalog()).length, 4);
    await tap('评估记录');
    await tap('导出筛选记录');
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, '确认导出'))
          .onPressed,
      isNotNull,
    );
    await tap('去直接标识');
    await tap('确认导出');
    expect(saved!['name'], 'items.csv');
    expect(utf8.decode(saved!['bytes']), isNot(contains('Demo')));
    await t.pumpWidget(const SizedBox());
    await t.runAsync(db.close);
  });
}
