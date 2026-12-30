// 通过文件通道交换单表及明文研究数据。整库加密备份走 workflow.backup 和 Vault。
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'session.dart';
import 'workbook.dart';

import 'dart:isolate';

import 'store.dart';

const files = MethodChannel('neuroscale/files');
List<Json> parseCollection(List<int> bytes) {
  check(bytes.length <= maxBytes, '量表包超过 512 KiB');
  final value = jsonDecode(utf8.decode(bytes));
  final items = value is List ? value : [value];
  check(items.isNotEmpty && items.length <= 100, '一次可导入 1 至 100 份定义');
  final keys = <String>{};
  for (final item in items) {
    check(item is Json, '量表须为对象');
    validate(item);
    check(keys.add(versionId(item)), '量表版本重复');
  }
  return items.cast<Json>();
}

Future<bool> writeFile(String name, String text) async =>
    await files.invokeMethod<bool>('save', {
      'name': name,
      'mime': name.endsWith('.csv') ? 'text/csv' : 'application/json',
      'bytes': utf8.encode(text),
    }) ??
    false;
String packageText(Json d) {
  validate(d);
  return jsonEncode(d);
}

// 防止字符串被电子表格当作公式，同时保留数值类型的负数。
String cell(Object? value) {
  var text = value?.toString() ?? '';
  if (value is String && RegExp(r'^\s*[=+@-]').hasMatch(text)) text = "'$text";
  return '"${text.replaceAll('"', '""')}"';
}

const exportFormats = [
  '逐题长表 CSV',
  '评估宽表 CSV',
  '结构化 JSON',
  '数据字典 CSV',
  '评估宽表 Excel (.xlsx)',
  '逐题长表 Excel (.xlsx)',
];

Future<bool> saveExcel(String name, List<List<dynamic>> rows) async {
  final bytes = await Isolate.run(() => workbook(rows));
  return await files.invokeMethod<bool>('save', {
        'name': '$name.xlsx',
        'mime':
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'bytes': bytes,
      }) ??
      false;
}

bool _exportable(Json r) => validRecord(r) || r['status'] == 'temporary';

Json temporaryRecord(Session session, String time) => {
  'status': 'temporary',
  'body': jsonEncode(session.data),
  'assessed_at': time,
  'scale_id': session.scale['scale_id'],
  'version_id': versionId(session.scale),
  'version': session.scale['version'],
};

