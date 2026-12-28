import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuroscale/main.dart' show PasswordGate;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('lock_test'));
  tearDown(() => dir.deleteSync(recursive: true));
  Future<void> open(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 800);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: PasswordGate(dir)));
    await t.pumpAndSettle();
  }

  testWidgets('解锁失败后清空并聚焦，重新输入不叠加，支持退格和清空', (t) async {
    File('${dir.path}/neuroscale.secure')
        .writeAsStringSync('invalid test database');
    await open(t);
    final field = find.byType(TextField);
    await t.enterText(field, '1234');
    await t.tap(find.byTooltip('显示密码'));
    await t.pumpAndSettle();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    final input = t.widget<TextField>(field);
    expect(input.controller!.text, isEmpty);
    expect(input.obscureText, isTrue);
    expect(input.focusNode!.hasFocus, isTrue);
    expect(find.textContaining('解锁或迁移失败'), findsOneWidget);
    t.testTextInput.enterText('5678');
    await t.pump();
    expect(input.controller!.text, '5678');
    expect(find.textContaining('解锁或迁移失败'), findsNothing);
    t.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '567',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await t.pump();
    expect(input.controller!.text, '567');
    await t.tap(find.byTooltip('清空密码'));
    await t.pumpAndSettle();
    expect(input.controller!.text, isEmpty);
    expect(input.focusNode!.hasFocus, isTrue);
  });
  testWidgets('首次设置可分别清空，两次不同则清空重试', (t) async {
    await open(t);
    expect(find.text('暂不开启，直接进入'), findsOneWidget);
    expect(find.text('启用指纹 / 生物识别'), findsOneWidget);
    final fields = find.byType(TextField);
    await t.enterText(fields.first, '1234');
    await t.enterText(fields.last, '5678');
    await t.tap(find.byTooltip('清空确认密码'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(fields.first).controller!.text, '1234');
    expect(t.widget<TextField>(fields.last).controller!.text, isEmpty);
    await t.enterText(fields.last, '5678');
    await t.tap(find.text('设置并进入'));
    await t.pumpAndSettle();
    for (final f in t.widgetList<TextField>(fields)) {
      expect(f.controller!.text, isEmpty);
    }
  });
}
