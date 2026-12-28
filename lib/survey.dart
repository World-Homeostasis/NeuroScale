import 'parkinson.dart';

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'references.dart';
import 'store.dart';
import 'session.dart';
import 'components.dart';
import 'theme.dart';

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

  Widget report(Json result) {
    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
    final dims = (result['dimensions'] as Map).entries.toList();
    final items = (result['items'] as List);
    final hasTotal = result['total'] != null;
    final headline = isGrade(s.scale)
        ? "评估报告 · ${gradeLabel(result) ?? '未记录'}"
        : "评估报告 · ${hasTotal ? "总分 ${result['total']}" : (result["complete"] == false ? "未完整 · 无总分" : "仅维度分")}";

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Summary(
          headline,
          widget.temporary != null
              ? "临时结果 · 尚未保存"
              : "提交时间 ${row!['submitted'].toString().replaceFirst('T', ' ').substring(0, 19)}",
          badge: titleOf(s.scale),
          icon: Icons.task_alt_rounded,
          stats: [
            StatBox(
              label: '实际评估',
              value: row!['assessed_at'].toString().substring(5, 10),
              onHero: true,
            ),
            StatBox(label: '计分项', value: '${items.length}', onHero: true),
            StatBox(
              label: '状态',
              value: row!['state'] == 'void'
                  ? '已作废'
                  : row!['state'] != null
                  ? '已替代'
                  : widget.temporary != null
                  ? '待关联'
                  : '已归档',
              onHero: true,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: pal.border),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.schedule_rounded,
                    size: 15,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    "实际评估 ${row!['assessed_at'].toString().substring(0, 16).replaceFirst('T', ' ')}",
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onSurfaceVariant,
                      fontFeatures: tabular,
                    ),
                  ),
                ],
              ),
              if (s.data['manual'] == true)
                MetaPill(
                  "历史补录 · ${s.data['source']}",
                  fg: pal.info,
                  bg: pal.infoBg,
                ),
              if (row!['state'] != null)
                MetaPill(
                  row!['state'] == 'void' ? '已作废 · 不计入统计' : '已被修订替代 · 不计入统计',
                  fg: pal.danger,
                  bg: pal.dangerBg,
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (widget.temporary != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                icon: const Icon(Icons.person_search_outlined, size: 19),
                onPressed: () => Navigator.pop(context, {
                  'action': '关联已有患者',
                  'session': s,
                  'time': row!['assessed_at'],
                }),
                label: const Text('关联已有患者'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.person_add_alt_outlined, size: 18),
                      onPressed: () => Navigator.pop(context, {
                        'action': '新建患者并保存',
                        'session': s,
                        'time': row!['assessed_at'],
                      }),
                      label: const Text('新建患者并保存'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: cs.onSurfaceVariant,
                    ),
                    onPressed: () => Navigator.pop(context, {
                      'action': '不保存并退出',
                      'session': s,
                      'time': row!['assessed_at'],
                    }),
                    child: const Text('不保存并退出'),
                  ),
                ],
              ),
            ],
          )
        else
          OutlinedButton.icon(
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            onPressed: () => Navigator.pop(context),
            label: const Text('返回列表'),
          ),
        if (!isGrade(s.scale)) ...[
          const Section('维度得分'),
          SurfaceGroup(
            children: [
              for (final d in dims)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 13,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          d.key,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          d.value == null ? '—' : '${d.value} 分',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: cs.primary,
                            fontFeatures: tabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
        Section('逐题明细', count: '${items.length} 项'),
        SurfaceGroup(
          children: [
            for (final item in items)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 11,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item['title'],
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            "${item['reason'] ?? item['label']}  ${item['note'] ?? ''}"
                                .trim(),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: cs.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (!isGrade(s.scale))
                      MetaPill(
                        item['score'] == null ? '—' : "${item['score']} 分",
                        fg: item['score'] == null
                            ? cs.onSurfaceVariant
                            : cs.primary,
                        bg: item['score'] == null
                            ? pal.surfaceMuted
                            : cs.primary.withValues(alpha: .10),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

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

  Widget scoreChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    required bool multi,
  }) {
    final cs = Theme.of(context).colorScheme;
    final pal = NeuroPalette.of(context);
    return Material(
      color: selected ? cs.primary : pal.surfaceMuted,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          constraints: const BoxConstraints(minWidth: 58, minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? cs.primary : pal.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (multi && selected) ...[
                Icon(Icons.check_rounded, size: 15, color: cs.onPrimary),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? cs.onPrimary : cs.onSurface,
                  fontFeatures: tabular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget entry(Json q, bool compact) {
    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
    final id = q['id'], k = kindOf(q), value = s.answers[id];
    final answered = accepts(q, value);
    final omitted = s.omissions[id] != null;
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

    final guided = isGuided(s.scale);
    final un =
        guided &&
        s.scale['scale_id'] == 'ns_nihss' &&
        const {
          'arm_l',
          'arm_r',
          'leg_l',
          'leg_r',
          'ataxia',
          'dysarthria',
        }.contains(id);
    final meals = guided && s.scale['scale_id'] == 'ns_als' && id == 'meals';
    final branch = meals && answered ? value[0] : s.data['mealBranch'];
    final options = choices(
      s.scale,
      q,
    ).where((o) => !meals || (branch != null && o['id'].startsWith(branch)));
    final detail = guided ? q['help'] as String : explain(s.scale, q);
    final accentColor = answered
        ? pal.success
        : omitted
        ? pal.info
        : pal.warning;

    return Padding(
      key: ValueKey('entry$id'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: pal.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: compact && !answered && !omitted
                ? pal.warning.withValues(alpha: .35)
                : pal.border,
          ),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (compact)
                Container(
                  width: 3.5,
                  margin: const EdgeInsets.only(left: 9, top: 12, bottom: 12),
                  decoration: BoxDecoration(
                    color: accentColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 12 : 16,
                    compact ? 8 : 16,
                    compact ? 12 : 16,
                    compact ? 12 : 14,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (compact)
                        Theme(
                          data: Theme.of(context)
                              .copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            childrenPadding: const EdgeInsets.only(bottom: 10),
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    prompt(q),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (answered)
                                  MetaPill(
                                    '已填',
                                    fg: pal.success,
                                    bg: pal.successBg,
                                    icon: Icons.check_rounded,
                                  )
                                else if (omitted)
                                  MetaPill(
                                    s.omissions[id],
                                    fg: pal.info,
                                    bg: pal.infoBg,
                                  )
                                else
                                  MetaPill(
                                    '未答',
                                    fg: pal.warning,
                                    bg: pal.warningBg,
                                  ),
                              ],
                            ),
                            subtitle: q['reverse'] == true
                                ? Text(
                                    '反向题 · 选项显示原始分',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: pal.warning,
                                    ),
                                  )
                                : k == 'multi'
                                ? Text(
                                    '可多选',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  )
                                : null,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                margin: const EdgeInsets.only(bottom: 8),
                                decoration: BoxDecoration(
                                  color: pal.surfaceMuted,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  detail,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: cs.onSurfaceVariant,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                              note(q),
                              if (s.scale['missing_value_policy'] ==
                                      'allow_incomplete' &&
                                  !answered) ...[
                                const SizedBox(height: 8),
                                DropdownButton<String>(
                                  hint: const Text('缺失原因'),
                                  isExpanded: true,
                                  value: s.omissions[id],
                                  items: [
                                    for (final reason in reasons)
                                      DropdownMenuItem(
                                        value: reason,
                                        child: Text(
                                          un && reason == '无法评估'
                                              ? 'UN · 无法评估'
                                              : reason,
                                        ),
                                      ),
                                  ],
                                  onChanged: (v) =>
                                      change(() => s.omissions[id] = v),
                                ),
                              ],
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  onPressed: () => clear(q),
                                  icon: const Icon(
                                    Icons.restart_alt_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('清除答案'),
                                ),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        Text(
                          prompt(q),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            height: 1.32,
                            letterSpacing: -0.2,
                          ),
                        ),
                        if (measured(q) ||
                            q['help'] != null ||
                            k != 'single' ||
                            q['reverse'] == true) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: pal.surfaceMuted,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              detail,
                              style: TextStyle(
                                fontSize: 13,
                                color: cs.onSurfaceVariant,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                      ],
                      if (compact &&
                          (guided || isParkinsonPart(s.scale)) &&
                          q['help'] != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(q['help']),
                        ),
                      if (compact && measured(q)) ...[
                        Text(
                          "单位 · ${q['unit']}",
                          style: TextStyle(
                            fontSize: 12.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                      if (meals) ...[
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final key in ['a', 'b'])
                              ChoiceChip(
                                label: Text(
                                  key == 'a' ? '5a · 餐具操作' : '5b · 胃造瘘操作',
                                ),
                                selected: branch == key,
                                showCheckmark: false,
                                onSelected: (_) {
                                  if (branch != key) {
                                    change(() {
                                      s.answers.remove(id);
                                      s.omissions.remove(id);
                                      s.data['mealBranch'] = key;
                                    });
                                  }
                                },
                              ),
                          ],
                        ),
                        if (branch == null) const Text('请先选择适用分支，再选分值。'),
                        const SizedBox(height: 8),
                      ],
                      if (k == 'multi' || k == 'single')
                        (compact &&
                                    !isParkinsonPart(s.scale) &&
                                    !isCommon(s.scale) &&
                                    !isGrade(s.scale)) ||
                                k == 'multi'
                            ? Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final o in options)
                                      scoreChip(
                                        label:
                                            o['label'] == o['score'].toString()
                                            ? "${o['score']} 分"
                                            : "${o['label']} · ${o['score']}",
                                        selected: k == 'multi'
                                            ? value?.contains(o['id']) == true
                                            : value == o['id'],
                                        multi: k == 'multi',
                                        onTap: () {
                                          if (k == 'single') {
                                            set(o['id']);
                                            return;
                                          }
                                          final list = List.of(value ?? []);
                                          if (list.contains(o['id'])) {
                                            list.remove(o['id']);
                                          } else {
                                            list.add(o['id']);
                                          }
                                          set(list.isEmpty ? null : list);
                                        },
                                      ),
                                  ],
                                ),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final o in options)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Material(
                                        color: value == o['id']
                                            ? cs.primary.withValues(alpha: .10)
                                            : pal.surfaceMuted,
                                        borderRadius: BorderRadius.circular(14),
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                          onTap: () => set(o['id']),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 13,
                                            ),
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: Border.all(
                                                color: value == o['id']
                                                    ? cs.primary
                                                    : pal.border,
                                                width: value == o['id']
                                                    ? 1.5
                                                    : 1,
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  value == o['id']
                                                      ? Icons
                                                            .radio_button_checked
                                                      : Icons.radio_button_off,
                                                  color: value == o['id']
                                                      ? cs.primary
                                                      : cs.onSurfaceVariant,
                                                  size: 21,
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Text(
                                                    o['label'],
                                                    style: TextStyle(
                                                      fontSize: 15,
                                                      fontWeight:
                                                          value == o['id']
                                                          ? FontWeight.w700
                                                          : FontWeight.w500,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                if (!isGrade(s.scale))
                                                  MetaPill(
                                                    "${o['score']} ${q['reverse'] == true ? '原始分' : '分'}",
                                                    fg: value == o['id']
                                                        ? cs.primary
                                                        : cs.onSurfaceVariant,
                                                    bg: value == o['id']
                                                        ? cs.primary.withValues(
                                                            alpha: .12,
                                                          )
                                                        : pal.surface,
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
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
                          s.scale['missing_value_policy'] ==
                              'allow_incomplete' &&
                          !answered) ...[
                        const SizedBox(height: 10),
                        DropdownButton<String>(
                          hint: const Text('如无法回答，请选缺失原因'),
                          isExpanded: true,
                          value: s.omissions[id],
                          items: [
                            for (final reason in reasons)
                              DropdownMenuItem(
                                value: reason,
                                child: Text(
                                  un && reason == '无法评估' ? 'UN · 无法评估' : reason,
                                ),
                              ),
                          ],
                          onChanged: (v) => change(() => s.omissions[id] = v),
                        ),
                      ],
                      if (!compact) ...[const SizedBox(height: 10), note(q)],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget note(Json q) => TextFormField(
    key: ValueKey(q['id']),
    initialValue: s.notes[q['id']],
    decoration: const InputDecoration(labelText: '本题备注', isDense: true),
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
          if (compact) ...[
            for (final item in items)
              KeyedSubtree(
                key: anchors.putIfAbsent(item['id'], () => GlobalKey()),
                child: entry(item, true),
              ),
          ] else ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  for (final (n, item) in items.indexed) ...[
                    if (n > 0) const SizedBox(width: 6),
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(
                        "${n + 1}${s.answers[item['id']] == null ? '' : ' 已答'}",
                        style: const TextStyle(fontFeatures: tabular),
                      ),
                      selected: i == n,
                      onSelected: (_) => go(n),
                    ),
                  ],
                ],
              ),
            ),
            entry(q, false),
            const SizedBox(height: 4),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: i == 0 ? null : () => go(i - 1),
                  icon: const Icon(Icons.chevron_left_rounded, size: 18),
                  label: const Text('上一题'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => clear(q),
                  child: const Text('清除答案'),
                ),
                const Spacer(),
                FilledButton.tonalIcon(
                  onPressed: i == items.length - 1 ? null : () => go(i + 1),
                  icon: const Icon(Icons.chevron_right_rounded, size: 18),
                  label: const Text('下一题'),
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
    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
    final result = s.data['result'];
    final full = s.data['compact'] == true;
    final missing = result == null ? s.missing.length : 0;
    final totalCount = s.visible.length;
    final doneCount = totalCount - s.missing.length;
    final current = result == null ? s.calculate() : null;
    final total = current?['total'];
    final subtotal = current == null
        ? 0
        : (current['items'] as List).fold<int>(
            0,
            (a, b) => a + ((b['score'] ?? 0) as int),
          );
    final saveOk = status == '已保存';
    final saveFail = status.contains('失败');

    return Scaffold(
      bottomNavigationBar: result != null
          ? null
          : Container(
              decoration: BoxDecoration(
                color: pal.surface,
                border: Border(top: BorderSide(color: pal.border)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (full && missing > 0)
                              FilledButton.tonalIcon(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 38),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                  ),
                                  backgroundColor: pal.warningBg,
                                  foregroundColor: pal.warning,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: busy ? null : locateMissing,
                                icon: const Icon(Icons.my_location, size: 16),
                                label: Text(
                                  '定位未答 ($missing)',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: tabular,
                                  ),
                                ),
                              )
                            else if (s.conflict != null)
                              const MetaPill('请核对天数')
                            else if (missing == 0)
                              MetaPill(
                                isGrade(s.scale)
                                    ? (gradeLabel(current!) ?? '未记录')
                                    : total == null
                                    ? '仅报告维度分'
                                    : '总分 $total',
                                fg: pal.success,
                                bg: pal.successBg,
                                icon: Icons.check_circle_outline_rounded,
                              )
                            else
                              MetaPill('已答 $doneCount/$totalCount'),
                            if (widget.temporary == null)
                              if (saveFail)
                                TextButton(
                                  onPressed: busy ? null : () => change(() {}),
                                  child: Text(
                                    status,
                                    style: TextStyle(
                                      color: pal.danger,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                )
                              else
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: saveOk
                                            ? pal.success
                                            : pal.warning,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      status,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: !busy && s.canSubmit ? finish : null,
                        child: Text(widget.temporary == null ? '提交评估' : '查看结果'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      appBar: AppBar(
        title: Text(widget.temporary != null ? "临时评分" : "PID ${r['pid']}"),
        actions: [
          IconButton(
            tooltip: '来源与文献',
            onPressed: () => showReferences(context, s.scale),
            icon: const Icon(Icons.menu_book_outlined),
          ),
          if (result == null)
            TextButton.icon(
              onPressed: () =>
                  change(() => s.data['compact'] = s.data['compact'] != true),
              icon: Icon(
                full
                    ? Icons.view_carousel_outlined
                    : Icons.view_agenda_outlined,
                size: 18,
              ),
              label: Text(full ? '切换到逐题' : '切换到整表'),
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
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                const DemoNotice(),
                if (result == null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
                    decoration: BoxDecoration(
                      color: pal.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: pal.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                "${widget.phase ?? r['assessed_at'].toString().substring(0, 10)} · ${titleOf(s.scale)} v${r['version']}",
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: tabular,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            MetaPill(
                              '$doneCount/$totalCount',
                              fg: missing == 0 ? pal.success : cs.primary,
                              bg: missing == 0
                                  ? pal.successBg
                                  : cs.primary.withValues(alpha: .10),
                            ),
                          ],
                        ),
                        if (isStarter(s.scale)) ...[
                          const SizedBox(height: 3),
                          Text(
                            s.conflict ??
                                (isCommon(s.scale)
                                    ? (s.scale['metadata']['warning'] ??
                                          '仅供虚构数据练习')
                                    : scoreSheet(s.scale)
                                    ? '请按院内原表录入各项分数，不可评项请留缺失'
                                    : '2019 中国共识表 1 · 仅计算分数'),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            minHeight: 6,
                            backgroundColor: pal.surfaceMuted,
                            value: totalCount == 0 ? 0 : doneCount / totalCount,
                          ),
                        ),
                        if (full &&
                            missing > 0 &&
                            current != null &&
                            s.scale['scoring_rules'] == 'sum' &&
                            doneCount > 0) ...[
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Text(
                                '已填小计 $subtotal 分',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: cs.primary,
                                  fontFeatures: tabular,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '· 未答 $missing 项',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: pal.warning,
                                  fontFeatures: tabular,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                Expanded(
                  child: ListView(
                    key: ValueKey((result == null, full)),
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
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
    final pal = NeuroPalette.of(context);
    void update(String x) {
      final v = measured(q) ? num.tryParse(x) : x;
      widget.onInput(accepts(q, v) ? v : null);
      setState(() {});
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: ctrl,
          readOnly: watch.isRunning,
          style: TextStyle(
            fontSize: k == 'timer' ? 18 : 15,
            fontWeight: k == 'timer' ? FontWeight.w700 : FontWeight.w500,
            fontFeatures: tabular,
          ),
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
                ? k == 'count'
                      ? '请输入 0 至 ${q["maximum"]} 的整数'
                      : '请检查格式及下限'
                : null,
          ),
          onChanged: update,
        ),
        if (k == 'timer') ...[
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            style: watch.isRunning
                ? FilledButton.styleFrom(
                    backgroundColor: pal.dangerBg,
                    foregroundColor: pal.danger,
                  )
                : null,
            icon: Icon(
              watch.isRunning ? Icons.stop_rounded : Icons.timer_outlined,
              size: 19,
            ),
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
      ],
    );
  }
}
