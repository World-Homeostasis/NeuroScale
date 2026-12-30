import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroscale/workbook.dart';
import 'package:neuroscale/exchange.dart';
import 'package:neuroscale/session.dart';

void main() {
  test('患者资料只在明确选择后导出身份字段，Excel 保存原始文本', () {
    final people = [
      <String, dynamic>{
        'id': 'mock',
        'name': '=1+2',
        'pid': '001',
        'archived': 1,
        'info': jsonEncode({'备注': 'A&B<模拟>', '性别': '女'}),
      },
    ];
    final minimal = patientTable(people, full: false);
    expect(minimal.last, ['mock', '已停用', '女', null, null]);
    final bytes = workbook(patientTable(people, full: true));
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    final xml = utf8.decode(
      archive.findFile('xl/worksheets/sheet1.xml')!.content,
    );
    expect(xml, contains('001'));
    expect(xml, contains('=1+2'));
    expect(xml, isNot(contains('<f>')));
    expect(xml, contains('A&amp;B&lt;模拟&gt;'));
  });
  test('未关联结果可导出长宽表和 JSON，不伪造提交时间', () {
    final s = Session.start(
      jsonDecode(File('assets/demo.scale.json').readAsStringSync()),
    );
    s.answers.addAll({'q0': 'none', 'q2': 'none'});
    s.data['result'] = s.calculate();
    final rows = [temporaryRecord(s, '2026-01-01T00:00:00')];
    final record = jsonDecode(research(rows, 2))['assessments'].single;
    expect(record['entry_type'], 'temporary');
    expect(record['submitted_at'], isNull);
    expect(record['patient_id'], isNull);
    for (final format in [0, 1]) {
      final table = <List<dynamic>>[];
      research(rows, format, table: table);
      expect(table.length, format == 0 ? 4 : 2);
      expect(table.last[table.first.indexOf('total')], 0);
      expect(table.every((r) => r.length == table.first.length), isTrue);
    }
  });
}
