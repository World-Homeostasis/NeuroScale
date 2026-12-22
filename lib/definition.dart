import 'dart:convert';

typedef Json = Map<String, dynamic>;
const maxBytes = 524288;
String versionId(Json d) => "${d['scale_id']}@${d['version']}";
String titleOf(Json d) => d['metadata']['name'];
List<Json> choices(Json d, Json q) =>
    ((q['options'] ?? d['response_options']) as List).cast<Json>();
const rules = {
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
  fields(
    d,
    'schema_version scale_id version metadata language license author references disease_category dimensions response_options items scoring_rules missing_value_policy',
  );
  check(d['schema_version'] is int && d['schema_version'] == 1, '仅支持格式版本 1');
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
    fields(q, 'id variable title dimension required when reverse options');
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
    seen[k] = q.containsKey('options') ? options(q['options']) : shared;
  }
  check(used.length == dims.length, '存在未使用的维度');
}
