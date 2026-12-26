import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/parkinson.dart';
import 'package:neuroscale/session.dart';

void main() {
  test('分部编号互不覆盖', () {
    expect(parkinsonParts.map((p) => p.id).toSet(), hasLength(8));
  });
  for (final part in parkinsonParts.where((p) => p.number == 3)) {
    test('${part.name} 独立计分和选项说明校验', () {
      final Json d = jsonDecode(
        File('assets/demo.scale.json').readAsStringSync(),
      );
      d['scale_id'] = part.id;
      d['dimensions'] = ['示例'];
      d['response_options'] = [
        for (var n = 0; n < 5; n++)
          {'id': 'a$n', 'score': n, 'label': '示例中有 $n 块图形'},
      ];
      d['items'] = [
        for (var i = 0; i < part.count; i++)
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
      part.verify(d);
      final session = Session.start(d);
      for (final q in d['items']) {
        session.answers[q['id']] = 'a4';
      }
      expect(session.calculate()['total'], part.series == 'UPDRS' ? 108 : 132);
      d['response_options'][0]['label'] = '0 分';
      expect(() => part.verify(d), throwsFormatException);
      d['items'].removeLast();
      expect(() => part.verify(d), throwsFormatException);
    });
  }
}
