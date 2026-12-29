import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/definition.dart';

void main() {
  test('文献随文件复制，修改副本不影响来源', () {
    final scales = jsonDecode(File('assets/starter.json').readAsStringSync());
    for (final scale in scales) {
      final d = editableDefinition(scale);
      d['scale_id'] = 'renamed';
      expect(
        d['references'].last,
        contains('https://pubmed.ncbi.nlm.nih.gov/'),
      );
      d['references'].clear();
      validate(d);
      expect(scale['references'], isNotEmpty);
    }
  });
}
