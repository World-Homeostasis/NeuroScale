import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/app_lock.dart';
import 'package:neuroscale/protected.dart';

class FakeVault extends DeviceVault {
  bool accepts = true, failWrite = false;
  @override
  Future<bool> authenticate() async => accepts;
  @override
  Future<Uint8List> transform(String op, Uint8List data) async {
    if (failWrite && op == 'seal') throw StateError('storage unavailable');
    return data;
  }
}

void main() {
  final demo = jsonDecode(File('assets/demo.scale.json').readAsStringSync());
  late Directory dir;
  late FakeVault vault;
  AppLock boot() => AppLock(dir, vault: vault);
  setUp(() {
    dir = Directory.systemTemp.createTempSync();
    vault = FakeVault();
  });
  tearDown(() => dir.deleteSync(recursive: true));
  test('旧库首次验证、迁移、改密、指纹回退和关闭开屏锁', () async {
    final old = await unlockDatabase(dir, '1234', demo);
    await old.patient('T1', 'sample');
    final triggers = await old.rows(
      "SELECT name,sql FROM sqlite_master WHERE type='trigger' ORDER BY name",
    );
    expect(triggers, isNotEmpty);
    await old.close();
    await expectLater(boot().open(demo, '9999'), throwsStateError);
    expect(boot().file.existsSync(), isFalse);
    vault.failWrite = true;
    await expectLater(boot().open(demo, '1234'), throwsStateError);
    final intact = keyed(boot().database, '1234');
    expect((await intact.rows('SELECT pid FROM patients')).single['pid'], 'T1');
    await intact.close();
    vault.failWrite = false;
    final lock = boot();
    final store = await lock.open(demo, '1234');
    expect(
      await store.rows(
        "SELECT name,sql FROM sqlite_master WHERE type='trigger' ORDER BY name",
      ),
      triggers,
    );
    expect((await store.rows('SELECT pid FROM patients')).single['pid'], 'T1');
    await store.close();
    expect(() => keyed(lock.database, '1234'), throwsStateError);
    final key = jsonDecode(lock.file.readAsStringSync())['key'];
    await lock.configure('1234', '4321', true);
    expect(jsonDecode(lock.file.readAsStringSync())['key'], key);
    await expectLater(boot().open(demo, '1234'), throwsStateError);
    vault.accepts = false;
    await expectLater(boot().open(demo, null, useBio: true), throwsStateError);
    final password = await boot().open(demo, '4321');
    await password.close();
    vault.accepts = true;
    final bio = await boot().open(demo, null, useBio: true);
    await bio.close();
    await expectLater(lock.configure('1111', null, false), throwsStateError);
    await lock.configure('4321', null, false);
    final unlocked = await boot().open(demo, null);
    expect(
      (await unlocked.rows('SELECT pid FROM patients')).single['pid'],
      'T1',
    );
    await unlocked.close();
    expect(jsonDecode(lock.file.readAsStringSync())['key'], key);
  }, timeout: const Timeout(Duration(minutes: 5)));
  test('跳过后可开启，换密中断后可继续', () async {
    final lock = boot();
    final db = await lock.open(demo, null);
    expect(lock.enabled, isFalse);
    await db.close();
    await lock.configure('', '1234', false);
    final state = jsonDecode(lock.file.readAsStringSync());
    state['migrating'] = true;
    lock.file.writeAsStringSync(jsonEncode(state));
    await (await boot().open(demo, '1234')).close();
    final current = keyed(lock.database, state['key']);
    await changePassword(current, dir, state['key'], '1234');
    await current.close();
    lock.file.writeAsStringSync(jsonEncode(state));
    await (await boot().open(demo, '1234')).close();
    expect(jsonDecode(lock.file.readAsStringSync())['migrating'], isFalse);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
