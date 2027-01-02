import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:lpinyin/lpinyin.dart';
import 'package:crypto/crypto.dart';

import '../store.dart';

typedef J = Map<String, dynamic>;
J copy(J a) => jsonDecode(jsonEncode(a));
String hash(Object? a) => sha256.convert(utf8.encode(jsonEncode(a))).toString();
const modes = ['常显', '重点', '展开', '隐藏'];
const meta = ['通用名', '商品名', '简称', '本院药名', '临床分类', '药理分类', '来源'];
const labels = [
  '作用靶点',
  '常用规格',
  '用途',
  '单次剂量',
  '途径',
  '频次',
  '服药时间',
  '起效时间',
  '半衰期',
  '不良',
  '禁忌',
  '联用',
  '调整',
  '特殊',
  '同类区别',
  '起始量',
  '维持量',
  '最大量',
  '负荷量',
  '疗程',
  '加减量',
  '停药',
  '疗效评估',
  '重大警示',
];
const product = ['商品名', '厂家', '剂型', '规格', '辅料', '特殊', '重大警示', '来源'];
const plan = [
  '适应证',
  '制剂',
  '单次剂量',
  '途径',
  '频次',
  '服药时间',
  '起始量',
  '维持量',
  '最大量',
  '负荷量',
  '疗程',
  '加减量',
  '疗效评估',
  '来源',
];
const category = ['名称', '维度', '关键词', '共性', '重大警示', '来源'];
const groups = ['临床分类', '药理分类'];
List<String> split(dynamic s) => '$s'
    .split(RegExp('[,，、;；\\n]'))
    .map((e) => e.trim())
    .where((e) => e.isNotEmpty)
    .toList();
List<String> cats(J d) => [
  for (final g in groups) ...split(d[g] ?? '').map((e) => '$g/$e'),
];
String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), '');
Iterable<String> names(J d) sync* {
  for (final k in meta.take(4)) {
    yield* split(d[k] ?? '');
  }
  for (final p in d['制剂'] ?? []) {
    yield* split(p['商品名'] ?? '');
  }
}

bool matches(J d, String q) =>
    [...names(d), ...cats(d), for (final p in d['制剂'] ?? []) ...p.values].any(
      (e) =>
          norm(e).contains(norm(q)) ||
          norm(PinyinHelper.getShortPinyin(e)).contains(norm(q)),
    );
void require(bool ok, [String why = '药库格式不正确']) {
  if (!ok) throw FormatException(why);
}

void strings(J m, List<String>? allowed) {
  for (final e in m.entries) {
    require(
      (allowed == null || allowed.contains(e.key)) &&
          e.key.trim().isNotEmpty &&
          e.value is String &&
          e.value.trim().isNotEmpty,
    );
  }
}

void layout(J l) {
  require(l.keys.every((k) => ['顺序', '模式'].contains(k)));
  final List a = l['顺序'] ?? [];
  require(a.every((k) => k is String) && a.toSet().length == a.length);
  strings(l['模式'] ?? {}, null);
  for (final v in (l['模式'] ?? {}).values) {
    require(modes.contains(v));
  }
}

void validateItem(String id, J d) {
  require(id.length > 2 && id.trim() == id && !id.contains('\n'));
  if (id.startsWith('t:')) {
    layout(d);
    return;
  }
  if (id.startsWith('c:')) {
    strings(d, category);
    require(
      groups.contains(d['维度']) &&
          d['名称'] != null &&
          id == 'c:${d['维度']}/${d['名称']}',
    );
    return;
  }
  require(id.startsWith('d:') && d['通用名'] != null);
  strings({...d}..removeWhere((k, v) => ['字段', '展示', '制剂', '方案'].contains(k)), [
    ...meta,
    '审核',
  ]);
  require(['待审核', '已审核', null].contains(d['审核']));
  require(
    d['审核'] != '已审核' || d['来源'] != null && d['来源'] != '模型知识 · 未核实',
    '请补充人工核对过的来源',
  );
  strings(d['字段'] ?? {}, null);
  for (final String k in (d['字段'] ?? {}).keys) {
    require(
      !RegExp(r'^(制剂|方案) [0-9]+$').hasMatch(k) && !meta.contains(k),
      '自定义字段与保留名称冲突',
    );
  }
  layout(d['展示'] ?? {});
  for (final key in ['制剂', '方案']) {
    final List rows = d[key] ?? [];
    for (final J row in rows) {
      strings(row, key == '制剂' ? product : plan);
      require(row.isNotEmpty);
    }
  }
}

