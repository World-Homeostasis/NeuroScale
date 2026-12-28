import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/main.dart' show seedScales;
import 'package:neuroscale/session.dart';
import 'package:neuroscale/protected.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('预置表上下限及漏答', () {
    final defs =
        jsonDecode(File('assets/starter.json').readAsStringSync()) as List;
    expect(defs.length, 7);
    for (final d in defs) {
      final max = const {
        'ns_mgadl': 24,
        'ns_qmg': 39,
        'ns_als': 48,
        'ns_nihss': 42,
        'ns_ais_aps': 35,
        'ns_ich_aps_a': 23,
        'ns_ich_aps_b': 26,
      }[d['scale_id']];
      for (final high in [true, false]) {
        final s = Session.start(d);
        expect(s.calculate()['total'], isNull);
        for (final q in d['items']) {
          final opts = [...choices(d, q)]
            ..sort((a, b) => a['score'].compareTo(b['score']));
          s.answers[q['id']] = (high ? opts.last : opts.first)['id'];
        }
        expect(s.calculate()['total'], high ? max : 0, reason: d['scale_id']);
      }
    }
  });
  test('重复预置及旧库改四位密码', () async {
    final dir = Directory.systemTemp.createTempSync();
    final demo = parseDefinition(
      File('assets/demo.scale.json').readAsStringSync(),
    );
    var db = await unlockDatabase(dir, 'older-test-040', demo);
    await seedScales(db);
    await seedScales(db);
    Future<void> check() async {
      expect(
        await db.rows("SELECT * FROM versions WHERE scale_id LIKE 'ns_%'"),
        hasLength(7 + commonIds.length),
      );
      expect(
        await db.rows("SELECT * FROM prefs WHERE k='pack.ns_mg'"),
        hasLength(1),
      );
    }

    await check();
    await expectLater(
      changePassword(db, dir, 'wrong', '4321'),
      throwsStateError,
    );
    await changePassword(db, dir, 'older-test-040', '4321');
    await db.close();
    await expectLater(
      unlockDatabase(dir, 'older-test-040', demo),
      throwsA(anything),
    );
    db = await unlockDatabase(dir, '4321', demo);
    await check();
    await db.close();
    dir.deleteSync(recursive: true);
  });
}
