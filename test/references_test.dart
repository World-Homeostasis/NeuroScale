import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/references.dart';

void main() {
  test('内置量表可离线查阅文献，编辑新版不自动套用内置引文', () {
    final scales = jsonDecode(File('assets/starter.json').readAsStringSync());
    for (final scale in scales) {
      expect(
        relatedReading(scale).single,
        contains('https://pubmed.ncbi.nlm.nih.gov/'),
      );
      expect(
        relatedReading({...scale as Map<String, dynamic>, 'version': 3}),
        isEmpty,
      );
    }
  });
}
