// 量表格式入口供本地导入、订阅、编辑和历史恢复共用。变更校验会影响旧定义。
import 'dart:convert';

part 'capabilities.dart';

Json editableDefinition(Json original) => jsonDecode(jsonEncode(original));

typedef Json = Map<String, dynamic>;
const maxBytes = 524288;
String versionId(Json d) => "${d['scale_id']}@${d['version']}";
String titleOf(Json d) => d['metadata']['name'];
List<Json> choices(Json d, Json q) =>
    ((q['options'] ?? d['response_options']) as List).cast<Json>();
const rules = {
  'grade': '单项分级',
  'sum': '求和',
  'mean': '每题均分',
  'max': '最高单题分',
  'dimensions_only': '仅报告维度',
};
const policies = {
  'require_visible': '全部可见题必答',
  'allow_incomplete': '允许缺失，不计算总分',
};
const reasons = ['未答', '不适用', '无法评估', '拒答', '未进行'];
Never invalid(String msg) => throw FormatException(msg);
void check(bool ok, String msg) {
  if (!ok) invalid(msg);
}

Json parseDefinition(String raw) {
  check(utf8.encode(raw).length <= maxBytes, '量表包超过 512 KiB');
  final obj = jsonDecode(raw);
  check(obj is Json, '根节点须为对象');
  validate(obj);
  return obj;
}

String canonical(Object? x) {
  if (x is Json) {
    final keys = x.keys.toList()..sort();
    return '{${keys.map((k) => "${jsonEncode(k)}:${canonical(x[k])}").join(",")}}';
  }
  if (x is List) return '[${x.map(canonical).join(",")}]';
  return jsonEncode(x);
}

void validate(Json d) {
  check(utf8.encode(jsonEncode(d)).length <= maxBytes, '量表包超过 512 KiB');
  void fields(Json obj, String allowed) {
    for (final k in obj.keys) {
      check(allowed.split(' ').contains(k), '不支持字段 $k');
    }
  }

  bool label(dynamic s) =>
      s is String && s.trim().isNotEmpty && s.length <= 2048;
  bool id(dynamic s) =>
      s is String && RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,63}$').hasMatch(s);
  bool list(dynamic x, int min, int max) =>
      x is List && x.length >= min && x.length <= max;
  final extended = d['schema_version'] == 2;
  fields(
    d,
    'schema_version scale_id version metadata language license author references disease_category dimensions response_options items scoring_rules missing_value_policy${extended ? ' constraints aliases rating_form' : ''}',
  );
  check(
    d['schema_version'] is int && (d['schema_version'] == 1 || extended),
    '不支持的量表格式或必要能力',
  );
  check(id(d['scale_id']), '量表 ID 须以字母开头，仅支持字母、数字、下划线和连字符，最长 64');
  final v = d['version'];
  check(v is int && v > 0 && v <= 2147483647, '版本必须是正整数');
  check(d['metadata'] is Json, '缺少元数据');
  final Json m = d['metadata'];
  fields(m, 'name source direction warning abbreviation duration');
  for (final k in [
    'name',
    'source',
    'direction',
    if (m.containsKey('abbreviation')) 'abbreviation',
    if (m.containsKey('duration')) 'duration',
    if (m.containsKey('warning')) 'warning',
  ]) {
    check(label(m[k]), '请填写 metadata.$k');
  }
  for (final k in ['language', 'license', 'author', 'disease_category']) {
    check(label(d[k]), '请填写 $k');
  }
  check(
    list(d['references'], 0, 100) && d['references'].every(label),
    '参考文献应为文本数组',
  );
  check(
    rules.containsKey(d['scoring_rules']) &&
        policies.containsKey(d['missing_value_policy']),
    '不支持的计分或缺失规则',
  );
  final dims = d['dimensions'];
  check(
    list(dims, 1, 128) &&
        dims.every(label) &&
        dims.toSet().length == dims.length,
    '维度为空、无效或重复',
  );
  Set<String> options(dynamic os) {
    check(list(os, 2, 100), '每组选项应有 2 至 100 项');
    final ids = <String>{};
    for (final o in os) {
      check(o is Json, '选项格式错误');
      fields(o, 'id label score');
      check(
        id(o['id']) && ids.add(o['id']) && label(o['label']),
        '选项 ID 重复或标签为空',
      );
      check(
        o['score'] is int && o['score'].abs() <= 10000,
        '选项分值应为 -10000 到 10000 的整数',
      );
    }
    return ids;
  }

  final shared = options(d['response_options']);
  final items = d['items'];
  check(list(items, 1, 256), '题目数须为 1 至 256');
  final seen = <String, Set<String>>{}, vars = <String>{}, used = <String>{};
  for (final q in items) {
    check(q is Json, '题目格式错误');
    fields(
      q,
      'id variable title dimension required when reverse options type unit bands side help maximum${extended ? ' minimum precision integer_only scored option_groups on_group_change allowed_omissions' : ''}',
    );
    final k = q['id'];
    check(id(k) && !seen.containsKey(k), '重复或无效题号 $k');
    check(id(q['variable']) && vars.add(q['variable']), '导出变量名重复或无效');
    check(label(q['title']) && dims.contains(q['dimension']), '题干或维度无效 $k');
    used.add(q['dimension']);
    check(
      q['required'] == true &&
          (!q.containsKey('reverse') || q['reverse'] is bool),
      '当前仅支持 required=true，reverse 必须是布尔值',
    );
    if (q.containsKey('when')) {
      final w = q['when'];
      check(w is Json, '条件格式错误');
      fields(w, 'id in');
      final parent = seen[w['id']];
      check(
        parent != null &&
            list(w['in'], 1, 100) &&
            w['in'].every(parent.contains),
        '条件必须引用已有前题及有效选项 $k',
      );
    }
    final kind = q['type'] ?? 'single';
    check(kinds.containsKey(kind), '未知题型');
    if (q.containsKey('help')) check(q['help'] is String, '说明须为文本');
    if (q.containsKey('side')) check(['左', '右'].contains(q['side']), '测量侧别无效');
    if (kind != 'single') check(q['reverse'] != true, '仅单选可反向');
    if (kind == 'count') {
      check(
        label(q['unit']) &&
            q['maximum'] is int &&
            q['maximum'] >= 1 &&
            q['maximum'] <= 10000,
        '请设置计数单位与正整数上限',
      );
    }
    if (['number', 'timer'].contains(kind)) {
      check(
        label(q['unit']) && (kind != 'timer' || q['unit'] == '秒'),
        '需填写单位，计时使用秒',
      );
      if (extended && q['scored'] == false) {
        check(
          !q.containsKey('bands') && q['minimum'] is num,
          '仅记录数值需要下限，不应设置计分区间',
        );
      } else {
        final b = q['bands'];
        check(list(b, 1, 100), '必须设置数值区间');
        num? prev;
        for (final band in b) {
          check(band is Json, '区间无效');
          fields(band, 'min score');
          final low = band['min'];
          check(
            low is num && low.isFinite && (prev == null || low > prev),
            '区间下限必须递增',
          );
          check(band['score'] is int && band['score'].abs() <= 10000, '区间分值无效');
          prev = low;
        }
      }
    }
    final ids = q.containsKey('options') ? options(q['options']) : shared;
    // 只把前置单选题的选项暴露给后续 when，避免前向引用和多选歧义。
    seen[k] = kind == 'single' ? ids : <String>{};
  }
  if (isGrade(d)) {
    check(
      items.length == 1 &&
          kindOf(items.first) == 'single' &&
          items.first['reverse'] != true &&
          choices(d, items.first).every((o) => o['score'] == 0),
      '分级仅支持一道单选题，等级写在选项文字中，各选项分值设为 0',
    );
  }
  check(used.length == dims.length, '存在未使用的维度');
  if (extended) validateCapabilities(d);
}