String research(
  List<Json> records,
  int format, {
  bool pid = false,
  bool name = false,
  bool note = false,
  List<List<dynamic>>? table,
}) {
  if (format == 3) return dictionary(records);
  final data = <Json>[];
  final columns = <String>{};
  for (final r in records) {
    if (!_exportable(r)) continue;
    // 按提交快照生成列名和条目解释。当前活动版可能已经改变题目或单位。
    final Json body = jsonDecode(r['body']),
        d = body['scale'],
        result = body['result'];
    final items = <Json>[];
    for (final Json item in result['items']) {
      final q = d['items'].firstWhere((q) => q['id'] == item['id']);
      final col = '${versionId(d)}.${item["variable"]}';
      columns.add(col);
      if (measured(q)) {
        columns.add('$col.raw');
        columns.add('$col.unit');
      }
      if (isGrade(d) ||
          kindOf(q) == 'multi' ||
          (note && ['date', 'text'].contains(kindOf(q)))) {
        columns.add('$col.answer');
      }
      items.add({
        'item_id': item['id'],
        'variable': item['variable'],
        'dimension': q['dimension'],
        'answer': !note && ['text', 'date'].contains(kindOf(q))
            ? null
            : isGrade(d)
            ? item['label']
            : item['option'],
        'type': kindOf(q),
        'measurement': item['measurement'],
        'unit': q['unit'],
        'side': q['side'],
        'raw_score': item.containsKey('raw') ? item['raw'] : item['score'],
        'score': item['score'],
        'missing_reason': item['reason'],
        if (note) 'note': item['note'],
      });
    }
    data.add({
      if (pid) 'pid': r['pid'],
      if (name) 'name': r['name'],
      'patient_id': r['patient'],
      'encounter_id': r['visit'],
      'encounter_type': r['kind'],
      'assessment_id': r['id'],
      'scale_id': r['scale_id'],
      'version_id': r['version_id'],
      'version': r['version'],
      'engine': body['engine'],
      'encounter_date': r['encounter_date'],
      'assessed_at': r['assessed_at'],
      'followup_node': body['node'],
      'created_at': r['started'],
      'submitted_at': r['submitted'],
      'updated_at': r['updated_at'],
      'entry_type': r['status'] == 'temporary'
          ? 'temporary'
          : body['manual'] == true
          ? 'historical'
          : 'questionnaire',
      'revision_of': r['parent'],
      if (note) 'source': body['source'],
      'started': r['started'],
      'submitted': r['submitted'],
      'complete': result['complete'] ?? true,
      'total': result['total'],
      'dimensions': result['dimensions'],
      'items': items,
    });
  }
  if (data.isEmpty) throw StateError('没有已提交记录');
  if (format == 2) return jsonEncode({'format': 1, 'assessments': data});
  final csv = StringBuffer('\uFEFF');
  void line(Iterable values) {
    if (table != null) {
      table.add(values.toList());
      return;
    }
    csv.write('${values.map(cell).join(",")}\r\n');
  }

  final head = data.first.keys.where((k) => k != 'items');
  line([
    ...head,
    if (format == 0) ...data.first['items'].first.keys else ...columns,
  ]);
  for (final row in data) {
    final base = head.map(
      (k) => k == 'dimensions' ? jsonEncode(row[k]) : row[k],
    );
    if (format == 0) {
      for (final Json i in row['items']) {
        line([...base, ...i.values.map((a) => a is List ? jsonEncode(a) : a)]);
      }
    } else {
      final values = {
        for (final i in row['items'])
          "${row['version_id']}.${i['variable']}": i['score'],
      };
      for (final i in row['items']) {
        final key = "${row['version_id']}.${i['variable']}";
        values['$key.raw'] = i['measurement'];
        values['$key.unit'] = i['unit'];
        values['$key.answer'] = i['answer'] is List
            ? jsonEncode(i['answer'])
            : i['answer'];
      }
      line([...base, ...columns.map((k) => values[k])]);
    }
  }
  return csv.toString();
}

