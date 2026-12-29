// 格式 2 的有限声明式能力，定义在入库前完整验证，运行时不解释脚本。
part of 'definition.dart';

List<Json> optionGroups(Json d, Json q) => q['option_groups'] == null
    ? const <Json>[]
    : (q['option_groups'] as List).cast<Json>();
List<String> allowedReasons(Json q) => q['allowed_omissions'] == null
    ? reasons
    : [for (final r in q['allowed_omissions']) r['reason'] as String];
String reasonText(Json d, Json q, String reason) {
  for (final r in q['allowed_omissions'] ?? []) {
    if (r['reason'] == reason) return r['label'];
  }
  return reason;
}

List<Json> limits(Json d) => d['constraints'] == null
    ? const <Json>[]
    : (d['constraints'] as List).cast<Json>();

void validateCapabilities(Json d) {
  bool text(dynamic x) =>
      x is String && x.trim().isNotEmpty && x.length <= 2048;
  bool number(dynamic x) => x is num && x.isFinite;
  bool list(dynamic x, int min) =>
      x is List && x.length >= min && x.length <= 100;
  bool keys(dynamic x, String fields) =>
      x is Json && x.keys.every(fields.split(' ').contains);
  if (d.containsKey('rating_form')) {
    final form = d['rating_form'];
    check(
      keys(form, 'item_count scores') &&
          form['item_count'] is int &&
          form['item_count'] == d['items'].length,
      '评分项数量不符',
    );
    check(
      d['scoring_rules'] == 'sum' &&
          d['missing_value_policy'] == 'require_visible',
      '需完整求和',
    );
    final scores = form['scores'];
    if (form.containsKey('scores')) {
      check(
        list(scores, 2) &&
            scores.every((x) => x is int) &&
            scores.toSet().length == scores.length,
        '分档必须为不同整数',
      );
    }
    for (final Json q in d['items']) {
      check(
        kindOf(q) == 'single' && q['reverse'] != true && q['when'] == null,
        '需独立单选',
      );
      final options = choices(d, q);
      final labels = options.map((o) => (o['label'] as String).trim()).toSet();
      check(
        labels.length == options.length &&
            labels.every(
              (x) =>
                  RegExp('[a-zA-Z一-鿿]').hasMatch(x) &&
                  !RegExp(r'^[0-9]+\s*分$').hasMatch(x),
            ),
        '选项需不同文字说明',
      );
      if (scores != null) {
        check(
          options.length == scores.length &&
              options.map((o) => o['score']).toSet().containsAll(scores),
          '分档不符',
        );
      }
    }
  }
  if (d.containsKey('aliases')) {
    check(list(d['aliases'], 0) && d['aliases'].every(text), '搜索别名无效');
  }
  final byId = <String, Json>{for (final Json q in d['items']) q['id']: q};
  for (final q in byId.values) {
    final k = kindOf(q);
    for (final key in [
      'minimum',
      'integer_only',
      'precision',
      'scored',
      'bands',
    ]) {
      if (q.containsKey(key)) {
        check(k == 'number' || k == 'timer', '此题型不支持 $key');
      }
    }
    if (q.containsKey('maximum')) {
      check(measured(q) && number(q['maximum']), '无效数值上限');
    }
    if (['timer', 'number'].contains(k)) {
      for (final key in ['integer_only', 'scored']) {
        if (q.containsKey(key)) check(q[key] is bool, '$key 必须为布尔值');
      }
      if (q.containsKey('precision')) {
        check(
          q['precision'] is int &&
              q['precision'] >= 0 &&
              q['precision'] <= 6 &&
              q['integer_only'] != true,
          '小数位应为 0–6，不能与整数限制重复',
        );
      }
      final first = q['bands']?[0]?['min'];
      if (q.containsKey('minimum')) check(number(q['minimum']), '下限无效');
      final low = q['minimum'] ?? first;
      check(
        number(low) &&
            (first == null || low >= first) &&
            (k != 'timer' || low >= 0) &&
            (q['maximum'] == null || q['maximum'] >= low),
        '请核对数值范围',
      );
    }
    if (q.containsKey('allowed_omissions')) {
      final xs = q['allowed_omissions'];
      check(
        d['missing_value_policy'] == 'allow_incomplete' && list(xs, 1),
        '缺失策略不匹配',
      );
      final seen = <String>{};
      for (final x in xs) {
        check(
          keys(x, 'reason label effect') &&
              text(x['reason']) &&
              text(x['label']) &&
              seen.add(x['reason']) &&
              x['effect'] == 'missing',
          '缺失原因无效或重复',
        );
      }
    }
    if (q.containsKey('option_groups') || q.containsKey('on_group_change')) {
      final groups = q['option_groups'];
      check(
        k == 'single' && list(groups, 2) && q['on_group_change'] == 'clear',
        '互斥分支需在切换时清除',
      );
      final ids = <String>{}, members = <String>{};
      for (final g in groups) {
        check(
          keys(g, 'id label options') &&
              text(g['id']) &&
              text(g['label']) &&
              ids.add(g['id']) &&
              list(g['options'], 1),
          '分支配置无效',
        );
        for (final id in g['options']) {
          check(id is String && members.add(id), '分支选项重复');
        }
      }
      final opts = choices(d, q);
      check(
        opts.length == members.length &&
            opts.every((o) => members.contains(o['id'])),
        '分支必须覆盖所有选项',
      );
    }
  }
  if (d.containsKey('constraints')) {
    check(list(d['constraints'], 0), '约束列表无效');
    for (final c in d['constraints']) {
      check(
        keys(c, 'type items maximum message') &&
            c['type'] == 'sum_max' &&
            list(c['items'], 2) &&
            number(c['maximum']) &&
            (!c.containsKey('message') || text(c['message'])),
        '未知或无效的跨题约束',
      );
      final seen = <String>{};
      for (final id in c['items']) {
        check(
          id is String &&
              seen.add(id) &&
              byId.containsKey(id) &&
              measured(byId[id]!),
          '约束须引用不同的数值题',
        );
      }
    }
  }
}

String? constraintConflict(Json scale, List<Json> visible, Json answers) {
  final checks = limits(scale);
  if (checks.isEmpty) return null;
  final shown = {for (final q in visible) q['id']: q};
  for (final c in checks) {
    num sum = 0;
    var ready = true;
    for (final id in c['items']) {
      final q = shown[id];
      if (q == null || !accepts(q, answers[id])) {
        ready = false;
        break;
      }
      sum += answers[id] as num;
    }
    if (ready && sum > c['maximum']) {
      return c['message'] ?? "${c['items'].join(' + ')} 合计超过 ${c['maximum']}";
    }
  }
  return null;
}