J readPack(J x) {
  require(x['format'] == 1 && x['version'] is int && x['version'] >= 0);
  final J items = x['items'];
  items.forEach((k, v) => validateItem(k, v));
  return items;
}

J pack(J items, int version) => {
  'format': 1,
  'version': version,
  'items': items,
};
J fields(J d) {
  final J out = {...?d['字段']};
  for (final key in ['制剂', '方案']) {
    int i = 0;
    for (final J row in d[key] ?? []) {
      final title = '$key ${++i}';
      out[title] = row.entries
          .where((e) => e.key != '重大警示')
          .map((e) => '${e.key} ${e.value}')
          .join(' · ');
      if (row['重大警示'] != null) {
        out['重大警示 · $title'] =
            '${row['商品名'] ?? ''} ${row['厂家'] ?? ''} ${row['规格'] ?? ''} ${row['重大警示']}';
      }
    }
  }
  out.removeWhere((k, v) => v == '');
  return out;
}

bool critical(String k) => k.contains('重大警示');
J parseInput(String raw) {
  final s = raw.trim();
  if (s.startsWith('{') || s.startsWith('[')) {
    final x = jsonDecode(s);
    if (x is J && x.containsKey('format')) return readPack(x);
    return {
      for (final e in x is List ? x : [x])
        'd:${uid()}': e is String ? {'通用名': e} : e,
    };
  }
  final rows = const CsvToListConverter(
    eol: '\n',
    shouldParseNumbers: false,
  ).convert(s.replaceAll('\r', ''));
  if (rows.isEmpty) return {};
  final header = rows.first.contains('通用名');
  final keys = header
      ? rows.first.map((e) => e.toString().trim()).toList()
      : meta;
  final J result = {};
  for (final row in rows.skip(header ? 1 : 0)) {
    if (row.join().trim().isEmpty) continue;
    require(row.length <= keys.length, '请检查 CSV 列数');
    final J d = {}, f = {};
    for (var i = 0; i < row.length; i++) {
      final v = row[i].toString().trim();
      if (v.isEmpty) continue;
      (meta.contains(keys[i]) ? d : f)[keys[i]] = v;
    }
    if (f.isNotEmpty) d['字段'] = f;
    result['d:${uid()}'] = d;
  }
  return result;
}

bool nameOnly(J d) =>
    d['审核'] == '待审核' &&
    d['来源'] != null &&
    d.keys.every(const {'通用名', '商品名', '审核', '来源'}.contains);
String drugStatus(J d) => nameOnly(d) ? '待补全' : d['审核'] ?? '待审核';

class Drugs {
  final Store db;
  Drugs(this.db);
  J data = {}, config = {}, cache = {};
  J part(String k) => data.putIfAbsent(k, () => <String, dynamic>{});
  J get items => part('items');
  J get personal => part('personal');
  J get base => part('base');
  J get drafts => part('drafts');
  List get recent => data.putIfAbsent('recent', () => []);
  List get stars => data.putIfAbsent('stars', () => []);
  Iterable<String> get ids => items.keys.where((e) => e.startsWith('d:'));
  Set<String> get classes => {
    for (final id in ids) ...cats(items[id]),
    for (final id in items.keys)
      if (id.startsWith('c:')) id.substring(2),
  };
  Future<void> load() async {
    final rows = await db.rows("SELECT v FROM prefs WHERE k='drugs.v1'");
    data = rows.isEmpty ? {} : jsonDecode(rows.single['v']);
    for (final r in await db.rows('SELECT * FROM drug_device')) {
      if (r['k'] == 'config') config = jsonDecode(r['v']);
      if (r['k'] == 'cache') cache = jsonDecode(r['v']);
    }
  }

  Future<void> device(String k, J value) => db.customStatement(
    'INSERT OR REPLACE INTO drug_device VALUES(?,?)',
    [k, jsonEncode(value)],
  );
  Future<void> save() => db.pref('drugs.v1', jsonEncode(data));
  String? find(J d) {
    final n = names(d).map(norm).toSet();
    return ids
        .where((id) => names(items[id]).map(norm).any(n.contains))
        .firstOrNull;
  }

