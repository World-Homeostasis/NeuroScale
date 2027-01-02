import 'package:neuroscale/main.dart' as app;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;

import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart' hide matches;
import 'package:material_ui/material_ui.dart';
import 'package:neuroscale/drugs/library.dart';
import 'package:neuroscale/drugs/services.dart';
import 'package:neuroscale/drugs/screens.dart' show DrugHome;
import 'package:neuroscale/store.dart';
import 'package:sqlite3/sqlite3.dart';

class FakeAI implements Provider {
  int calls = 0;
  @override
  Future<J> complete(String system, String input) async {
    calls++;
    expect(input, isNot(contains('个人备注')));
    return {
      '通用名': '测试甲',
      '审核': '已审核',
      '字段': {'用途': '草稿', '禁忌': '无依据'},
    };
  }
}

class BatchModel implements Provider {
  @override
  Future<J> complete(String system, String input) async => {
    for (final name in jsonDecode(input))
      name: {
        '通用名': name,
        '药理分类': '合成',
        '字段': {'用途': '不应接收'},
      },
  };
}

void main() {
  late Store db;
  late Drugs l;
  setUp(() {
    db = Store(NativeDatabase.memory());
    l = Drugs(db);
  });
  tearDown(() async {
    await db.close();
  });
  test('v3 migration and portable snapshot', () async {
    final dir = Directory.systemTemp.createTempSync();
    final file = File('${dir.path}/drug.db');
    final before = openStore(file);
    await before.pref('mode', 'dark');
    await before.close();
    final raw = sqlite3.open(file.path);
    raw.execute('DROP TABLE drug_device; PRAGMA user_version=3');
    raw.close();
    final after = openStore(file);
    final model = Drugs(after);
    await model.load();
    await model.device('config', {'API Key': 'fixture-secret'});
    model.add(parseInput('测试甲'));
    await model.save();
    final snap = await after.snapshot();
    expect(jsonEncode(snap), isNot(contains('fixture-secret')));
    await db.restore(snap);
    await l.load();
    expect(l.ids.length, 1);
    expect(
      (await db.rows("SELECT v FROM prefs WHERE k='mode'")).single['v'],
      'dark',
    );
    await after.close();
    dir.deleteSync(recursive: true);
  });
  test('import match classification and pinyin', () {
    l.items['c:临床分类/甲类'] = {'维度': '临床分类', '名称': '甲类', '关键词': '测试'};
    expect(l.add(parseInput('通用名,商品名,本院药名\r\n测试甲,样品,院内甲\r\n样品,乙,丙')), 1);
    final d = l.items[l.ids.single];
    for (final q in ['csj', '样品', '院内甲', '甲类']) {
      expect(matches(d, q), isTrue);
    }
    expect(l.add(parseInput('["测试甲","测试乙"]')), 1);
    expect(
      () => readPack(
        pack({
          'd:x': {
            '通用名': '甲',
            '字段': {'说明': 2},
          },
        }, 1),
      ),
      throwsFormatException,
    );
  });
  test('priority, missing-only and critical', () {
    final J d = {
      '通用名': '测试甲',
      '药理分类': '甲',
      '字段': {'用途': '人工', '重大警示': '提示'},
      '展示': {
        '模式': {'用途': '常显'},
      },
    };
    l.items['d:x'] = d;
    l.personal['*'] = {
      '模式': {'用途': '隐藏', '联用': '隐藏'},
    };
    expect(l.effective('d:x')['模式']['用途'], '隐藏');
    l.personal['药理分类/甲'] = {
      '模式': {'用途': '展开'},
    };
    expect(l.effective('d:x')['模式']['用途'], '展开');
    l.personal['d:x'] = {
      '模式': {'用途': '重点'},
    };
    final x = l.effective('d:x');
    expect(x['模式']['用途'], '重点');
    final next = mergeDraft(d, {
      '字段': {'用途': '草稿', '联用': '隐藏', '重大警示': '补充'},
      '来源': '测试',
    }, x);
    expect(next['字段'], {'用途': '人工', '重大警示': '提示\n补充'});
  });
  test('sync conflict and local preferences', () async {
    const id = 'd:one';
    final J a = {'通用名': '甲', '审核': '已审核', '来源': '合成'};
    l.incoming({id: a});
    l.stars.add(id);
    l.items[id]['本院药名'] = '内部';
    l.items[id]['简称'] = '本地';
    final remote = {
      id: {...a, '简称': '远端'},
    };
    expect(l.incoming(remote), contains(id));
    expect(() => l.outgoing(remote, [id]), throwsFormatException);
    l.accept(id, remote[id]!);
    expect(l.stars, [id]);
    expect(l.items[id]['本院药名'], '内部');
    l.config['GitHub Token'] = 'fake';
    await DrugSync(
      l,
      http: (method, url, key, body) async {
        if (method == 'GET') {
          return {
            'sha': 'sha1',
            'content': base64Encode(utf8.encode(jsonEncode(pack(remote, 1)))),
          };
        }
        expect(body!['sha'], 'sha1');
        expect(
          utf8.decode(base64Decode(body['content'])),
          isNot(contains('内部')),
        );
        return {};
      },
    ).push({id});
    expect(l.data['lastPush'], 2);
  });
  test('AI drafts cached, unsafe input blocked', () async {
    final fake = FakeAI();
    final ai = DrugAI(l, model: fake);
    final a = await ai.run('测试甲', '详细卡片');
    expect(a['审核'], '待审核');
    expect(a['字段'], isNot(contains('禁忌')));
    await ai.run('测试甲', '详细卡片');
    expect(fake.calls, 1);
    await expectLater(ai.run('患者 住院号', '详细卡片'), throwsFormatException);
  });
  test('batch strips extra fields and validates backup metadata', () async {
    final result = await DrugAI(
      l,
      model: BatchModel(),
    ).classifyBatch(['甲', '乙']);
    expect(result.length, 2);
    expect(result['甲']['审核'], '待审核');
    expect(result['甲'].containsKey('字段'), false);
    l.add(parseInput('甲'));
    l.stars.add(l.ids.first);
    final x = {...pack(l.items, 0), 'local': l.data};
    expect(restoreData(copy(x))['stars'], l.stars);
    l.personal['*'] = {
      '模式': {'用途': '非法'},
    };
    expect(() => restoreData(x), throwsFormatException);
  });
  test('Pages incremental and full fallback', () async {
    int v = 1, full = 0, patch = 0;
    final sync = DrugSync(
      l,
      fetch: (url, max) async {
        if (url.endsWith('head.json')) {
          return utf8.encode(
            jsonEncode({
              'version': v,
              'bases': [v - 1],
            }),
          );
        }
        final x = pack({
          'd:x': {'通用名': '甲', '简称': 'v$v'},
        }, v);
        if (url.contains('from-')) {
          patch++;
          if (v == 3) throw const FormatException();
          x['base'] = v - 1;
        } else {
          full++;
        }
        return utf8.encode(jsonEncode(x));
      },
    );
    await sync.pull();
    v++;
    await sync.pull();
    expect(full, 1);
    expect(l.items['d:x']['简称'], 'v2');
    v++;
    await sync.pull();
    expect(full, 2);
    expect(patch, 2);
  });
  test('compatible request and model switching', () async {
    final model = Compatible(
      {'模型': '示例', 'Base URL': 'https://example.org/v1/', 'API Key': 'fake'},
      http: (method, url, key, body) async {
        expect(url, 'https://example.org/v1/chat/completions');
        expect(key, 'fake');
        expect(body!['model'], '示例');
        return {
          'choices': [
            {
              'message': {'content': '{"ok":true}'},
            },
          ],
        };
      },
    );
    expect((await model.complete('测试', '测试'))['ok'], true);
  });
  test('hidden preparation keeps prior facts and new alert', () {
    final merged = mergeDraft(
      {
        '通用名': '测试',
        '制剂': [
          {'厂家': '旧'},
        ],
      },
      {
        '通用名': '测试',
        '来源': '合成',
        '制剂': [
          {'厂家': '新', '重大警示': '合成警示'},
        ],
      },
      {
        '模式': {'制剂 1': '隐藏'},
      },
    );
    expect(merged['制剂'][0]['厂家'], '旧');
    expect(merged['字段']['重大警示'], '新 合成警示');
  });
  test('link duplicate IDs preserves private state', () {
    l.items['d:local'] = {'通用名': '测试甲'};
    l.stars.add('d:local');
    l.personal['d:local'] = {
      '顺序': ['用途'],
    };
    final conflict = l.incoming({
      'd:public': {'通用名': '测试甲'},
    });
    expect(conflict, contains('d:public'));
    l.linkLocal('d:local', 'd:public');
    expect(l.stars, ['d:public']);
    expect(l.personal['d:public']['顺序'], ['用途']);
  });
  test('preview does not advance cursor or overwrite local edits', () async {
    final J old = {'通用名': '甲'};
    l.accept('d:a', old);
    l.accept('d:b', {'通用名': '乙'});
    l.items['d:b']['简称'] = '本地';
    l.stars.add('d:b');
    l.personal['*'] = {
      '模式': {'用途': '展开'},
    };
    final raw = utf8.encode(
      jsonEncode(
        pack({
          'd:a': {...old, '简称': '更新'},
          'd:b': {'通用名': '乙', '简称': '冲突'},
          'd:c': {'通用名': '丙'},
          't:*': <String, dynamic>{},
        }, 3),
      ),
    );
    final sync = DrugSync(l, fetch: (_, _) async => raw);
    final before = copy(l.data);
    final plan = await sync.preview();
    expect(l.data, before);
    expect(
      (plan.added, plan.updated, plan.conflicts, plan.other),
      (1, 1, 1, 1),
    );
    await plan.apply();
    await l.load();
    expect(l.items['d:b']['简称'], '本地');
    expect(l.items['d:a']['简称'], '更新');
    expect(l.part('conflicts')['d:b']['简称'], '冲突');
    expect(l.stars, ['d:b']);
    expect(l.personal, before['personal']);
    expect(l.data['version'], 3);
    await expectLater(plan.apply(), throwsFormatException);
  });
  test('only pending names with sources can bypass clinical review', () {
    final J d = {'通用名': '甲', '商品名': '样品', '审核': '待审核', '来源': '示例'};
    l.items['d:x'] = d;
    expect(l.outgoing({}, ['d:x']), contains('d:x'));
    expect(drugStatus(d), '待补全');
    d['字段'] = {'联用': '测试'};
    expect(() => l.outgoing({}, ['d:x']), throwsFormatException);
  });
  testWidgets(
    'homepage import requires confirmation and supports cancellation',
    (t) async {
      final raw = utf8.encode(
        jsonEncode(
          pack({
            'd:a': {'通用名': '测试甲', '审核': '待审核', '来源': '示例'},
          }, 3),
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DrugHome(db, fetch: (_, _) async => raw)),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('从药库导入'));
      await t.pumpAndSettle();
      expect(find.textContaining('新增 1 种'), findsOneWidget);
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(find.text('测试甲'), findsNothing);
      await t.tap(find.text('从药库导入'));
      await t.pumpAndSettle();
      await t.tap(find.text('确认导入'));
      await t.pumpAndSettle();
      expect(find.text('测试甲'), findsOneWidget);
      expect(find.text('待补全'), findsOneWidget);
    },
  );
  testWidgets('open drug tab, import, search, return to scales', (t) async {
    app.db = db;
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const ProviderScope(child: app.App()));
    await t.pumpAndSettle();
    await t.tap(find.text('计算'));
    await t.pumpAndSettle();
    expect(find.text('临床计算'), findsOneWidget);
    expect(find.text('肌酐清除率'), findsOneWidget);
    await t.tap(find.text('药物'));
    await t.pumpAndSettle();
    expect(find.text('药物速查'), findsOneWidget);
    await t.tap(find.text('批量导入'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), '测试甲\n测试乙\n测试甲');
    await t.tap(find.text('导入本机'));
    await t.pumpAndSettle();
    expect(find.text('测试甲'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'csj');
    await t.pumpAndSettle();
    expect(find.text('测试乙'), findsNothing);
    expect(find.text('测试甲'), findsOneWidget);
    await t.tap(find.text('量表'));
    await t.pumpAndSettle();
    expect(find.text('量表库'), findsOneWidget);
  });
  testWidgets('audit: open methylprednisolone from drug detail', (t) async {
    l.items['d:mp'] = {'通用名': '甲泼尼龙'};
    await t.runAsync(() async {
      await l.save();
    });
    await t.pumpWidget(MaterialApp(home: Scaffold(body: DrugHome(db))));
    await t.pumpAndSettle();
    await t.tap(find.text('甲泼尼龙'));
    await t.pumpAndSettle();
    await t.tap(find.text('糖皮质激素等效'));
    await t.pumpAndSettle();
    expect(find.text('原药 · 甲泼尼龙'), findsOneWidget);
    await t.enterText(find.byType(TextField), '4');
    await t.pumpAndSettle();
    expect(find.textContaining('氢化可的松　20 mg'), findsOneWidget);
    await t.tap(find.byTooltip('清空'));
    await t.pumpAndSettle();
    expect(find.text('原药 · 甲泼尼龙'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('search, open, critical alert despite hidden mode, undo', (
    t,
  ) async {
    l.items['d:1'] = {
      '通用名': '测试甲',
      '字段': {'重大警示': '合成提示', '用途': '示例'},
      '展示': {
        '模式': {'重大警示': '隐藏'},
      },
    };
    await t.runAsync(() async {
      await l.save();
    });
    await t.pumpWidget(MaterialApp(home: Scaffold(body: DrugHome(db))));
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    await t.tap(find.text('测试甲'));
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect(find.textContaining('合成提示'), findsOneWidget);
    await t.tap(find.text('编辑展示'));
    await t.pumpAndSettle();
    await t.tap(find.text('当前药物'));
    await t.pumpAndSettle();
    await t.tap(find.text('撤销本次'));
    await t.pumpAndSettle();
    expect(find.text('示例'), findsOneWidget);
  });
}