Future<void> exportData(BuildContext context, List<Json> rows) async {
  final all = rows.where(_exportable).toList();
  final temporary = all.length == 1 && all.single['status'] == 'temporary';
  String series = '', condition = '';
  DateTimeRange? dates;
  final labels = {
    for (final r in all) r['scale_id']: titleOf(jsonDecode(r['body'])['scale']),
  };
  List<Json> filtered() => filterResearch(
    all,
    series: series,
    disease: condition,
    from: dates?.start,
    to: dates?.end,
  );
  int? mode = 1;
  int format = 0;
  bool pid = false, name = false, note = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final submitted = filtered();
        return AlertDialog(
          title: Text(temporary ? '导出未关联评估' : '导出当前筛选结果'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  temporary
                      ? '仅导出本次结果，不创建患者或就诊记录。'
                      : '${submitted.map((r) => r["patient"]).toSet().length} 位患者 · ${submitted.length} 次已提交评估，排除草稿',
                ),
                if (all.length > 1)
                  ExpansionTile(
                    title: const Text('筛选量表、疾病和日期'),
                    children: [
                      DropdownButton<String>(
                        value: series,
                        isExpanded: true,
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('全部量表'),
                          ),
                          for (final k in labels.keys)
                            DropdownMenuItem(value: k, child: Text(labels[k]!)),
                        ],
                        onChanged: (v) => update(() => series = v!),
                      ),
                      TextFormField(
                        initialValue: condition,
                        decoration: const InputDecoration(
                          labelText: '主要或其他诊断包含',
                        ),
                        onChanged: (v) => update(() => condition = v.trim()),
                      ),
                      TextButton(
                        onPressed: () async {
                          final r = await showDateRangePicker(
                            context: ctx,
                            firstDate: DateTime(1900),
                            lastDate: DateTime.now(),
                            initialDateRange: dates,
                          );
                          if (r != null && ctx.mounted) update(() => dates = r);
                        },
                        child: Text(
                          dates == null
                              ? '选择实际评估日期范围'
                              : "${dates!.start.toString().substring(0, 10)} 至 ${dates!.end.toString().substring(0, 10)}",
                        ),
                      ),
                      if (dates != null)
                        TextButton(
                          onPressed: () => update(() => dates = null),
                          child: const Text('清除日期'),
                        ),
                    ],
                  ),
                DropdownButton<int>(
                  value: format,
                  isExpanded: true,
                  items: [
                    for (final f in exportFormats.indexed)
                      DropdownMenuItem(value: f.$1, child: Text(f.$2)),
                  ],
                  onChanged: (v) => update(() => format = v!),
                ),
                if (!temporary && format != 3)
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final entry in ['完整', '去直接标识', '自定义'].indexed)
                        ChoiceChip(
                          label: Text(entry.$2),
                          selected: mode == entry.$1,
                          onSelected: (_) => update(() {
                            mode = entry.$1;
                            pid = name = note = mode == 0;
                          }),
                        ),
                    ],
                  ),
                if (mode == 2 && format != 3) ...[
                  CheckboxListTile(
                    title: const Text('PID'),
                    value: pid,
                    onChanged: (v) => update(() => pid = v!),
                  ),
                  CheckboxListTile(
                    title: const Text('姓名'),
                    value: name,
                    onChanged: (v) => update(() => name = v!),
                  ),
                  if (format != 3)
                    CheckboxListTile(
                      title: const Text('文本与日期答案、来源及长表备注'),
                      value: note,
                      onChanged: (v) => update(() => note = v!),
                    ),
                ],
                if (temporary && format != 3)
                  CheckboxListTile(
                    title: const Text('包含文本与日期答案、备注'),
                    value: note,
                    onChanged: (v) => update(() => note = v!),
                  ),
                if (mode != null && !temporary && format != 3)
                  Text(
                    'PID ${pid ? "包含" : "排除"} · 姓名 ${name ? "包含" : "排除"} · 自由备注 ${note ? "包含" : "排除"}',
                  ),
                Text(
                  format == 1 || format == 4
                      ? '每行一次评估。条目列为计分值，缺失留空，宽表不含备注。'
                      : format == 3
                      ? '列出变量、分值和选项定义。'
                      : '包含选项 ID、原始分、计分值及缺失原因。',
                ),
                const Text(
                  '研究数据保留 UUID、时间和节点，可能重新识别。节点中请勿填写身份信息。明文文件将离开应用控制范围。',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: mode == null || submitted.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('确认导出'),
            ),
          ],
        );
      },
    ),
  );
  if (ok == true) {
    final table = format >= 4 ? <List<dynamic>>[] : null;
    final text = research(
      filtered(),
      format == 4
          ? 1
          : format == 5
          ? 0
          : format,
      pid: pid,
      name: name,
      note: note,
      table: table,
    );
    final saved = table != null
        ? await saveExcel(format == 4 ? 'assessments' : 'items', table)
        : await writeFile(
            [
              'items.csv',
              series.isEmpty ? 'assessments.csv' : '$series-wide.csv',
              'assessments.json',
              'data_dictionary.csv',
            ][format],
            text,
          );
    if (saved && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已导出')));
    }
  }
}

