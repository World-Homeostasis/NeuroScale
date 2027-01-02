import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart' hide matches;
import 'package:material_ui/material_ui.dart';
import 'package:neuroscale/drugs/library.dart';
import 'package:neuroscale/drugs/services.dart';
import 'package:neuroscale/drugs/screens.dart' show DrugHome;
import 'package:neuroscale/store.dart';

void main() {
  late Store db;
  late Drugs l;
  late DrugSync sync;
  const a = 'd:a', b = 'd:b';
  int version = 1;
  bool broken = false;
  final paths = <String>[];
  J name(String id) => {'通用名': '测试$id', '来源': '清单', '审核': '待审核'};
  J card(String id) => {
    ...name(id),
    '字段': {'用途': '示例$version', '重大警示': '合成警示'},
  };
  Future<List<int>> fetch(String url, int _) async {
    final path = Uri.parse(url).path;
    paths.add(path);
    final J result;
    if (path.endsWith('review/head.json')) {
      result = {
        'version': version,
        'bases': [1],
      };
    } else if (path.endsWith('review/from-1.json')) {
      result = {
        'base': broken ? 0 : 1,
        ...pack({a: card(a)}, version),
      };
    } else if (path.endsWith('review/cards.json')) {
      result = pack({a: card(a), b: card(b)}, version);
    } else if (path.endsWith('head.json')) {
      result = {'version': 3, 'bases': []};
    } else {
      result = pack({a: name(a), b: name(b)}, 3);
    }
    return utf8.encode(jsonEncode(result));
  }

  setUp(() {
    db = Store(NativeDatabase.memory());
    l = Drugs(db);
    sync = DrugSync(l, fetch: fetch);
    version = 1;
    broken = false;
    paths.clear();
  });
  tearDown(() async => db.close());
  test('cancel, persist, delta and preserve local data', () async {
    final first = await sync.reviewPreview();
    expect(l.data, isEmpty);
    await first.plan.apply();
    l.stars.add(a);
    l.personal[a] = {
      '模式': {'用途': '隐藏'},
    };
    l.part('notes')[a] = '私人';
    l.items[a]['本院药名'] = '院名';
    l.items[a]['字段']['用途'] = '手工';
    version = 2;
    final delta = await sync.reviewPreview();
    expect(paths.last, endsWith('review/from-1.json'));
    expect(delta.changed, 1);
    await delta.plan.apply();
    await l.load();
    expect(l.items[a]['字段']['用途'], '手工');
    expect(l.reviews[a]['字段']['用途'], '示例2');
    expect(l.items[b]['字段']['用途'], '示例1');
    expect(l.items[a]['本院药名'], '院名');
    expect(l.stars, [a]);
    expect(l.personal[a]['模式']['用途'], '隐藏');
    expect(l.part('notes')[a], '私人');
    expect((await sync.reviewPreview()).changed, 0);
    expect(restoreData({...pack(l.items, 1), 'local': l.data}), l.data);
    version = 1;
    await expectLater(sync.reviewPreview(), throwsFormatException);
  });
  test('fallback and stale preview protection', () async {
    await (await sync.reviewPreview()).plan.apply();
    version = 2;
    broken = true;
    final plan = await sync.reviewPreview();
    expect(paths.last, endsWith('review/cards.json'));
    l.stars.add(b);
    await expectLater(plan.plan.apply(), throwsFormatException);
    await (await sync.reviewPreview()).plan.apply();
    expect(l.items[b]['字段']['用途'], '示例2');
  });
  test(
    'batch excludes private data, rejects pending and stale remote',
    () async {
      await (await sync.reviewPreview()).plan.apply();
      l.config['GitHub Token'] = 'fake';
      l.items[a]['本院药名'] = '秘密';
      l.part('notes')[b] = '秘密';
      final old = {a: name(a), b: name(b)};
      int writes = 0;
      final api = DrugSync(
        l,
        http: (method, url, key, body) async {
          if (method == 'GET') {
            return {
              'sha': 'abc',
              'content': base64Encode(utf8.encode(jsonEncode(pack(old, 3)))),
            };
          }
          expect(body!['sha'], 'abc');
          final raw = utf8.decode(base64Decode(body['content']));
          expect(raw, isNot(contains('秘密')));
          expect(readPack(jsonDecode(raw)).length, 2);
          writes++;
          return {};
        },
      );
      await expectLater(api.push({a, b}), throwsFormatException);
      for (final id in [a, b]) {
        l.items[id]['审核'] = '已审核';
      }
      old[b]!['来源'] = '其他';
      await expectLater(api.push({a, b}), throwsFormatException);
      expect(writes, 0);
      old[b] = name(b);
      await api.push({a, b});
      expect(writes, 1);
      expect(l.data['lastPush'], 4);
    },
  );
  testWidgets('download, check a single card and open publication list', (
    t,
  ) async {
    t.view.physicalSize = const Size(460, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DrugHome(db, fetch: fetch)),
      ),
    );
    Future<void> tap(String text) async {
      await t.tap(find.text(text));
      await t.pumpAndSettle();
    }

    await t.pumpAndSettle();
    await tap('药库草稿 · 下载与审核 0');
    await tap('下载或更新草稿');
    await tap('确定');
    await tap('测试d:a');
    expect(find.textContaining('合成警示'), findsWidgets);
    await tap('已人工核对内容和来源');
    await tap('审核通过并保存到本机');
    await tap('批量发布已审核药物');
    await tap('全选已审核变更（1）');
    expect(find.text('发布 1 条'), findsOneWidget);
    await l.load();
    expect(l.items[a]['审核'], '已审核');
    expect(l.items[b]['审核'], '待审核');
  });
}
