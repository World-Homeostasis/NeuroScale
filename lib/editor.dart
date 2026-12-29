// 编辑的是新版本或独立副本。保存前仍须按导入所用的格式规则校验。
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
    'direction': '无明确方向',
    'warning': '请按题目说明选择',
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
    d = widget.source == null ? blank() : editableDefinition(widget.source!);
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
  // 维度按题目首次出现顺序重建，也会影响高级 JSON 和后续报告顺序。
  void syncDims() {
    if (d['schema_version'] == 2) return;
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

  // 复制题目须分配独立题号与导出变量，左右成对时也不能共用答案。
  void duplicate(Json q, {bool pair = false}) {
    final Json copy = jsonDecode(jsonEncode(q));
    final k = 'q_${uid().substring(0, 8)}';
    copy['id'] = copy['variable'] = k;
    if (pair) {
      q['side'] = '左';
      copy['side'] = '右';
    }
    final List items = d['items'];
    items.insert(items.indexOf(q) + 1, copy);
  }

  Widget types(Json q) {
    final k = kindOf(q);
    final List b = q['bands'] ?? [];
    final List local = q['options'] ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButton<String>(
          value: k,
          isExpanded: true,
          items: [
            for (final t in kinds.entries)
              DropdownMenuItem(value: t.key, child: Text(t.value)),
          ],
          onChanged: (v) => setState(() {
            q['type'] = v;
            // 切换题型会清除旧配置，检查单位、侧别和选项时需覆盖这个入口。
            for (final key in [
              'unit',
              'side',
              'bands',
              'options',
              'reverse',
              'maximum',
            ]) {
              q.remove(key);
            }
            if (v == 'count') {
              q['unit'] = '次';
              q['maximum'] = 100;
            } else if (measured(q)) {
              q['unit'] = v == 'timer' ? '秒' : '';
              q['bands'] = [
                {'min': 0, 'score': 0},
              ];
            }
            revision++;
          }),
        ),
        field(q, 'help', '评分说明（选填）'),
        if (k == 'count') ...[
          field(q, 'unit', '计数单位'),
          field(q, 'maximum', '计数上限', number: true),
        ] else if (measured(q)) ...[
          field(q, 'unit', '原始测量单位', enabled: k != 'timer'),
          const Text('按下限递增排列，达到该值即进入本区间。低于第一档不接受。'),
          for (final Json band in b)
            Row(
              key: ObjectKey(band),
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: band['min'].toString(),
                    decoration: const InputDecoration(labelText: '下限（含）'),
                    onChanged: (v) => band['min'] = num.tryParse(v),
                  ),
                ),
                Expanded(child: field(band, 'score', '得分', number: true)),
                if (b.length > 1)
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => setState(() => b.remove(band)),
                  ),
              ],
            ),
          TextButton(
            onPressed: () => setState(
              () => b.add({'min': (b.last['min'] ?? 0) + 1, 'score': b.length}),
            ),
            child: const Text('添加区间'),
          ),
          if (q['side'] == null)
            TextButton(
              onPressed: () => setState(() => duplicate(q, pair: true)),
              child: const Text('拆为左右侧独立测量'),
            )
          else
            Text("${q['side']}侧"),
        ],
        if (k == 'single' || k == 'multi') ...[
          TextButton(
            onPressed: () => setState(() {
              if (local.isEmpty) {
                q['options'] = jsonDecode(jsonEncode(d['response_options']));
              } else {
                q.remove('options');
              }
            }),
            child: Text(local.isEmpty ? '复制通用模板并单独编辑' : '改用通用选项'),
          ),
          for (final Json o in local)
            Row(
              key: ObjectKey(o),
              children: [
                Expanded(flex: 2, child: field(o, 'label', '独立选项')),
                Expanded(child: field(o, 'score', '分值', number: true)),
                if (local.length > 2)
                  IconButton(
                    onPressed: () => setState(() => local.remove(o)),
                    icon: const Icon(Icons.remove),
                  ),
              ],
            ),
          if (local.isNotEmpty)
            TextButton(
              onPressed: () => setState(
                () => local.add({
                  'id': 'o_${uid().substring(0, 8)}',
                  'label': '',
                  'score': 0,
                }),
              ),
              child: const Text('加独立选项'),
            ),
        ],
      ],
    );
  }

  Future<void> pasteQuestions() async {
    String text = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('每行一道题，复用通用选项'),
        content: TextField(
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(hintText: '输入或粘贴多行题干'),
          onChanged: (v) => text = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final rows = text
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (rows.isEmpty) return;
    final List items = d['items'];
    if (items.length + rows.length > 256) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('最多 256 道题')));
      return;
    }
    setState(() {
      if (items.length == 1 && items.first['title'] == '') items.clear();
      for (final t in rows) {
        final k = 'q_${uid().substring(0, 8)}';
        items.add({...question(1), 'id': k, 'variable': k, 'title': t});
      }
    });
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
    // Advanced definitions must round-trip intact. The basic form clears
    // type-specific fields, so only the lossless JSON editor can edit v2.
    if (d['schema_version'] == 2) {
      return Scaffold(
        appBar: AppBar(title: const Text('高级量表编辑')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(titleOf(d), style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              const Text('此表使用格式 2。请在高级 JSON 中编辑，保留分支、约束和维度顺序。'),
              OutlinedButton(
                onPressed: advanced,
                child: const Text('编辑高级 JSON'),
              ),
              FilledButton(onPressed: submit, child: const Text('预览发布')),
              Text(error),
            ],
          ),
        ),
      );
    }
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
            const Text('先写名称和题目。默认“否”0 分、“是”1 分，可修改通用选项。'),
            field(d['metadata'], 'name', '量表名称'),
            ExpansionTile(
              title: const Text('更多设置 · 分类、计分、来源'),
              children: [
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
                TextFormField(
                  initialValue: (d['references'] as List).join('\n'),
                  minLines: 2,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: '参考文献（每行一条）',
                    hintText: '可填写论文题名、DOI、PMID 或网址',
                  ),
                  onChanged: (v) => d['references'] = const LineSplitter()
                      .convert(v)
                      .map((line) => line.trim())
                      .where((line) => line.isNotEmpty)
                      .toList(),
                ),
                field(d, 'author', '作者'),
                field(d, 'license', '许可状态'),
                DropdownButton<String>(
                  isExpanded: true,
                  value: d['metadata']['direction'],
                  items: [
                    for (final v in <String>{
                      d['metadata']['direction'],
                      '高分更好',
                      '低分更好',
                      '无明确方向',
                    })
                      DropdownMenuItem(value: v, child: Text('分数方向 · $v')),
                  ],
                  onChanged: (v) =>
                      setState(() => d['metadata']['direction'] = v),
                ),
                Text(isGrade(d) ? '单项分级 · 等级写入选项文字，分值填 0' : '总分规则 · 各维度按题分求和'),
                select('scoring_rules', rules),
                select('missing_value_policy', policies),
              ],
            ),
            ExpansionTile(
              title: const Text('通用选项 · 所有题目复用'),
              subtitle: Text(opts.map((o) => o['label']).join(' / ')),
              children: [
                Wrap(
                  spacing: 6,
                  children: [
                    for (final n in [2, 4, 5])
                      ActionChip(
                        label: Text(n == 2 ? '否 / 是' : '0 至 ${n - 1} 分'),
                        onPressed: () => setState(() {
                          d['response_options'] = [
                            for (int i = 0; i < n; i++)
                              {
                                'id': i < opts.length
                                    ? opts[i]['id']
                                    : 'o_${uid().substring(0, 8)}',
                                'label': n == 2 ? ['否', '是'][i] : '$i 分',
                                'score': i,
                              },
                          ];
                        }),
                      ),
                  ],
                ),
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
              ],
            ),
            TextButton.icon(
              icon: const Icon(Icons.content_paste),
              onPressed: pasteQuestions,
              label: const Text('批量粘贴题目'),
            ),
            for (final Json q in items)
              Card(
                key: ObjectKey(q),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('第 ${items.indexOf(q) + 1} 题'),
                      field(q, 'title', '题干'),

                      types(q),
                      ExpansionTile(
                        title: const Text('更多 · 维度、变量、反向'),
                        children: [
                          field(q, 'dimension', '维度'),
                          field(q, 'variable', '导出变量名'),
                          if (q.containsKey('when'))
                            const Text('此题包含前题条件，可在高级编辑中修改。'),
                          if (kindOf(q) == 'single')
                            SwitchListTile(
                              title: const Text('反向计分'),
                              value: q['reverse'] == true,
                              onChanged: (v) =>
                                  setState(() => q['reverse'] = v),
                            ),
                        ],
                      ),
                      Wrap(
                        children: [
                          TextButton(
                            onPressed: () => setState(() => duplicate(q)),
                            child: const Text('复制本题'),
                          ),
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
            ExpansionTile(
              title: const Text('高级工具'),
              children: [
                TextButton(
                  onPressed: advanced,
                  child: const Text('高级 JSON 编辑'),
                ),
              ],
            ),
            if (error.isNotEmpty) Text(error),
            FilledButton(onPressed: submit, child: const Text('检查并预览')),
          ],
        ),
      ),
    );
  }
}