List<Json> filterResearch(
  List<Json> rows, {
  String series = '',
  String disease = '',
  DateTime? from,
  DateTime? to,
}) => rows.where((r) {
  if (!_exportable(r) || series.isNotEmpty && r['scale_id'] != series) {
    return false;
  }
  final info = jsonDecode(r['info'] ?? '{}');
  if (!"${info['主要诊断'] ?? ''} ${info['其他诊断'] ?? ''}".toLowerCase().contains(
    disease.toLowerCase(),
  )) {
    return false;
  }
  final day = DateTime.parse(r['assessed_at'].substring(0, 10));
  return (from == null ||
          !day.isBefore(DateTime(from.year, from.month, from.day))) &&
      (to == null || !day.isAfter(DateTime(to.year, to.month, to.day)));
}).toList();
// 按版本去重，确保不同版本的同名变量仍可分别解释。
String dictionary(List<Json> records) {
  final out = StringBuffer('\uFEFF');
  void row(List<dynamic> a) => out.write('${a.map(cell).join(',')}\r\n');
  row([
    'version_id',
    'scale',
    'item_id',
    'column',
    'meaning',
    'type',
    'unit',
    'dimension',
    'rule',
    'missing',
    'direction',
    'total_rule',
  ]);
  final seen = <String>{};
  for (final r in records.where(_exportable)) {
    if (!seen.add(r['version_id'])) continue;
    final Json d = jsonDecode(r['body'])['scale'];
    for (final q in d['items']) {
      final name = "${versionId(d)}.${q['variable']}";
      void variable(String suffix, String label, String description) => row([
        versionId(d),
        titleOf(d),
        q['id'],
        '$name$suffix',
        label,
        kindOf(q),
        q['unit'],
        q['dimension'],
        description,
        '空值非零分，见长表 missing_reason：条件跳过、未记录、${allowedReasons(q).join('、')}',
        d['metadata']['direction'],
        rules[d['scoring_rules']],
      ]);
      variable('', prompt(q), explain(d, q));
      if (measured(q)) {
        variable('.raw', '${prompt(q)} 原始值', '未换算');
        variable('.unit', '原始单位', q['unit']);
      }
      if (isGrade(d)) {
        variable('.answer', prompt(q), '分级结果与说明，不按数字求和');
      } else if (['multi', 'date', 'text'].contains(kindOf(q))) {
        variable('.answer', '${prompt(q)} 答案', '多选按选项 ID 数组保存，文本与日期按导出权限保留');
      }
    }
  }
  return out.toString();
}

const patientFields = [
  '性别',
  '主要诊断',
  '其他诊断',
  '出生日期',
  '起病日期',
  '确诊日期',
  '标签',
  '研究项目',
  '备注',
];

List<List<dynamic>> patientTable(List<Json> people, {required bool full}) {
  final fields = full ? patientFields : ['性别', '主要诊断', '其他诊断'];
  return [
    [
      'patient_id',
      if (full) ...['PID', '姓名'],
      '状态',
      ...fields,
    ],
    for (final p in people)
      [
        p['id'],
        if (full) ...[p['pid'], p['name']],
        p['archived'] == 1 ? '已停用' : '在用',
        ..._fieldsOf(p, fields),
      ],
  ];
}

Iterable<dynamic> _fieldsOf(Json p, List<String> fields) {
  final Json info = jsonDecode(p['info']);
  return fields.map((k) => info[k]);
}

Future<void> exportPatients(BuildContext context, List<Json> people) async {
  bool full = false, excel = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: const Text('导出患者资料'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('全部 ${people.length} 位患者（含已停用），不受列表筛选影响。仅导出基本资料，不含评估。'),
              DropdownButton<bool>(
                value: excel,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: true, child: Text('Excel (.xlsx)')),
                  DropdownMenuItem(value: false, child: Text('CSV')),
                ],
                onChanged: (v) => update(() => excel = v!),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('包含完整资料'),
                subtitle: const Text('额外包含姓名、PID、日期、标签、研究项目及备注'),
                value: full,
                onChanged: (v) => update(() => full = v!),
              ),
              const Text('默认包含内部 ID、状态、性别及诊断。明文文件可能识别患者，请妥善保管。'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('确认导出'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  final table = patientTable(people, full: full);
  final saved = excel
      ? await saveExcel('patients', table)
      : await writeFile(
          'patients.csv',
          '\uFEFF${table.map((row) => row.map(cell).join(",")).join("\r\n")}\r\n',
        );
  if (saved && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已导出')));
  }
}
