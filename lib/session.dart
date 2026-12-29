// 会话保存原始答案，按当前可见题独立计算结果。提交后读取保存的快照。
import 'dart:convert';

import 'definition.dart';
export 'definition.dart';

class Session {
  final Json data;
  Session(this.data);
  factory Session.start(Json d, {bool whole = true}) => Session({
    'scale': d,
    'engine': d['schema_version'] == 2 ? 4 : 3,
    'answers': <String, dynamic>{},
    'notes': <String, dynamic>{},
    'index': 0,
    'compact': whole,
  });
  Json get scale => data['scale'];
  Json get answers => data['answers'];
  Json get notes => data['notes'];
  Json get omissions => data['omissions'] ??= <String, dynamic>{};
  // 被隐藏的父题即使留有答案也不能激活子题，恢复可见时仍能找回旧答案。
  List<Json> get visible {
    final active = <String>{};
    return (scale['items'] as List).cast<Json>().where((q) {
      final w = q['when'];
      if (w != null &&
          (!active.contains(w['id']) || !w['in'].contains(answers[w['id']]))) {
        return false;
      }
      return active.add(q['id']);
    }).toList();
  }

  List<Json> get missing =>
      visible.where((q) => !accepts(q, answers[q['id']])).toList();
  String? get conflict => constraintConflict(scale, visible, answers);
  String? group(Json q) {
    final value = answers[q['id']];
    if (value != null) {
      for (final g in optionGroups(scale, q)) {
        if (g['options'].contains(value)) return g['id'];
      }
    }
    return legacyMeal(scale, q) ? data['mealBranch'] : data['groups']?[q['id']];
  }

  void switchGroup(Json q, String next) {
    if (group(q) == next) return;
    check(optionGroups(scale, q).any((g) => g['id'] == next), '未知分支');
    answers.remove(q['id']);
    omissions.remove(q['id']);
    if (legacyMeal(scale, q)) {
      data['mealBranch'] = next;
    } else {
      (data['groups'] ??= <String, dynamic>{})[q['id']] = next;
    }
  }

  bool get canSubmit {
    final unanswered = missing;
    return conflict == null &&
        (unanswered.isEmpty ||
            (scale['missing_value_policy'] == 'allow_incomplete' &&
                unanswered.length < visible.length &&
                unanswered.every(
                  (q) =>
                      answers[q['id']] == null &&
                      allowedReasons(q).contains(omissions[q['id']]),
                )));
  }

  Json calculate() {
    if (!rules.containsKey(scale['scoring_rules']) ||
        !policies.containsKey(scale['missing_value_policy'])) {
      invalid('未知计分规则');
    }
    final rows = <Json>[], points = <int>[];
    final active = visible.toSet(), blocked = <String>{};
    final sums = <String, int>{};
    for (final Json q in scale['items']) {
      final id = q['id'], dim = q['dimension'];
      final shown = active.contains(q);
      final choice = shown && accepts(q, answers[id]) ? answers[id] : null;
      final os = choices(scale, q);
      final k = kindOf(q);
      int? raw, score;
      String? label;
      if (choice != null) {
        if (k == 'count') {
          raw = choice;
          label = "$choice ${q['unit']}";
        } else if (measured(q)) {
          if (q['scored'] != false) {
            raw = (q['bands'] as List).lastWhere(
              (r) => choice >= r['min'],
            )['score'];
          }
          label = "$choice ${q['unit']}";
        } else if (k == 'multi') {
          final picked = os.where((o) => choice.contains(o['id'])).toList();
          check(picked.length == choice.length, '存在未知选项');
          raw = picked.fold<int>(0, (a, o) => a + (o['score'] as int));
          label = picked.map((o) => o['label']).join('、');
        } else if (k == 'single') {
          final o = os.singleWhere((o) => o['id'] == choice);
          if (!isGrade(scale)) raw = o['score'];
          label = o['label'];
        } else {
          label = choice;
        }
      }
      score = raw;
      // 零分进入统计。只有可见而无有效答案的题目会阻断对应维度。
      if (raw != null) {
        if (q['reverse'] == true) {
          final values = os.map((v) => v['score'] as int).toList()..sort();
          score = values.first + values.last - raw;
        }
        points.add(score!);
        sums[dim] = (sums[dim] ?? 0) + score;
      } else if (shown && choice == null) {
        blocked.add(dim);
      }
      rows.add({
        'id': id,
        'variable': q['variable'],
        'title': prompt(q),
        'type': k,
        'unit': q['unit'],
        'side': q['side'],
        'measurement': measured(q) ? choice : null,
        'dimension': dim,
        'option': choice,
        'label': label,
        'raw': raw,
        'score': score,
        'note': shown ? notes[id] : null,
        'reason': !shown
            ? '条件跳过'
            : choice == null
            ? (data['omissions']?[id] ?? '未答')
            : null,
      });
    }
    final valid = conflict == null;
    final complete = blocked.isEmpty && valid;
    final sum = points.fold<int>(0, (a, b) => a + b);
    // 分级和仅维度不产生数值总分，均值分母只计入实际有分值的题。
    final num? total = !complete || points.isEmpty
        ? null
        : switch (scale['scoring_rules']) {
            'sum' => sum,
            'mean' => double.parse((sum / points.length).toStringAsFixed(2)),
            'max' => points.reduce((a, b) => a > b ? a : b),
            _ => null,
          };
    return {
      'items': rows,
      'complete': complete,
      'dimensions': {
        if (!isGrade(scale))
          for (final d in scale['dimensions'])
            d: blocked.contains(d) || !valid ? null : sums[d],
      },
      'total': total,
    };
  }

  String encode({bool submit = false}) {
    if (submit && !canSubmit) throw StateError('尚有未答题或缺失原因');
    return jsonEncode({...data, if (submit) 'result': calculate()});
  }
}
