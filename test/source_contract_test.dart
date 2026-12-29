import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuroscale/survey.dart' show Reading;
import 'package:neuroscale/exchange.dart';
import 'package:neuroscale/registry.dart';
import 'package:neuroscale/session.dart';
import 'package:neuroscale/store.dart';

void main() {
  // Cross-repository check uses the immutable upstream version, never a network fetch.
  final file = File('../NeuroScale-Library/scales/ns_midas/4.json');
  testWidgets('MIDAS v4 数值框在边界保留值，越界显示上限并撤销答案', (t) async {
    final d = parseDefinition(file.readAsStringSync());
    for (final (index, upper) in [(5, 92), (6, 10)]) {
      final Json q = d['items'][index];
      num? value;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Reading(
              key: ValueKey(index),
              q: q,
              initial: null,
              onInput: (x) => value = x,
            ),
          ),
        ),
      );
      await t.enterText(find.byType(TextField), '$upper');
      await t.pumpAndSettle();
      expect(value, upper);
      await t.enterText(find.byType(TextField), '${upper + 1}');
      await t.pumpAndSettle();
      expect(value, isNull);
      expect(find.textContaining('上限 $upper'), findsOneWidget);
    }
  }, skip: !file.existsSync());
  for (final online in [false, true]) {
    test('MIDAS v4 入口 ${online ? "订阅" : "本地"}', () async {
      final db = Store(NativeDatabase.memory());
      addTearDown(db.close);
      final bytes = file.readAsBytesSync();
      final d = parseDefinition(utf8.decode(bytes));
      final r = Registry(db, fetch: (_, _) async => bytes);
      final source = {
        'url': 'https://example.org/index.json',
        'index': {'source_id': 'fixture'},
      };
      final row = <String, dynamic>{
        ...d,
        'name': titleOf(d),
        'min_app': '1.0.0',
        'withdrawn': false,
        'size': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
        'url': 'https://example.org/4.json',
      };
      if (online) {
        await r.install(source, row);
      } else {
        await db.publish(d);
      }
      final id = online ? r.key(source, row) : d['scale_id'];
      final scale = await db.active(id);
      if (online) {
        expect(r.portable(scale), d);
        source['index'] = {
          'source_id': 'fixture',
          'scales': [row],
        };
        r.sources = [source];
        await r.save();
        await db.pref('off.$id', '1');
        await db.pref('star.$id', '1');
        await db.customStatement('DELETE FROM prefs WHERE k=?', [
          'net.origin.${versionId(scale)}',
        ]);
        final next = Registry(db);
        await next.load();
        expect(next.portable(scale), d);
        next.sources.clear();
        await next.save();
        await next.load();
        expect(next.portable(scale), d);
        expect(next.portable({...scale, 'version': 5})['scale_id'], id);
        expect(next.prefs['off.$id'], '1');
        expect((await db.active(id)), scale);
        expect(
          (await db.rows('SELECT v FROM prefs WHERE k=?', [
            'star.$id',
          ])).single['v'],
          '1',
        );
      }
      final s = Session.start(scale)
        ..answers.addAll({
          'd1': 1,
          'd2': 2,
          'd3': 3,
          'd4': 4,
          'd5': 5,
          'd6': 92,
          'd7': 10,
        });
      final conflicts = <bool>[];
      for (final i in [1, 3]) {
        final pair = Session.start(scale)..answers.addAll(s.answers);
        pair.answers['d$i'] = 60;
        pair.answers['d${i + 1}'] = 32;
        expect(pair.canSubmit, isTrue);
        pair.answers['d${i + 1}'] = 33;
        conflicts.add(pair.conflict != null && !pair.canSubmit);
      }
      final invalid = <bool>[];
      for (final e in {'d6': 93, 'd7': 11}.entries) {
        final bad = Session.start(scale)
          ..answers.addAll({...s.answers, e.key: e.value});
        invalid.add(!bad.canSubmit);
      }
      expect(s.canSubmit, isTrue);
      await db.patient('SYN', '');
      final p = (await db.rows('SELECT id FROM patients')).single['id'];
      final key = await db.start(p, '初诊', scaleId: id);
      for (final change in [
        {'d1': 60, 'd2': 33},
        {'d3': 60, 'd4': 33},
        {'d6': 93},
        {'d7': 11},
      ]) {
        final bad = Session.start(scale)
          ..answers.addAll({...s.answers, ...change});
        await expectLater(db.save(key, bad, submit: true), throwsStateError);
        expect(
          () => manualBody(scale, {
            'answers': bad.answers,
            'source': 'synthetic',
          }),
          throwsFormatException,
        );
      }
      await db.save(key, s, submit: true);
      final result = jsonDecode(
        research(await db.records(), 2),
      )['assessments'].single;
      expect(result['total'], 15);
      expect(result['items'][5]['measurement'], 92);
      expect(result['items'][6]['measurement'], 10);
      expect(conflicts, [true, true]);
      expect(invalid, [true, true]);
    }, skip: !file.existsSync());
  }
}