  void classify(J d) {
    for (final g in groups) {
      final set = split(d[g] ?? '').toSet();
      for (final c
          in items.keys
              .where((k) => k.startsWith('c:$g/'))
              .map((k) => k.substring(2))) {
        if (split(items['c:$c']?['关键词'] ?? '')
            .any((k) => names(d).any((n) => norm(n).contains(norm(k))))) {
          set.add(c.substring(g.length + 1));
        }
      }
      if (set.isNotEmpty) d[g] = set.join('、');
    }
  }

  int add(J incoming) {
    incoming.forEach((k, v) => validateItem(k, v));
    final lookup = ids.expand((id) => names(items[id])).map(norm).toSet();
    int count = 0;
    for (final e in incoming.entries) {
      final J d = e.value;
      if (items.containsKey(e.key)) continue;
      if (e.key.startsWith('d:')) {
        if (names(d).map(norm).any(lookup.contains)) continue;
        lookup.addAll(names(d).map(norm));
        classify(d);
      }
      items[e.key] = d;
      count++;
    }
    return count;
  }

  J effective(String id, {String? through}) {
    final J d = items[id];
    final scopes = ['*', ...cats(d).reversed, id];
    final J result = {}, mode = {};
    for (final layer in [
      <String, dynamic>{'*': d['展示']},
      <String, dynamic>{
        for (final s in scopes)
          if (items['t:$s'] != null) s: items['t:$s'],
      },
      personal,
    ]) {
      for (final s in scopes) {
        final J? l = layer[s];
        if (l != null) {
          result.addAll(l);
          mode.addAll(l['模式'] ?? {});
        }
        if (s == through) break;
      }
    }
    result['模式'] = mode;
    return result;
  }

  List<String> order(String id, J l) {
    final f = fields(items[id]);
    return <String>{
      ...?l['顺序'],
      ...labels,
      ...f.keys,
    }.where(f.containsKey).toList();
  }

  J get reviews => part('reviews');
  bool untouchedDraft(String id) =>
      items[id] != null && hash(publishable(id)) == data['draftHashes']?[id];

  // Keep public ancestry separate from the draft fingerprint.
  void stageReviews(J changes) {
    for (final e in changes.entries) {
      final id = e.key;
      final J card = e.value;
      require(
        id.startsWith('d:') &&
            card['审核'] == '待审核' &&
            card['来源'] != null &&
            !card.containsKey('本院药名') &&
            !nameOnly(card),
        '草稿内容无效',
      );
      final fingerprint = hash(card);
      if (part('seenReviews')[id] == fingerprint) continue;
      part('seenReviews')[id] = fingerprint;
      final approved = copy(card)..['审核'] = '已审核';
      if (items[id] != null && hash(publishable(id)) == hash(approved)) {
        reviews.remove(id);
        continue;
      }
      reviews[id] = copy(card);
      if (items[id] == null || part('conflicts').containsKey(id)) continue;
      final local = publishable(id);
      if (local['通用名'] != card['通用名']) continue;
      if (untouchedDraft(id) || (nameOnly(local) && hash(local) == base[id])) {
        final hospital = items[id]['本院药名'];
        items[id] = copy(card);
        if (hospital != null) items[id]['本院药名'] = hospital;
        part('draftHashes')[id] = fingerprint;
      }
    }
  }

  J incoming(J remote) {
    final J conflicts = {};
    for (final e in remote.entries) {
      final id = e.key, next = hash(e.value);
      if (next == base[id]) continue;
      if (id.startsWith('d:') &&
          !items.containsKey(id) &&
          find(e.value) != null) {
        conflicts[id] = e.value;
        continue;
      }
      if (items[id] != null &&
          hash(publishable(id)) != next &&
          hash(publishable(id)) != base[id] &&
          !(untouchedDraft(id) && e.value['审核'] == '已审核')) {
        conflicts[id] = e.value;
        continue;
      }
      accept(id, e.value);
      if (e.value['审核'] == '已审核' && reviews[id] != null) {
        final candidate = copy(reviews[id])..['审核'] = '已审核';
        if (hash(candidate) == next) reviews.remove(id);
      }
    }
    return conflicts;
  }

