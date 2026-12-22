import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'store.dart';
import 'session.dart';
import 'components.dart';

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
      'SELECT a.*,p.pid,x.state FROM assessments a LEFT JOIN changes x ON x.original=a.id JOIN encounters e ON e.id=a.visit JOIN patients p ON p.id=e.patient WHERE a.id=?',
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
      Summary(
        "评估报告 · ${result["total"] == null ? (result["complete"] == false ? "未完整 · 无总分" : "仅维度分") : "总分 ${result['total']}"}",
        "提交时间 ${row!['submitted'].toString().replaceFirst('T', ' ').substring(0, 19)}",
        icon: Icons.task_alt_rounded,
      ),
      Text(
        "实际评估 ${row!['assessed_at'].toString().substring(0, 16).replaceFirst('T', ' ')}",
      ),
      if (s.data['manual'] == true) Text("历史补录 · ${s.data['source']}"),
      if (row!['state'] != null)
        Text(row!['state'] == 'void' ? '已作废 · 不计入统计' : '已被修订替代 · 不计入统计'),
      const Section('维度得分'),
      Card(
        child: Column(
          children: [
            for (final d in (result['dimensions'] as Map).entries)
              ListTile(
                title: Text(d.key),
                trailing: Text(
                  d.value == null ? '—' : '${d.value} 分',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
          ],
        ),
      ),
      const Section('逐题明细'),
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
            minHeight: 6,
            borderRadius: BorderRadius.circular(8),
            value: (items.length - s.missing.length) / items.length,
          ),
          const SizedBox(height: 12),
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
          Text(
            q['title'],
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          for (final option in choices(s.scale, q))
            Card(
              color: s.answers[id] == option['id']
                  ? Theme.of(context).colorScheme.primary.withValues(alpha: .1)
                  : null,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                selected: s.answers[id] == option['id'],
                leading: Icon(
                  s.answers[id] == option['id']
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(option['label']),
                trailing: Text(
                  "${option['score']} ${q['reverse'] == true ? '原始分' : '分'}",
                ),
                onTap: () {
                  final before = s.visible;
                  change(() {
                    s.answers[id] = option['id'];
                    s.omissions.remove(id);
                  });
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
          if (s.scale['missing_value_policy'] == 'allow_incomplete' &&
              s.answers[id] == null)
            DropdownButton<String>(
              hint: const Text('如无法回答，请选缺失原因'),
              isExpanded: true,
              value: s.omissions[id],
              items: [
                for (final reason in reasons)
                  DropdownMenuItem(value: reason, child: Text(reason)),
              ],
              onChanged: (v) => change(() => s.omissions[id] = v),
            ),
          TextFormField(
            key: ValueKey(id),
            initialValue: s.notes[id],
            decoration: const InputDecoration(
              labelText: '本题备注',
              prefixIcon: Icon(Icons.notes_rounded),
            ),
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
          const SizedBox(height: 8),
          Text(
            s.missing.isEmpty
                ? result['total'] == null
                      ? '本量表仅报告维度分'
                      : "当前总分 ${result['total']}"
                : "总分暂不可用 · 未答 ${s.missing.map((m) => '${m["title"]}（${s.data["omissions"]?[m["id"]] ?? "未答"}）').join('、')}",
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          TextButton(
            onPressed: () => change(() {}),
            child: Text('草稿 · $status'),
          ),
          FilledButton(
            onPressed: s.canSubmit ? finish : null,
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
                const DemoNotice(),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 18,
                  ),
                  child: Text(
                    "${r['assessed_at'].toString().substring(0, 10)} · ${titleOf(s.scale)} v${r['version']} · ${s.visible.length - s.missing.length}/${s.visible.length}",
                  ),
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
