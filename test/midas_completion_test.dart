import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/session.dart';

void main() {
  Json midas(int version) => {
    'schema_version': 1,
    'scale_id': 'ns_midas',
    'version': version,
    'metadata': {'name': 'MIDAS 测试', 'source': '测试', 'direction': '测试'},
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

  test('ID alone does not grant legacy scoring behavior', () {
    expect(limits(midas(2)), isEmpty);
  });
  test('constraints follow the definition across identities', () {
    final v2 = File('../NeuroScale-Library/scales/ns_midas/4.json');
    final Json v1 = (jsonDecode(
      File('assets/common.json').readAsStringSync(),
    ) as List).singleWhere((e) => e['scale_id'] == 'ns_midas');
    for (final d in [
      {...v1, 'scale_id': 'anonymous'},
      if (v2.existsSync()) parseDefinition(v2.readAsStringSync()),
    ]) {
      validate(d);
      final s = Session.start(d)
        ..answers.addAll({
          if (d['items'].length == 7) ...{'d6': 1, 'd7': 1},
          'd1': 60,
          'd2': 40,
          'd3': 1,
          'd4': 1,
          'd5': 1,
        });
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
