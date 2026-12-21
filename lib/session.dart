import 'dart:convert';

typedef Json = Map<String, dynamic>;

class Session {
  final Json data;
  Session(this.data);
  factory Session.start(Json scale) => Session({
    'scale': scale,
    'engine': 1,
    'answers': <String, dynamic>{},
    'notes': <String, dynamic>{},
    'index': 0,
  });
  Json get scale => data['scale'];
  Json get answers => data['answers'];
  Json get notes => data['notes'];
  List<Json> get visible => (scale['items'] as List).cast<Json>().where((q) {
    final w = q['when'];
    return w == null || w['in'].contains(answers[w['id']]);
  }).toList();
  List<Json> get options => (scale['response_options'] as List).cast<Json>();
  List<Json> get missing =>
      visible.where((q) => answers[q['id']] == null).toList();
  Json calculate() {
    if (scale['scoring_rules'] != 'sum' ||
        scale['missing_value_policy'] != 'require_visible') {
      throw FormatException('未知计分规则');
    }
    final rows = <Json>[];
    final sums = <String, int>{};
    for (final q in scale['items']) {
      final id = q['id'];
      final active = visible.contains(q);
      final choice = active ? answers[id] : null;
      final option = choice == null
          ? null
          : options.singleWhere((o) => o['id'] == choice);
      final int? score = option?['score'];
      if (score != null) {
        sums.update(q['dimension'], (v) => v + score, ifAbsent: () => score);
      }
      rows.add({
        'id': id,
        'variable': q['variable'],
        'title': q['title'],
        'option': choice,
        'label': option?['label'],
        'score': score,
        'note': active ? notes[id] : null,
        'reason': !active
            ? '条件跳过'
            : choice == null
            ? '未答'
            : null,
      });
    }
    return {
      'items': rows,
      'dimensions': missing.isEmpty ? sums : null,
      'total': missing.isEmpty
          ? sums.values.fold<int>(0, (a, b) => a + b)
          : null,
    };
  }

  String encode({bool submit = false}) {
    if (submit && missing.isNotEmpty) throw StateError('尚有未答题');
    return jsonEncode({...data, if (submit) 'result': calculate()});
  }
}
