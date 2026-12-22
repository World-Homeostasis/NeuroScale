import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'store.dart';
import 'session.dart';

Json blank() => {
  'schema_version': 1,
  'scale_id': 's_${uid()}',
  'version': 1,
  'metadata': {
    'name': '',
    'source': '个人创建',
    'direction': '自定义分数',
    'warning': '演示用，禁止临床使用',
  },
  'language': 'zh-CN',
  'author': '本机用户',
  'license': '未核实，仅演示',
  'references': [],
  'disease_category': '自定义',
  'dimensions': ['综合'],
  'items': [question(1)],
  'response_options': [
    {'id': 'a', 'label': '否', 'score': 0},
    {'id': 'b', 'label': '是', 'score': 1},
  ],
  'scoring_rules': 'sum',
  'missing_value_policy': 'require_visible',
};
Json question(int n) => {
  'id': 'q$n',
  'variable': 'q$n',
  'title': '',
  'dimension': '综合',
  'required': true,
};

class Editor extends StatefulWidget {
  final Json? source;
  final bool copy;
  final Json? draft;
  const Editor({super.key, this.source, this.copy = false, this.draft});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late Json d;
  String error = '';
  int revision = 0;
  @override
  void initState() {
    super.initState();
    if (widget.draft != null) {
      d = widget.draft!;
      return;
    }
    d = widget.source == null ? blank() : jsonDecode(jsonEncode(widget.source));
    if (widget.copy) {
      d['scale_id'] = 's_${uid()}';
      d['version'] = 1;
      d['metadata']['name'] = '${titleOf(d)} 副本';
    } else if (widget.source != null) {
      d['version']++;
    }
  }

  Widget field(
    Json target,
    String key,
    String label, {
    bool number = false,
    bool enabled = true,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: TextFormField(
      enabled: enabled,
      initialValue: target[key]?.toString() ?? '',
      maxLines: null,
      decoration: InputDecoration(labelText: label),
      onChanged: (v) =>
          target[key] = number ? int.tryParse(v.trim()) : v.trim(),
    ),
  );
  Widget select(String k, Map<String, String> map) => DropdownButton<String>(
    isExpanded: true,
    value: d[k],
    items: [
      for (final e in map.entries)
        DropdownMenuItem(value: e.key, child: Text(e.value)),
    ],
    onChanged: (v) => setState(() => d[k] = v),
  );
  void syncDims() {
    d['dimensions'] = {for (final q in d['items']) q['dimension']}.toList();
  }

  Future<void> advanced() async {
    syncDims();
    String raw = const JsonEncoder.withIndent('  ').convert(d), msg = '';
    final next = await showDialog<Json>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('高级 JSON · 条件与逐题选项'),
          content: SingleChildScrollView(
            child: Column(
              children: [
                TextFormField(
                  initialValue: raw,
                  maxLines: 15,
                  onChanged: (v) => raw = v,
                ),
                Text(msg),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final val = parseDefinition(raw);
                  check(versionId(val) == versionId(d), '请保持量表 ID 和版本');
                  Navigator.pop(ctx, val);
                } on FormatException catch (e) {
                  refresh(() => msg = e.message);
                }
              },
              child: const Text('应用'),
            ),
          ],
        ),
      ),
    );
    if (next != null) {
      setState(() {
        d = next;
        revision++;
      });
    }
  }

  void submit() {
    try {
      syncDims();
      for (final k in ['abbreviation', 'duration']) {
        if (d['metadata'][k] == '') d['metadata'].remove(k);
      }
      validate(d);
      Navigator.pop(context, d);
    } on FormatException catch (e) {
      setState(() => error = e.message);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List items = d['items'], opts = d['response_options'];
    return Scaffold(
      appBar: AppBar(
        title: Text('量表编辑 · v${d["version"]}'),
        actions: [TextButton(onPressed: submit, child: const Text('预览发布'))],
      ),
      body: SafeArea(
        child: ListView(
          key: ValueKey(revision),
          padding: const EdgeInsets.all(16),
          children: [
            const Text('演示用，禁止临床使用。相同维度名的题目会合并计分。'),
            field(d['metadata'], 'name', '量表名称'),
            field(
              d,
              'scale_id',
              '量表 ID',
              enabled: widget.source == null || widget.copy,
            ),
            field(d, 'disease_category', '疾病分类'),
            field(d['metadata'], 'abbreviation', '英文缩写（选填）'),
            field(d['metadata'], 'duration', '预计耗时（选填）'),
            field(d['metadata'], 'source', '来源'),
            field(d, 'author', '作者'),
            field(d, 'license', '许可状态'),
            field(d['metadata'], 'direction', '分数方向'),
            const Text('总分规则 · 各维度按题分求和'),
            select('scoring_rules', rules),
            select('missing_value_policy', policies),
            const Text('通用选项 · 独立选项请用高级 JSON 编辑'),
            for (final Json o in opts)
              Card(
                key: ObjectKey(o),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    children: [
                      field(o, 'label', '选项 ${o['id']}'),
                      field(o, 'score', '整数分值', number: true),
                      if (opts.length > 2)
                        TextButton(
                          onPressed: () => setState(() => opts.remove(o)),
                          child: const Text('删除选项'),
                        ),
                    ],
                  ),
                ),
              ),
            TextButton(
              onPressed: () => setState(
                () => opts.add({
                  'id': 'o_${uid().substring(0, 8)}',
                  'label': '',
                  'score': opts.length,
                }),
              ),
              child: const Text('添加选项'),
            ),
            for (final Json q in items)
              Card(
                key: ObjectKey(q),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('第 ${items.indexOf(q) + 1} 题 · ${q['id']}'),
                      field(q, 'title', '题干'),
                      field(q, 'dimension', '维度'),
                      field(q, 'variable', '导出变量名'),
                      if (q.containsKey('when') || q.containsKey('options'))
                        const Text('本题含独立选项或显示条件，请在高级 JSON 核对。'),
                      SwitchListTile(
                        title: const Text('反向计分'),
                        value: q['reverse'] == true,
                        onChanged: (v) => setState(() => q['reverse'] = v),
                      ),
                      Wrap(
                        children: [
                          if (items.indexOf(q) > 0)
                            TextButton(
                              onPressed: () => setState(() {
                                final i = items.indexOf(q);
                                items.removeAt(i);
                                items.insert(i - 1, q);
                              }),
                              child: const Text('上移'),
                            ),
                          if (items.length > 1)
                            TextButton(
                              onPressed: () => setState(() => items.remove(q)),
                              child: const Text('删除题目'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            TextButton(
              onPressed: () => setState(() {
                int n = items.length + 1;
                while (items.any((q) => q['id'] == 'q$n')) {
                  n++;
                }
                items.add(question(n));
              }),
              child: const Text('添加题目'),
            ),
            TextButton(onPressed: advanced, child: const Text('高级 JSON 编辑')),
            if (error.isNotEmpty) Text(error),
            FilledButton(onPressed: submit, child: const Text('检查并预览')),
          ],
        ),
      ),
    );
  }
}
