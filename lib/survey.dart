import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'store.dart';
import 'session.dart';

class Survey extends StatefulWidget {
  final Store db;
  final String id;
  const Survey(this.db, this.id, {super.key});
  @override
  State<Survey> createState() => _SurveyState();
}

class _SurveyState extends State<Survey> {
  Json? row;
  late Session s;
  Future<void> writes = Future.value();
  String status = '已保存';
  bool busy = false;
  int sequence = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = (await widget.db.rows(
      'SELECT a.*,p.pid FROM assessments a JOIN encounters e ON e.id=a.visit JOIN patients p ON p.id=e.patient WHERE a.id=?',
      [widget.id],
    )).single;
    if (!mounted) return;
    setState(() {
      row = r;
      s = Session(jsonDecode(r['body']));
    });
  }

  void change(void Function() action) {
    setState(() {
      action();
      status = '保存中';
    });
    final copy = Session(jsonDecode(s.encode()));
    final current = ++sequence;
    writes = writes
        .then((_) => widget.db.save(widget.id, copy))
        .then((_) {
          if (mounted && current == sequence) {
            setState(() => status = '已保存');
          }
        })
        .catchError((Object e) {
          if (mounted && current == sequence) {
            setState(() => status = '保存失败，请重试');
          }
        });
  }

  Future<void> finish() async {
    setState(() => busy = true);
    try {
      await writes;
      await widget.db.save(widget.id, s, submit: true);
      await load();
    } catch (_) {
      if (mounted) setState(() => status = '提交失败，请重试');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget report(Json result) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        "评估报告 · 总分 ${result['total']}",
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      Text(
        "提交时间 ${row!['submitted'].toString().replaceFirst('T', ' ').substring(0, 19)}",
      ),
      for (final d in (result['dimensions'] as Map).entries)
        ListTile(title: Text(d.key), trailing: Text('${d.value} 分')),
      const Divider(),
      for (final item in result['items'])
        Card(
          child: ListTile(
            title: Text(item['title']),
            subtitle: Text(
              "${item['reason'] ?? item['label']}  ${item['note'] ?? ''}",
            ),
            trailing: Text(item['score'] == null ? '—' : "${item['score']} 分"),
          ),
        ),
      TextButton(onPressed: () => context.pop(), child: const Text('返回列表')),
    ],
  );
  Widget editor() {
    final items = s.visible;
    final int i = s.data['index'];
    final q = items[i], id = q['id'], result = s.calculate();
    void go(int n) => change(() => s.data['index'] = n);
    return AbsorbPointer(
      absorbing: busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(
            value: (items.length - s.missing.length) / items.length,
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final (n, item) in items.indexed)
                ChoiceChip(
                  label: Text(
                    "${n + 1}${s.answers[item['id']] == null ? '' : ' 已答'}",
                  ),
                  selected: i == n,
                  onSelected: (_) => go(n),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(q['title'], style: Theme.of(context).textTheme.titleLarge),
          for (final option in s.options)
            Card(
              child: ListTile(
                selected: s.answers[id] == option['id'],
                leading: Icon(
                  s.answers[id] == option['id']
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(option['label']),
                trailing: Text("${option['score']} 分"),
                onTap: () {
                  final before = s.visible;
                  change(() => s.answers[id] = option['id']);
                  if (s.visible.any(
                    (v) => !before.contains(v) && s.answers[v['id']] != null,
                  )) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已恢复隐藏题的旧答案，请核对')),
                    );
                  }
                },
              ),
            ),
          TextFormField(
            key: ValueKey(id),
            initialValue: s.notes[id],
            decoration: const InputDecoration(labelText: '本题备注'),
            onChanged: (v) => change(() => s.notes[id] = v),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: i == 0 ? null : () => go(i - 1),
                child: const Text('上一题'),
              ),
              TextButton(
                onPressed: () => change(() => s.answers.remove(id)),
                child: const Text('清除答案'),
              ),
              TextButton(
                onPressed: i == items.length - 1 ? null : () => go(i + 1),
                child: const Text('下一题'),
              ),
            ],
          ),
          Text(
            s.missing.isEmpty
                ? "当前总分 ${result['total']}"
                : "总分暂不可用 · 未答 ${s.missing.map((m) => m['title']).join('、')}",
          ),
          TextButton(
            onPressed: () => change(() {}),
            child: Text('草稿 · $status'),
          ),
          FilledButton(
            onPressed: s.missing.isEmpty ? finish : null,
            child: const Text('提交评估'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = row;
    if (r == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final result = s.data['result'];
    return Scaffold(
      appBar: AppBar(
        title: Text("PID ${r['pid']}"),
        actions: [
          IconButton(
            onPressed: () => context.push('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: Column(
              children: [
                const Text('演示用，禁止临床使用'),
                Text(
                  "${r['started'].toString().substring(0, 10)} · 图块整理练习 v${r['version']} · ${s.visible.length - s.missing.length}/${s.visible.length}",
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [result == null ? editor() : report(result)],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
