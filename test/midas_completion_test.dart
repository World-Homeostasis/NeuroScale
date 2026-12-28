import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/definition.dart';
import 'package:neuroscale/session.dart';

void main() {
  Json midas(int version) => {
        'schema_version': 1,
        'scale_id': 'ns_midas',
        'version': version,
        'metadata': {
          'name': 'MIDAS 测试',
          'source': '测试',
          'direction': '测试',
        },
        'language': 'zh-CN',
        'license': '测试',
        'author': 'NeuroScale',
        'references': <String>[],
        'disease_category': '头痛',
        'dimensions': ['合计'],
        'response_options': [
          {'id': 'no', 'label': '否', 'score': 0},
          {'id': 'yes', 'label': '是', 'score': 1},
        ],
        'items': [
          for (final id in ['d1', 'd2', 'd3', 'd4', 'd5'])
            {
              'id': id,
              'variable': id,
              'title': id,
              'dimension': '合计',
              'required': true,
              'type': 'count',
              'unit': '天',
              'maximum': 92,
            },
        ],
        'scoring_rules': 'sum',
        'missing_value_policy': 'require_visible',
      };

  test('completed MIDAS v2 still checks paired day conflicts', () {
    for (final version in [1, 2]) {
      final d = midas(version);
      validate(d);
      final s = Session.start(d)
        ..answers.addAll({'d1': 60, 'd2': 40, 'd3': 1, 'd4': 1, 'd5': 1});
      expect(s.conflict, isNotNull);
      expect(s.canSubmit, isFalse);
      s.answers['d2'] = 30;
      s.answers['d3'] = 60;
      s.answers['d4'] = 40;
      expect(s.conflict, contains('家务'));
      s.answers['d4'] = 30;
      expect(s.conflict, isNull);
      expect(s.canSubmit, isTrue);
    }
  });
}
