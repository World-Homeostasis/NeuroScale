// Run the real app engine on a library definition and independently authored expectations.
import 'dart:convert';
import 'dart:io';

import 'package:neuroscale/session.dart';

int verifyVectors(File definition, File vectors) {
  final d = parseDefinition(definition.readAsStringSync());
  final rows = jsonDecode(vectors.readAsStringSync()) as List;
  check(rows.isNotEmpty, '没有输入样例');
  for (final (i, v) in rows.indexed) {
    final s = Session.start(d);
    s.answers.addAll(v['answers']);
    if (v['omissions'] != null) s.omissions.addAll(v['omissions']);
    final result = {
      ...s.calculate(),
      'canSubmit': s.canSubmit,
      'conflict': s.conflict,
    };
    final Json expected = v['expected'];
    check(
      expected.containsKey('canSubmit') && expected.containsKey('total'),
      '至少需核对 canSubmit 和 total',
    );
    for (final e in expected.entries) {
      check(
        result.containsKey(e.key) &&
            (e.value == result[e.key] ||
                canonical(e.value) == canonical(result[e.key])),
        '样例 ${i + 1} · ${e.key} 预期 ${e.value}，实际 ${result[e.key]}',
      );
    }
  }
  return rows.length;
}

void main(List<String> args) {
  if (args.length != 2) {
    throw ArgumentError(
      'dart tools/check_vectors.dart definition.json vectors.json',
    );
  }
  final n = verifyVectors(File(args.first), File(args.last));
  stdout.writeln('通过 $n 组计分样例');
}
