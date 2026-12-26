import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:neuroscale/store.dart';
import 'package:neuroscale/registry.dart';
import 'package:neuroscale/definition.dart';

void main() {
  if (!const bool.fromEnvironment('LIVE')) return;
  test('HTTPS Pages: discover, install v1 and upgrade to v2', () async {
    final db = Store(NativeDatabase.memory());
    addTearDown(db.close);
    final r = Registry(db);
    await r.load();
    final s = r.sources.single;
    final index = parseIndex(await download(official, maxIndex));
    s['index'] = index;
    for (final version in [1, 2]) {
      final Json d = (index['scales'] as List).singleWhere(
        (x) => x['scale_id'] == 'lantern' && x['version'] == version,
      );
      await r.install(s, d);
      expect((await db.active(r.key(s, d)))['version'], version);
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