const kinds = {
  'single': '单选',
  'multi': '多选求和',
  'number': '数值',
  'timer': '秒表',
  'count': '整数计数',
  'text': '文本',
  'date': '日期',
};
String kindOf(Json q) => q['type'] ?? 'single';
bool measured(Json q) => ['number', 'timer', 'count'].contains(kindOf(q));
String prompt(Json q) =>
    "${q['side'] == null ? '' : '${q['side']}侧 · '}${q['title']}";
String explain(Json d, Json q) {
  final k = kindOf(q);
  return [
    if (q['help'] != null) q['help'],
    if (isGrade(d))
      choices(d, q).map((o) => o['label']).join('\n')
    else if (k == 'count')
      "填写 0 至 ${q['maximum']} 的整数，单位为${q['unit']}，按实际数量计分"
    else if (q['scored'] == false)
      '仅记录，不计分 · ${measurementHint(q)}'
    else if (measured(q))
      "${measurementHint(q)} · 按达到的最高下限计分。${(q['bands'] as List).map((b) => "≥${b['min']} → ${b['score']} 分").join('，')}"
    else if (['text', 'date'].contains(k))
      '仅记录，不计分'
    else
      "${k == 'multi'
          ? '多选求和 · '
          : q['reverse'] == true
          ? '反向，以下为原始分 · '
          : ''}${choices(d, q).map((o) => "${o['label']} (${o['score']})").join(' / ')}",
  ].join('\n');
}

String measurementHint(Json q) => [
  '单位 ${q["unit"]}',
  '下限 ${q["minimum"] ?? q["bands"]?[0]?["min"] ?? 0}',
  if (q['maximum'] != null) '上限 ${q["maximum"]}',
  if (q['integer_only'] == true) '仅整数',
  if (q['precision'] != null) '最多 ${q["precision"]} 位小数',
].join(' · ');

bool accepts(Json q, dynamic value) {
  if (value == null) return false;
  if (kindOf(q) == 'count') {
    return value is int && value >= 0 && value <= q['maximum'];
  }
  if (measured(q)) {
    if (value is! num ||
        !value.isFinite ||
        value < (q['minimum'] ?? q['bands'][0]['min']) ||
        (kindOf(q) == 'timer' && value < 0) ||
        (q['maximum'] is num && value > q['maximum']) ||
        (q['integer_only'] == true && value != value.truncateToDouble())) {
      return false;
    }
    final p = q['precision'];
    return p == null || value == num.tryParse(value.toStringAsFixed(p));
  }
  if (kindOf(q) == 'multi') {
    return value is List &&
        value.isNotEmpty &&
        value.toSet().length == value.length;
  }
  if (kindOf(q) == 'date') {
    return value is String &&
        value.length == 10 &&
        DateTime.tryParse(value)?.toIso8601String().substring(0, 10) == value;
  }
  if (kindOf(q) == 'text') return value is String && value.trim().isNotEmpty;
  return true;
}

bool isGrade(Json d) => d['scoring_rules'] == 'grade';
String? gradeLabel(Json result) {
  final label = result['items'].first['label'] as String?;
  return label?.split(' · ').first;
}
