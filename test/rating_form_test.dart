import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:neuroscale/session.dart';

void main() {
  final library = Directory('../NeuroScale-Library/scales');
  test('目录分部文件改名后仍能校验与计分', () {
    var tested = 0;
    for (final file
        in library
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))) {
      final d = parseDefinition(file.readAsStringSync());
      if (d['rating_form'] == null) continue;
      d['scale_id'] = 'sample';
      d['metadata']['name'] = 'sample';
      validate(d);
      final s = Session.start(d);
      var total = 0;
      for (final Json q in d['items']) {
        final option = choices(d, q).last;
        s.answers[q['id']] = option['id'];
        total += option['score'] as int;
      }
      expect(s.calculate()['total'], total);
      tested++;
    }
    expect(tested, greaterThan(0));
  }, skip: !library.existsSync());
  for (final count in [7, 19]) {
    test('$count 项独立计分和选项说明校验', () {
      final Json d = jsonDecode(
        File('assets/demo.scale.json').readAsStringSync(),
      );
      d['scale_id'] = 'anonymous';
      d['schema_version'] = 2;
      d['rating_form'] = {
        'item_count': count,
        'scores': [0, 1, 2, 3, 4],
      };
      d['dimensions'] = ['示例'];
      d['response_options'] = [
        for (var n = 0; n < 5; n++)
          {'id': 'a$n', 'score': n, 'label': '示例中有 $n 块图形'},
      ];
      d['items'] = [
        for (var i = 0; i < count; i++)
          {
            'id': 'i$i',
            'variable': 'i$i',
            'title': '图形 $i',
            'dimension': '示例',
            'required': true,
          },
      ];
      d['scoring_rules'] = 'sum';
      d['missing_value_policy'] = 'require_visible';
      validate(d);
      final session = Session.start(d);
      for (final q in d['items']) {
        session.answers[q['id']] = 'a4';
      }
      expect(session.calculate()['total'], count * 4);
      d['response_options'][0]['label'] = '0 分';
      expect(() => validate(d), throwsFormatException);
      d['response_options'][0]['label'] = '不同的说明';
      d['response_options'][0]['score'] = 5;
      expect(() => validate(d), throwsFormatException);
      d['response_options'][0]['score'] = 0;
      validate(d);
      d['items'].removeLast();
      expect(() => validate(d), throwsFormatException);
    });
  }
}
