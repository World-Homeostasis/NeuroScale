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
  testWidgets('双入口、切换外观、恢复草稿和报告', (t) async {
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
    t.view.physicalSize = const Size(412, 892);
    addTearDown(t.view.reset);
    Future<void> snap(String name) async {
      if (!preview) return;
      await t.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('../$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await t.pumpWidget(
      ProviderScope(
        child: RepaintBoundary(key: key, child: const app.App()),
      ),
    );
    await t.pumpAndSettle();
    Future<void> hit(Finder f) async {
      await t.ensureVisible(f.first);
      await t.pumpAndSettle();
      await t.tap(f.first);
      await t.pumpAndSettle();
    }

    Future<void> tap(String s) => hit(find.text(s));
    await tap('患者');
    await snap('patients');
    await tap('导出全部患者资料');
    expect(find.text('包含完整资料'), findsOneWidget);
    await tap('取消');
    await tap('001  虚拟甲');
    expect(find.text('基本资料'), findsOneWidget);
    expect(find.text('PID'), findsWidgets);
    await tap('评估 · 图块整理练习');
    await tap('新建初诊');
    expect(find.text('下一题'), findsNothing);
    await tap('切换到逐题');
    await tap('未完成任何一块');
    await t.enterText(find.byType(TextFormField), '核对');
    await t.pumpAndSettle();
    await tap('下一题');
    await snap('survey');
    await hit(find.byIcon(Icons.settings_outlined));
    await tap('外观');
    for (final c in ['绿色', '紫色', '黄色', '蓝色', '深色', '浅色']) {
      await tap(c);
    }
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('配对区放好了几块？'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await hit(find.textContaining('草稿 · 继续评估'));
    await tap('完成一块');
    await tap('提交评估');
    expect(find.text('评估报告 · 总分 1'), findsOneWidget);
    await snap('report');
    await tap('返回列表');
    await snap('detail');
    await tap('量表');
    await snap('library');
    await tap('患者');
    await tap('001  虚拟甲');
    await tap('评估 · 图块整理练习');
    await tap('新建随访');
    await tap('切换到逐题');
    await tap('完成两块');
    await tap('下一题');
    await tap('完成两块');
    await tap('下一题');
    await tap('完成一块');
    await tap('提交评估');
    expect(find.text('评估报告 · 总分 5'), findsOneWidget);
    await tap('返回列表');
    await tap('评估记录');
    await snap('records');
    t.view.physicalSize = const Size(920, 480);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    await tap('患者');
    await t.dragUntilVisible(
      find.text('001  虚拟甲'),
      find.byType(ListView).first,
      const Offset(0, -160),
    );
    await t.pumpAndSettle();
    await tap('001  虚拟甲');
    expect(find.text('2 次就诊'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(db.close);
  });
}
