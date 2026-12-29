// Recreate 0.9.x installs in tests without bundling these fixtures into the APK.
import 'dart:convert';
import 'dart:io';

import 'package:neuroscale/store.dart';
import 'package:neuroscale/definition.dart';

Future<void> seedScales(Store target) async {
  final templates = (jsonDecode(
    File('assets/starter.json').readAsStringSync(),
  ) as List).cast<Json>();
  templates.addAll(
    (jsonDecode(File('assets/common.json').readAsStringSync()) as List)
        .cast<Json>(),
  );
  await target.transaction(() async {
    // 只按版本键补缺，不用随包内容覆盖已保存的定义或用户选定的活动版。
    for (final item in templates) {
      if ((await target.rows('SELECT 1 FROM versions WHERE version_id=?', [
        versionId(item),
      ])).isEmpty) {
        await target.publish(item);
      }
    }
    if ((await target.rows("SELECT 1 FROM prefs WHERE k='pack.ns_mg'"))
        .isEmpty) {
      await target.pref(
        'pack.ns_mg',
        jsonEncode({
          'key': 'pack.ns_mg',
          'name': '重症肌无力 · MG-ADL + QMG',
          'ids': ['ns_mgadl', 'ns_qmg'],
        }),
      );
    }
  });
}
