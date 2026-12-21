import 'dart:convert';

import 'definition.dart';
export 'definition.dart';

class Session {
  final Json data;
  Session(this.data);
  factory Session.start(Json d) => Session({
    'scale': d,
    'engine': 2,
    'answers': <String, dynamic>{},
    'notes': <String, dynamic>{},
    'index': 0,
  });
  Json get scale => data['scale'];
  Json get answers => data['answers'];
  Json get notes => data['notes'];
  Json get omissions => data['omissions'] ??= <String, dynamic>{};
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
      visible.where((q) => answers[q['id']] == null).toList();
  bool get canSubmit =>
      missing.isEmpty ||
      (scale['missing_value_policy'] == 'allow_incomplete' &&
          missing.length < visible.length &&
          missing.every((q) => reasons.contains(omissions[q['id']])));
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
      final choice = shown ? answers[id] : null;
      final os = choices(scale, q);
      final option = choice == null
          ? null
          : os.singleWhere((o) => o['id'] == choice);
      final int? raw = option?['score'];
      int? score = raw;
      if (raw != null) {
        if (q['reverse'] == true) {
          final values = os.map((v) => v['score'] as int).toList()..sort();
          score = values.first + values.last - raw;
        }
        points.add(score!);
        sums[dim] = (sums[dim] ?? 0) + score;
      } else if (shown) {
        blocked.add(dim);
      }
      rows.add({
        'id': id,
        'variable': q['variable'],
        'title': q['title'],
        'dimension': dim,
        'option': choice,
        'label': option?['label'],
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
    final complete = blocked.isEmpty;
    final sum = points.fold<int>(0, (a, b) => a + b);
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
        for (final d in scale['dimensions'])
          d: blocked.contains(d) ? null : sums[d],
      },
      'total': total,
    };
  }

  String encode({bool submit = false}) {
    if (submit && !canSubmit) throw StateError('尚有未答题或缺失原因');
    return jsonEncode({...data, if (submit) 'result': calculate()});
  }
}