  void linkLocal(String local, String remote) {
    require(items[remote] == null && items[local] != null);
    items[remote] = items.remove(local);
    for (final m in [personal, part('notes')]) {
      if (m.containsKey(local)) m[remote] = m.remove(local);
    }
    for (final list in [stars, recent]) {
      final i = list.indexOf(local);
      if (i >= 0) list[i] = remote;
    }
    for (final d in drafts.values) {
      if (d['id'] == local) d['id'] = remote;
    }
    if (items.containsKey('t:$local')) {
      items['t:$remote'] = items.remove('t:$local');
    }
  }

  void accept(String id, J d) {
    final local = items[id]?['本院药名'];
    items[id] = copy(d);
    if (local != null) items[id]['本院药名'] = local;
    base[id] = hash(d);
  }

  J publishable(String id) => copy(items[id])..remove('本院药名');
  J outgoing(J remote, Iterable<String> selected) {
    final J result = {...remote};
    for (final id in selected) {
      final d = publishable(id);
      validateItem(id, d);
      if (id.startsWith('d:') && remote[id] == null) {
        final keys = names(d).map(norm).toSet();
        require(
          !result.entries.any(
            (e) =>
                e.key.startsWith('d:') &&
                names(e.value).map(norm).any(keys.contains),
          ),
          '公共药库存在同名条目，请先核对并合并',
        );
      }
      require(
        !id.startsWith('d:') ||
            d['审核'] == '已审核' ||
            nameOnly(d) && (remote[id] == null || nameOnly(remote[id])),
        '请先审核，待补全药名不能覆盖临床资料',
      );
      require(
        remote[id] == null
            ? base[id] == null
            : hash(remote[id]) == base[id] || hash(remote[id]) == hash(d),
        '远端冲突，请先下载并处理',
      );
      result[id] = d;
    }
    return result;
  }
}

// Local backups contain private state in addition to the public pack.
J restoreData(J x) {
  final items = readPack(x);
  final J data = x['local'] ?? {'items': items};
  require(hash(items) == hash(data['items']));
  for (final key in ['recent', 'stars']) {
    final List list = data[key] ?? [];
    require(list.every((id) => id is String && id.startsWith('d:')));
  }
  for (final key in ['base', 'personal', 'notes', 'drafts', 'conflicts']) {
    final J map = data[key] ?? {};
    for (final e in map.entries) {
      switch (key) {
        case 'personal':
          layout(e.value);
        case 'notes':
          require(e.value == null || e.value is String);
        case 'base':
          require(e.value is String);
        case 'drafts':
          require(
            e.value['task'] is String &&
                (e.value['id'] == null ||
                    e.value['id'] is String && e.value['id'].startsWith('d:')),
          );
          validateItem('d:draft', e.value['result']);
        case 'conflicts':
          validateItem(e.key, e.value);
      }
    }
  }
  final J reviewItems = data['reviews'] ?? {};
  for (final e in reviewItems.entries) {
    validateItem(e.key, e.value);
    require(
      e.key.startsWith('d:') &&
          e.value['审核'] == '待审核' &&
          e.value['来源'] != null &&
          e.value['本院药名'] == null,
    );
  }
  for (final k in ['seenReviews', 'draftHashes']) {
    final J values = data[k] ?? {};
    require(values.values.every((v) => v is String));
  }
  require(data['reviewVersion'] == null || data['reviewVersion'] is int);
  require(data['reviewSource'] == null || data['reviewSource'] is String);
  final List jobs = data['queue'] ?? [];
  for (final J job in jobs) {
    require(
      job['name'] is String &&
          ['识别与分类', '简要卡片', '详细卡片', '仅补缺失'].contains(job['task']) &&
          ['完成', '失败', '等待'].contains(job['state']),
    );
  }
  for (final key in ['version', 'lastPush']) {
    require(data[key] == null || data[key] is int);
  }
  return data;
}

// A future calculator must select a verified rule, never infer one from text.
abstract interface class VerifiedConversionRules {
  ({String source, String reviewer, String expression})? lookup(
    String fromProduct,
    String toProduct,
    String indication,
  );
}
