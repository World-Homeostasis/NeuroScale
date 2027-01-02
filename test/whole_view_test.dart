import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/main.dart' as app;
import 'package:neuroscale/store.dart';

void main() {
  testWidgets('小屏直接临时评分、整表跳题、筛选和高级设置', (t) async {
    final db = app.db = Store(NativeDatabase.memory());
    final key = GlobalKey();
    const preview = bool.fromEnvironment('PREVIEW');
    await t.runAsync(() async {
      await db.publish(
        jsonDecode(File('assets/demo.scale.json').readAsStringSync()),
      );
      await db.patient('001', '虚拟甲');
      await db.patient('002', '虚拟甲');
      if (preview) {
        final sdk =
            Platform.environment['FLUTTER_ROOT'] ??
            'C:/Other/flutter_windows_3.50.3-stable/flutter';
        final icons = ByteData.sublistView(
          File(
            '$sdk/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
          ).readAsBytesSync(),
        );
        await (FontLoader(
          'MaterialIcons',
        )..addFont(Future.value(icons))).load();
        final bytes = ByteData.sublistView(
          File('C:/Windows/Fonts/msyh.ttc').readAsBytesSync(),
        );
        for (final family in [
          'Roboto',
          'Microsoft YaHei',
          'sans-serif',
          'Ahem',
        ]) {
          await (FontLoader(family)..addFont(Future.value(bytes))).load();
        }
      }
    });
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 740);
    addTearDown(t.view.reset);
    Future<void> snap(String name) async {
      if (!preview) return;
      await t.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('../../work/$name.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await t.pumpWidget(
      ProviderScope(
        child: RepaintBoundary(key: key, child: const app.App()),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('量表'));
    await t.pumpAndSettle();
    Future<void> hit(Finder f) async {
      await t.ensureVisible(f.first);
      await t.pumpAndSettle();
      await t.tap(f.first);
      await t.pumpAndSettle();
    }

    Future<void> tap(String s) => hit(find.text(s));
    expect(find.text('量表中心'), findsOneWidget);
    expect(find.text('从本地导入'), findsOneWidget);
    expect(find.text('量表工具'), findsNothing);
    await hit(find.byTooltip('收藏量表'));
    expect(find.text('常用置顶'), findsOneWidget);
    await hit(find.byKey(const ValueKey('scale.tiles')));
    expect(find.byTooltip('来源与文献'), findsNothing);
    await tap('未完成任何一块 · 0');
    await hit(find.byTooltip('清除答案'));
    await tap('未完成任何一块 · 0');
    await hit(find.text('未完成任何一块 · 0').last);
    await tap('查看结果');
    await tap('修改评分');
    await tap('查看结果');
    await tap('导出本次结果');
    expect(find.text('导出未关联评估'), findsOneWidget);
    await tap('取消');
    expect(await db.records(), isEmpty);
    await tap('关联患者并保存');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('不保存退出'), findsOneWidget);
    await tap('关联患者并保存');
    await tap('001  虚拟甲');
    await tap('新建初诊');
    await tap('修改评估');
    await t.enterText(find.widgetWithText(TextField, '原因（必填）'), '纠正录入');
    await t.pumpAndSettle();
    await tap('确认');
    await tap('提交评估');
    await tap('返回列表');
    final revisions = await db.records();
    expect(revisions, hasLength(2));
    expect(revisions.where(validRecord), hasLength(1));
    expect(revisions.any((r) => r['status'] == 'replaced'), isTrue);
    await hit(find.byIcon(Icons.settings_outlined));
    await tap('高级功能');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('量表中心'), findsOneWidget);
    await snap('home062');
    await hit(find.byKey(const ValueKey('scale.tiles')));
    await snap('quick062');
    await hit(find.byTooltip('来源与文献'));
    expect(find.text('量表来源与文献'), findsOneWidget);
    expect(find.text('此版本未附参考文献。'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap('完成两块 · 2');
    expect(find.text('定位未答 (2)'), findsOneWidget);
    await snap('whole062');
    await tap('定位未答 (2)');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await hit(find.byTooltip('更多筛选'));
    await tap('已停用');
    expect(find.text('暂无符合条件的量表'), findsOneWidget);
    await tap('全部');
    await hit(find.byIcon(Icons.settings_outlined));
    expect(find.text('新评估默认逐题显示'), findsNothing);
    await tap('高级设置');
    await tap('新评估默认逐题显示');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await hit(find.byKey(const ValueKey('scale.tiles')));
    expect(find.text('下一题'), findsOneWidget);
    await t.runAsync(db.close);
  });
}
