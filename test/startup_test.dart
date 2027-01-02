import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:drift/native.dart';
import 'package:neuroscale/main.dart' as app;
import 'package:neuroscale/store.dart';

void main() {
  test('startup defaults and stable keys', () {
    expect(app.startupTab(null), 4);
    expect(app.startupTab('removed'), 4);
    for (final (i, key) in [
      'patients',
      'scales',
      'records',
      'drugs',
      'calc',
    ].indexed) {
      expect(app.startupTab(key), i);
    }
  });
  testWidgets(
    'settings persist the next startup without changing the open page',
    (t) async {
      final db = app.db = Store(NativeDatabase.memory());
      addTearDown(db.close);
      t.view.physicalSize = const Size(360, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(const ProviderScope(child: app.App()));
      await t.pumpAndSettle();
      expect(find.text('临床计算'), findsOneWidget);
      await t.tap(find.byIcon(Icons.settings_outlined));
      await t.pumpAndSettle();
      expect(find.text('启动首页'), findsOneWidget);
      await t.tap(find.byType(DropdownButton<String>).first);
      await t.pumpAndSettle();
      await t.tap(find.text('量表库').last);
      await t.pumpAndSettle();
      expect(
        (await db.rows("SELECT v FROM prefs WHERE k='ui.home'")).single['v'],
        'scales',
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('临床计算'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      await t.pumpWidget(const ProviderScope(child: app.App()));
      await t.pumpAndSettle();
      expect(find.text('量表库'), findsOneWidget);
      await t.tap(find.text('量表中心'));
      await t.pumpAndSettle();
      expect(find.text('获取量表目录'), findsOneWidget);
    },
  );
}
