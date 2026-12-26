import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'store.dart';
import 'session.dart';
import 'components.dart';

class Survey extends StatefulWidget {
  final Store db;
  final String id;
  final Json? temporary, resume;
  final bool batch, whole;
  final String? phase;
  const Survey(
    this.db,
    this.id, {
    super.key,
    this.temporary,
    this.resume,
    this.phase,
    this.batch = false,
    this.whole = true,
  });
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
    if (widget.temporary != null) {
      row = {
        'assessed_at': widget.resume?['time'] ?? now(),
        'version': widget.temporary!['version'],
      };
      s =
          widget.resume?['session'] ??
          Session.start(widget.temporary!, whole: widget.whole);
    } else {
      load();
    }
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
      s.data['index'] = (s.data['index'] as int).clamp(0, s.visible.length - 1);
      status = '保存中';
    });
    if (widget.temporary != null) return;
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
      if (widget.temporary != null) {
        s.data['result'] = s.calculate();
        return;
      }
      await writes;
      await widget.db.save(widget.id, s, submit: true);
      await load();
      if (widget.batch && mounted) {
        Navigator.pop(context, true);
      }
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
        widget.temporary != null
            ? "临时结果 · 尚未保存"
            : "提交时间 ${row!['submitted'].toString().replaceFirst('T', ' ').substring(0, 19)}",
        icon: Icons.task_alt_rounded,
      ),
      Text(
        "实际评估 ${row!['assessed_at'].toString().substring(0, 16).replaceFirst('T', ' ')}",
      ),
      if (s.data['manual'] == true) Text("历史补录 · ${s.data['source']}"),
      if (row!['state'] != null)
        Text(row!['state'] == 'void' ? '已作废 · 不计入统计' : '已被修订替代 · 不计入统计'),
      if (widget.temporary != null) ...[
        for (final label in ['关联已有患者', '新建患者并保存', '不保存并退出'])
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, {
              'action': label,
              'session': s,
              'time': row!['assessed_at'],
            }),
            child: Text(label),
          ),
      ] else
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('返回列表'),
        ),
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
    ],
  );
  int reset = 0;
  void clear(Json q) => change(() {
    s.answers.remove(q['id']);
    s.omissions.remove(q['id']);
    reset++;
  });
  final anchors = <String, GlobalKey>{};
  void locateMissing() {
    final next =
        s.missing
            .where((q) => !reasons.contains(s.omissions[q['id']]))
            .firstOrNull ??
        s.missing.firstOrNull;
    final target = anchors[next?['id']]?.currentContext;
    if (target != null) {
      FocusScope.of(context).unfocus();
      Scrollable.ensureVisible(
        target,
        alignment: 0.04,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    }
  }

  Widget entry(Json q, bool compact) {
    final id = q['id'], k = kindOf(q), value = s.answers[id];
    final answered = accepts(q, value);
    void set(dynamic x) {
      final before = s.visible;
      change(() {
        if (x == null) {
          s.answers.remove(id);
        } else {
          s.answers[id] = x;
        }
        s.omissions.remove(id);
      });
      if (s.visible.any(
        (v) => !before.contains(v) && s.answers[v['id']] != null,
      )) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已恢复隐藏题的旧答案，请核对')));
      }
    }

    final detail = explain(s.scale, q);
    return Card(
      key: ValueKey('entry$id'),
      color: compact && !answered
          ? Theme.of(context).colorScheme.secondaryContainer
          : null,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (compact)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                dense: true,
                visualDensity: VisualDensity.compact,
                title: Text(
                  prompt(q),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                subtitle: s.omissions[id] != null
                    ? Text(s.omissions[id])
                    : q['reverse'] == true
                    ? const Text('反向题 · 选项显示原始分')
                    : k == 'multi'
                    ? const Text('可多选')
                    : null,
                children: [
                  Text(detail),
                  note(q),
                  if (s.scale['missing_value_policy'] == 'allow_incomplete' &&
                      !answered)
                    DropdownButton<String>(
                      hint: const Text('缺失原因'),
                      isExpanded: true,
                      value: s.omissions[id],
                      items: [
                        for (final reason in reasons)
                          DropdownMenuItem(value: reason, child: Text(reason)),
                      ],
                      onChanged: (v) => change(() => s.omissions[id] = v),
                    ),
                  TextButton(
                    onPressed: () => clear(q),
                    child: const Text('清除答案'),
                  ),
                ],
              )
            else ...[
              Text(prompt(q), style: Theme.of(context).textTheme.titleLarge),
              if (measured(q) ||
                  q['help'] != null ||
                  k != 'single' ||
                  q['reverse'] == true)
                Text(detail),
            ],
            if (compact && measured(q)) Text("单位 · ${q['unit']}"),
            if (k == 'multi' || k == 'single')
              Wrap(
                spacing: 6,
                children: [
                  for (final o in choices(s.scale, q))
                    if (compact || k == 'multi')
                      FilterChip(
                        label: Text(
                          o['label'] == o['score'].toString()
                              ? "${o['score']} 分"
                              : "${o['label']} · ${o['score']}",
                        ),
                        selected: k == 'multi'
                            ? value?.contains(o['id']) == true
                            : value == o['id'],
                        onSelected: (on) {
                          if (k == 'single') {
                            set(o['id']);
                            return;
                          }
                          final list = List.of(value ?? []);
                          if (on) {
                            list.add(o['id']);
                          } else {
                            list.remove(o['id']);
                          }
                          set(list.isEmpty ? null : list);
                        },
                      )
                    else
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        selected: value == o['id'],
                        leading: Icon(
                          value == o['id']
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                        ),
                        title: Text(o['label']),
                        trailing: Text(
                          "${o['score']} ${q['reverse'] == true ? '原始分' : '分'}",
                        ),
                        onTap: () => set(o['id']),
                      ),
                ],
              )
            else
              Reading(
                key: ValueKey('$id-$reset'),
                q: q,
                initial: value,
                onInput: set,
              ),
            if (!compact &&
                s.scale['missing_value_policy'] == 'allow_incomplete' &&
                !answered)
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
            if (!compact) note(q),
          ],
        ),
      ),
    );
  }

  Widget note(Json q) => TextFormField(
    key: ValueKey(q['id']),
    initialValue: s.notes[q['id']],
    decoration: const InputDecoration(labelText: '本题备注'),
    onChanged: (v) => change(() => s.notes[q['id']] = v),
  );
  Widget editor() {
    final items = s.visible;
    final int i = s.data['index'];
    final q = items[i];
    final compact = s.data['compact'] == true;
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
          if (compact) ...[
            for (final item in items)
              KeyedSubtree(
                key: anchors.putIfAbsent(item['id'], () => GlobalKey()),
                child: entry(item, true),
              ),
          ] else ...[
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
            entry(q, false),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: i == 0 ? null : () => go(i - 1),
                  child: const Text('上一题'),
                ),
                TextButton(
                  onPressed: () => clear(q),
                  child: const Text('清除答案'),
                ),
                TextButton(
                  onPressed: i == items.length - 1 ? null : () => go(i + 1),
                  child: const Text('下一题'),
                ),
              ],
            ),
          ],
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
    final full = s.data['compact'] == true;
    final missing = result == null ? s.missing.length : 0;
    final current = result == null ? s.calculate() : null;
    final total = current?['total'];
    final subtotal = current == null
        ? 0
        : (current['items'] as List).fold<int>(
            0,
            (a, b) => a + ((b['score'] ?? 0) as int),
          );
    return Scaffold(
      bottomNavigationBar: result != null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (full && missing > 0)
                            TextButton.icon(
                              onPressed: busy ? null : locateMissing,
                              icon: const Icon(Icons.my_location, size: 17),
                              label: Text('定位未答 ($missing)'),
                            )
                          else if (missing == 0)
                            Text(total == null ? '仅报告维度分' : '总分 $total')
                          else
                            Text(
                              '已答 ${s.visible.length - missing}/${s.visible.length}',
                            ),
                          if (widget.temporary == null)
                            if (status.contains('失败'))
                              TextButton(
                                onPressed: busy ? null : () => change(() {}),
                                child: Text(status),
                              )
                            else
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: Text(
                                  status,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                        ],
                      ),
                    ),
                    FilledButton(
                      onPressed: !busy && s.canSubmit ? finish : null,
                      child: Text(widget.temporary == null ? '提交评估' : '查看结果'),
                    ),
                  ],
                ),
              ),
            ),
      appBar: AppBar(
        title: Text(widget.temporary != null ? "临时评分" : "PID ${r['pid']}"),
        actions: [
          if (result == null)
            TextButton(
              onPressed: () =>
                  change(() => s.data['compact'] = s.data['compact'] != true),
              child: Text(s.data['compact'] == true ? '切换到逐题' : '切换到整表'),
            ),
          if (widget.temporary == null && !widget.batch)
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
                if (isStarter(s.scale))
                  Text(
                    scoreSheet(s.scale)
                        ? '请按院内原表录入各项分数，不可评项请留缺失'
                        : '2019 中国共识表 1 · 仅计算分数',
                    textAlign: TextAlign.center,
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 18,
                  ),
                  child: Text(
                    "${widget.phase ?? r['assessed_at'].toString().substring(0, 10)} · ${titleOf(s.scale)} v${r['version']} · ${s.visible.length - s.missing.length}/${s.visible.length}",
                  ),
                ),
                if (full &&
                    missing > 0 &&
                    current != null &&
                    s.scale['scoring_rules'] == 'sum' &&
                    s.visible.length > missing)
                  Text(
                    '已填小计 $subtotal 分',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                Expanded(
                  child: ListView(
                    key: ValueKey((result == null, full)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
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

class Reading extends StatefulWidget {
  final Json q;
  final dynamic initial;
  final ValueChanged<dynamic> onInput;
  const Reading({
    super.key,
    required this.q,
    required this.initial,
    required this.onInput,
  });
  @override
  State<Reading> createState() => _ReadingState();
}

class _ReadingState extends State<Reading> {
  late final ctrl = TextEditingController(
    text: widget.initial?.toString() ?? '',
  );
  final watch = Stopwatch();
  Timer? tick;
  @override
  void dispose() {
    tick?.cancel();
    watch.stop();
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.q, k = kindOf(q);
    void update(String x) {
      final v = measured(q) ? num.tryParse(x) : x;
      widget.onInput(accepts(q, v) ? v : null);
      setState(() {});
    }

    return Column(
      children: [
        TextField(
          controller: ctrl,
          readOnly: watch.isRunning,
          keyboardType: measured(q)
              ? const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                )
              : TextInputType.text,
          decoration: InputDecoration(
            labelText: k == 'date'
                ? '日期 YYYY-MM-DD'
                : measured(q)
                ? "测量值 · ${q['unit']}"
                : '内容',
            errorText:
                !watch.isRunning &&
                    ctrl.text.isNotEmpty &&
                    !accepts(
                      q,
                      measured(q) ? num.tryParse(ctrl.text) : ctrl.text,
                    )
                ? '请检查格式及下限'
                : null,
          ),
          onChanged: update,
        ),
        if (k == 'timer')
          TextButton.icon(
            icon: const Icon(Icons.timer),
            label: Text(watch.isRunning ? '停止并记录' : '开始计时'),
            onPressed: () {
              if (watch.isRunning) {
                tick?.cancel();
                watch.stop();
                ctrl.text = (watch.elapsedMilliseconds / 1000).toStringAsFixed(
                  2,
                );
                update(ctrl.text);
              } else {
                widget.onInput(null);
                watch
                  ..reset()
                  ..start();
                tick = Timer.periodic(const Duration(milliseconds: 100), (_) {
                  ctrl.text = (watch.elapsedMilliseconds / 1000)
                      .toStringAsFixed(2);
                });
                setState(() {});
              }
            },
          ),
      ],
    );
  }
}
