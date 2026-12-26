part of 'main.dart';

bool dateOK(String x) {
  if (x.isEmpty) return true;
  if (!RegExp(r'^[1-9]\d{3}(-\d{2}(-\d{2})?)?$').hasMatch(x)) return false;
  final full = x.length == 4
      ? '$x-01-01'
      : x.length == 7
      ? '$x-01'
      : x;
  return DateTime.tryParse(full)?.toIso8601String().substring(0, 10) == full;
}

String range(Json d) {
  if (d['scoring_rules'] == 'dimensions_only' ||
      d['items'].any((q) => kindOf(q) != 'single') ||
      d['items'].any((q) => q['when'] != null)) {
    return rules[d['scoring_rules']]!;
  }
  final lo = <int>[], hi = <int>[];
  for (final q in d['items']) {
    final l = choices(d, q).map((a) => a['score'] as int).toList()..sort();
    lo.add(l.first);
    hi.add(l.last);
  }
  String bound(List<int> a) {
    final sum = a.reduce((x, y) => x + y);
    return switch (d['scoring_rules']) {
      'mean' => (sum / a.length).toStringAsFixed(2),
      'max' => (a..sort()).last.toString(),
      _ => sum.toString(),
    };
  }

  return '${bound(lo)}–${bound(hi)} 分';
}

String dateText(dynamic x) =>
    x.toString().replaceFirst('T', ' ').substring(0, 16);
Json bodyOf(Json r) => jsonDecode(r['body']);
String stateLabel(Json r) => const {
  'draft': '草稿',
  'valid': '有效',
  'void': '已作废',
  'replaced': '已被替代',
}[r['status']]!;
Future<String?> ask(
  BuildContext context,
  String title, {
  bool secret = false,
}) async {
  String a = '', b = '';
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, u) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                obscureText: secret,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: secret ? '备份密码（至少 12 位）' : '原因（必填）',
                ),
                onChanged: (v) => u(() => a = v),
              ),
              if (secret && title.startsWith('创建'))
                TextField(
                  obscureText: true,
                  decoration: const InputDecoration(labelText: '再次输入，遗失无法恢复'),
                  onChanged: (v) => u(() => b = v),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed:
                a.trim().isEmpty ||
                    secret &&
                        (a.length < 12 || title.startsWith('创建') && a != b)
                ? null
                : () => Navigator.pop(c, a),
            child: const Text('确认'),
          ),
        ],
      ),
    ),
  );
}

Future<void> backup(BuildContext context, WidgetRef ref, bool restore) async {
  try {
    final pass = await ask(
      context,
      restore ? '恢复加密备份' : '创建加密备份',
      secret: true,
    );
    if (pass == null || !context.mounted) return;
    final input = restore
        ? await files.invokeMethod<Uint8List>('openBackup')
        : utf8.encode(jsonEncode(await db.snapshot()));
    if (input == null) return;
    if (input.length > 33554432 || (!restore && input.length > 33554384)) {
      throw StateError('超出限制');
    }
    final output = await files.invokeMethod<Uint8List>(
      restore ? 'unseal' : 'seal',
      {'password': pass, 'bytes': input},
    );
    if (!context.mounted || output == null) return;
    if (!restore) {
      if (await files.invokeMethod<bool>('save', {
            'bytes': output,
            'name': 'NeuroScale-${DateTime.now().millisecondsSinceEpoch}.nsb',
            'mime': 'application/octet-stream',
          }) !=
          true) {
        return;
      }
    } else {
      final Json data = jsonDecode(utf8.decode(output));
      final temp = Store(NativeDatabase.memory());
      try {
        await temp.restore(data);
      } finally {
        await temp.close();
      }
      if (!context.mounted) return;
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('确认覆盖本机全部数据？'),
          content: Text(
            "已校验 · ${data['patients'].length} 位患者，${data['assessments'].length} 条评估。恢复会替换所有档案、草稿、量表和设置。请先另存现有备份。",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('覆盖并恢复'),
            ),
          ],
        ),
      );
      if (yes != true) return;
      await db.restore(data);
      await seedScales(db);
      prefs.clear();
      for (final r in await db.rows('SELECT * FROM prefs')) {
        prefs[r['k']] = r['v'];
      }
      if (!context.mounted) return;
      ref.invalidate(appearance);
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(restore ? '已恢复完整备份' : '加密备份已保存')));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('操作失败，请检查密码、文件完整性和大小（限 32 MiB）')),
      );
    }
  }
}

extension _Workflow on _HomeState {
  Widget library() {
    final recent = records.map((r) => r['scale_id']).toSet().toList();
    final found = scales.where((d) {
      final id = d['scale_id'];
      final m = d['metadata'];
      return (group == '已停用') == (prefs['off.$id'] == '1') &&
          (group != '收藏' || prefs['star.$id'] == '1') &&
          (group != '最近使用' || recent.contains(id)) &&
          (group != '自定义' || !isStarter(d) && id != 'tiles') &&
          (disease == null || d['disease_category'] == disease) &&
          "${titleOf(d)} ${m['abbreviation'] ?? ''} ${d['disease_category']}"
              .toLowerCase()
              .contains(query.toLowerCase());
    }).toList();
    if (group != '最近使用') {
      final pos = {for (final (n, d) in scales.indexed) d['scale_id']: n};
      found.sort((a, b) {
        int priority(Json d) => prefs['star.${d['scale_id']}'] == '1'
            ? 0
            : isStarter(d)
            ? 1
            : d['scale_id'] == 'tiles'
            ? 3
            : 2;
        final rank = priority(a).compareTo(priority(b));
        return rank != 0
            ? rank
            : pos[a['scale_id']]!.compareTo(pos[b['scale_id']]!);
      });
    }
    if (group == '最近使用') {
      found.sort(
        (a, b) => recent
            .indexOf(a['scale_id'])
            .compareTo(recent.indexOf(b['scale_id'])),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          key: const ValueKey('catalog'),
          initialValue: query,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: '找量表，如 MG、脑出血、NIHSS',
          ),
          onChanged: (v) => refresh(() => query = v.trim()),
        ),
        Wrap(
          spacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final g in ['全部', '收藏', '最近使用'])
              ChoiceChip(
                showCheckmark: false,
                label: Text(g),
                selected: group == g,
                onSelected: (_) => refresh(() {
                  group = g;
                  if (g == '全部') disease = null;
                }),
              ),
            PopupMenuButton<String>(
              tooltip: '更多筛选',
              onSelected: (v) => refresh(() {
                if (v.startsWith('group:')) {
                  group = v.substring(6);
                  disease = null;
                } else {
                  disease = v.isEmpty ? null : v.substring(9);
                }
              }),
              itemBuilder: (_) => [
                for (final g in ['自定义', '已停用'])
                  PopupMenuItem(value: 'group:$g', child: Text(g)),
                const PopupMenuDivider(),
                const PopupMenuItem(value: '', child: Text('全部分类')),
                for (final v
                    in scales
                        .map((d) => d['disease_category'] as String)
                        .toSet())
                  PopupMenuItem(value: 'category:$v', child: Text(v)),
              ],
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [Icon(Icons.tune, size: 16), Text(' 筛选')],
                ),
              ),
            ),
          ],
        ),
        if (disease != null || group == '自定义' || group == '已停用')
          Align(
            alignment: Alignment.centerLeft,
            child: InputChip(
              label: Text([if (group != '全部') group, ?disease].join(' · ')),
              onDeleted: () => refresh(() {
                group = '全部';
                disease = null;
              }),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                '${found.length} 个量表',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            PopupMenuButton<String>(
              itemBuilder: (_) => [
                for (final x in ['导入量表', '创建量表', '量表组合'])
                  PopupMenuItem(value: x, child: Text(x)),
              ],
              onSelected: (x) => guard(
                () => x == '量表组合' ? rounds() : manage(load: x == '导入量表'),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.add, size: 18),
                    Text('量表工具'),
                    Icon(Icons.arrow_drop_down),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (found.isEmpty) const Text('暂无符合条件的量表'),
        for (final d in found) scaleCard(d),
      ],
    );
  }

  Widget scaleCard(Json d) {
    final id = d['scale_id'], m = d['metadata'];
    final fav = prefs['star.$id'] == '1', off = prefs['off.$id'] == '1';
    Future<void> toggle(String key, bool value) async {
      await db.pref(key, value ? '1' : '0');
      await reload();
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    "${m['abbreviation'] ?? ''} ${titleOf(d)}".trim(),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: '收藏量表',
                  onPressed: () => guard(() => toggle('star.$id', !fav)),
                  icon: Icon(
                    fav ? Icons.star : Icons.star_border,
                    color: fav ? Colors.amber.shade700 : null,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '量表管理',
                  itemBuilder: (_) => [
                    for (final k in [
                      '预览量表',
                      '评分规则',
                      '编辑新版',
                      '复制',
                      '导出量表',
                      '分享量表',
                      '历史版本',
                      '选择活动版本',
                      off ? '恢复' : '停用',
                    ])
                      PopupMenuItem(value: k, child: Text(k)),
                  ],
                  onSelected: (k) => guard(() async {
                    if (k == '编辑新版' || k == '复制') {
                      return manage(source: d, copy: k == '复制');
                    }
                    if (k == '选择活动版本') return selectVersion(d);
                    if (k == '导出量表') return exportScale(d);
                    if (k == '分享量表') {
                      await files.invokeMethod('share', {
                        'name': '$id-v${d["version"]}.scale.json',
                        'bytes': utf8.encode(packageText(d)),
                      });
                      return;
                    }
                    if (k == '停用' || k == '恢复') return toggle('off.$id', !off);
                    final defs = k == '历史版本'
                        ? [
                            for (final r in await db.rows(
                              'SELECT definition FROM versions WHERE scale_id=? ORDER BY version DESC',
                              [id],
                            ))
                              jsonDecode(r['definition']) as Json,
                          ]
                        : [d];
                    if (!mounted) return;
                    await showDialog<void>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: Text(k),
                        content: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final a in defs) ...[
                                Text(
                                  "${titleOf(a)} v${a['version']} · ${rules[a['scoring_rules']]}\n${policies[a['missing_value_policy']]}\n${a['metadata']['direction']} · 各维度求和",
                                ),
                                for (final q in a['items'])
                                  Text(
                                    "\n${q['title']} · ${q['dimension']}${q['reverse'] == true ? '（反向）' : ''}${q['when'] != null ? '（条件显示）' : ''}\n${explain(a, q)}",
                                  ),
                              ],
                            ],
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('关闭'),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ],
            ),
            Text(
              "${d['items'].length} 项 · ${range(d)} · ${isStarter(d) ? (scoreSheet(d) ? '按原表录分' : '分项计分 · 共识版') : d['disease_category']}",
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                if (!off)
                  TextButton.icon(
                    onPressed: () => guard(() => quick(d)),
                    icon: const Icon(Icons.bolt, size: 18),
                    label: const Text('临时评分'),
                  ),
                FilledButton(
                  onPressed: () => guard(
                    () => off ? toggle('off.$id', false) : pickPatient(d),
                  ),
                  child: Text(off ? '恢复' : '开始评估'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> pickPatient(Json d, {Json? pack, Json? quickResult}) async {
    String q = '';
    final p = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => StatefulBuilder(
        builder: (c, u) => Padding(
          padding: MediaQuery.viewInsetsOf(c),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(pack?['name'] ?? titleOf(d)),
                subtitle: Text(
                  quickResult != null
                      ? '将这次结果保存给谁？'
                      : pack == null
                      ? '这次怎么评？'
                      : '组合需要关联患者以便中断后继续',
                ),
              ),
              if (pack == null && quickResult == null)
                ListTile(
                  leading: const Icon(Icons.bolt),
                  title: const Text('直接评分，暂不建档'),
                  subtitle: const Text('评完再选患者、新建档案或不保存'),
                  onTap: () => Navigator.pop(c, {'action': 'quick'}),
                ),
              ListTile(
                leading: const Icon(Icons.person_add_alt),
                title: const Text('新建患者'),
                subtitle: const Text('编号已自动生成，其他资料可稍后填'),
                onTap: () => Navigator.pop(c, {'action': 'add'}),
              ),
              if (patients.any((a) => a['archived'] == 0))
                const Section('选择已有患者'),
              if (patients.any((a) => a['archived'] == 0))
                TextField(
                  decoration: const InputDecoration(hintText: '搜索 PID 或姓名'),
                  onChanged: (v) => u(() => q = v),
                ),

              for (final a in patients.where(
                (a) =>
                    a['archived'] == 0 &&
                    person(a).toLowerCase().contains(q.toLowerCase()),
              ))
                ListTile(
                  title: Text(person(a)),
                  onTap: () => Navigator.pop(c, a),
                ),
            ],
          ),
        ),
      ),
    );
    if (p != null && mounted) {
      if (p['action'] == 'quick') return quick(d);
      final who = p['action'] == 'add' ? await add() : p;
      if (who != null && mounted) {
        await start(who, d, pack: pack, quickResult: quickResult);
      }
    }
  }

  Future<Json?> manualForm(Json d) async {
    final a = <String, dynamic>{}, values = <String, String>{};
    String error = '', source = '';
    return showDialog<Json>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, u) => AlertDialog(
          title: const Text('历史补录'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${titleOf(d)} · 只填已知结果，未填不推算'),
                TextField(
                  decoration: const InputDecoration(labelText: '来源（必填）'),
                  onChanged: (v) => source = v.trim(),
                ),
                for (final k in [
                  '总分',
                  for (final dim in d['dimensions']) '维度 · $dim',
                ])
                  TextField(
                    decoration: InputDecoration(labelText: k),
                    onChanged: (v) => values[k] = v.trim(),
                  ),
                ExpansionTile(
                  title: const Text('已知条目'),
                  children: [
                    for (final q in d['items'])
                      if (kindOf(q) != 'single') ...[
                        Text(prompt(q)),
                        if (kindOf(q) == 'multi')
                          MultiManual(q: q, d: d, answers: a)
                        else
                          Reading(
                            q: q,
                            initial: null,
                            onInput: (v) {
                              if (v == null) {
                                a.remove(q['id']);
                              } else {
                                a[q['id']] = v;
                              }
                            },
                          ),
                      ] else
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          decoration: InputDecoration(labelText: q['title']),
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text('未记录'),
                            ),
                            for (final o in choices(d, q))
                              DropdownMenuItem(
                                value: o['id'],
                                child: Text(o['label']),
                              ),
                          ],
                          onChanged: (v) {
                            if (v == '') {
                              a.remove(q['id']);
                            } else {
                              a[q['id']] = v;
                            }
                          },
                        ),
                  ],
                ),
                Text(error),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  num? read(String k) =>
                      (values[k] ?? '').isEmpty ? null : num.parse(values[k]!);
                  final m = {
                    'source': source,
                    'total': read('总分'),
                    'dimensions': {
                      for (final dim in d['dimensions']) dim: read('维度 · $dim'),
                    },
                    'answers': a,
                  };
                  manualBody(d, m);
                  Navigator.pop(c, m);
                } catch (_) {
                  u(() => error = '请核对来源、数字和条件题，至少填写一项');
                }
              },
              child: const Text('保存补录'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> start(
    Json p,
    Json chosen, {
    String? same,
    Json? pack,
    Json? quickResult,
  }) async {
    final visits = await db.rows(
      'SELECT * FROM encounters WHERE patient=? ORDER BY encounter_date DESC,rowid DESC',
      [p['id']],
    );
    if (!mounted) return;
    String node = '';
    DateTime at = quickResult == null
            ? DateTime.now()
            : DateTime.parse(quickResult['time']),
        date = at;
    bool manual = false, custom = false;
    final option = same != null
        ? visits.firstWhere((v) => v['id'] == same)
        : await showModalBottomSheet<Json>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (c) => StatefulBuilder(
              builder: (c, u) => ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    title: Text('核对患者 · ${person(p)}'),
                    subtitle: Text(
                      pack == null
                          ? "${titleOf(chosen)} v${chosen['version']}"
                          : "${pack['name']} · ${members(pack).map(titleOf).join(' → ')}",
                    ),
                  ),
                  for (final kind in ['初诊', '随访'])
                    ListTile(
                      leading: const Icon(Icons.add),
                      title: Text('新建$kind'),
                      onTap: () => Navigator.pop(c, {'kind': kind}),
                    ),
                  for (final v in visits)
                    ListTile(
                      title: Text("沿用${v['kind']} · ${v['encounter_date']}"),
                      onTap: () => Navigator.pop(c, v),
                    ),
                  ExpansionTile(
                    maintainState: true,
                    leading: const Icon(Icons.tune),
                    title: const Text('高级'),
                    subtitle: Text(
                      manual
                          ? '历史补录已开启'
                          : custom || node.isNotEmpty || at != date
                          ? '已调整评估信息'
                          : '补录、日期、随访节点及其他就诊类型',
                    ),
                    children: [
                      ListTile(
                        leading: const Icon(Icons.schedule),
                        title: Text('实际评估 · ${dateText(at)}'),
                        onTap: () async {
                          final day = await showDatePicker(
                            context: c,
                            initialDate: at,
                            firstDate: DateTime(1900),
                            lastDate: DateTime.now(),
                          );
                          if (day == null || !c.mounted) return;
                          final t = await showTimePicker(
                            context: c,
                            initialTime: TimeOfDay.fromDateTime(at),
                          );
                          if (t != null && c.mounted) {
                            u(() {
                              at = day.add(
                                Duration(hours: t.hour, minutes: t.minute),
                              );
                              if (!custom) date = day;
                            });
                          }
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: TextField(
                          decoration: const InputDecoration(
                            labelText: '随访节点（选填，如基线、4周）',
                          ),
                          onChanged: (v) => u(() => node = v.trim()),
                        ),
                      ),
                      if (pack == null && quickResult == null)
                        SwitchListTile(
                          title: const Text('历史补录'),
                          value: manual,
                          onChanged: (v) => u(() => manual = v),
                        ),
                      ListTile(
                        title: Text(
                          '新就诊日期 · ${date.toString().substring(0, 10)}',
                        ),
                        onTap: () async {
                          final day = await showDatePicker(
                            context: c,
                            initialDate: date,
                            firstDate: DateTime(1900),
                            lastDate: DateTime.now(),
                          );
                          if (day != null && c.mounted) {
                            u(() {
                              date = day;
                              custom = true;
                            });
                          }
                        },
                      ),
                      ExpansionTile(
                        title: const Text('其他就诊类型'),
                        children: [
                          for (final k in [
                            '门诊复诊',
                            '入院',
                            '出院',
                            '住院期间',
                            '电话随访',
                            '线上随访',
                            '其他',
                          ])
                            ListTile(
                              title: Text(k),
                              onTap: () => Navigator.pop(c, {'kind': k}),
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
    if (option == null || !mounted) return;
    if (node.isEmpty && option['id'] != null) {
      final r = records.where((r) => r['visit'] == option['id']).firstOrNull;
      if (r != null) node = bodyOf(r)['node'] ?? '';
    }
    if (pack != null) {
      final run = await db.beginRound(
        pack,
        p['id'],
        option['kind'],
        at.toIso8601String(),
        date.toString().substring(0, 10),
        node,
        visit: option['id'],
      );
      await reload();
      if (mounted) await progress(run, first: true);
      return;
    }
    final input = manual ? await manualForm(chosen) : null;
    if (manual && input == null) return;
    final id = await db.transaction(() async {
      final result = await db.start(
        p['id'],
        option['kind'],
        visit: option['id'],
        scaleId: chosen['scale_id'],
        expected: chosen['version'],
        assessed: at.toIso8601String(),
        encounterDate: date.toString().substring(0, 10),
        manual: input,
        node: node,
      );
      if (quickResult != null) {
        final Session temp = quickResult['session'];
        temp.data['node'] = node;
        await db.save(result, temp, submit: true);
      }
      return result;
    });
    if (quickResult != null) {
      quickResult['saved'] = true;
    }
    currentVisit = (await db.rows('SELECT visit FROM assessments WHERE id=?', [
      id,
    ])).single['visit'];
    if (mounted) await open(id);
  }

  Future<void> correction(Json r, bool voidIt) async {
    final why = await ask(
      context,
      voidIt ? '作废评估 · 保留原始记录' : '修订评估 · 提交新版后替代原记录',
    );
    if (why == null || !mounted) return;
    final b = bodyOf(r);
    Json? m;
    if (!voidIt && b['manual'] == true) {
      m = await manualForm(b['scale']);
      if (m == null) return;
    }
    final id = await db.correct(r['id'], why, voidIt: voidIt, manual: m);
    if (id != null && mounted) {
      await open(id);
    } else {
      await reload();
    }
  }

  Widget record(Json r) {
    final b = bodyOf(r), res = b['result'];
    final why = r['reason'] ?? r['explanation'];
    return Card(
      child: ListTile(
        onTap: () => open(r['id']),
        title: Text("${person(r)} · ${r['kind']}"),
        subtitle: Text(
          "${titleOf(b['scale'])} v${r['version']} · ${dateText(r['assessed_at'])}\n${b['manual'] == true ? '历史补录 · ' : ''}${res == null ? '草稿 · 继续评估' : '${stateLabel(r)} · 总分 ${res['total'] ?? '—'}'}${why == null ? '' : '\n${r["parent"] != null ? "修订记录 · " : ""}$why'}",
        ),
        trailing: r['submitted'] != null
            ? PopupMenuButton<String>(
                tooltip: '评估管理',
                itemBuilder: (_) => [
                  for (final k in [
                    if (validRecord(r)) ...['修订', '作废'],
                    '修订历史',
                  ])
                    PopupMenuItem(value: k, child: Text(k)),
                ],
                onSelected: (k) => guard(() async {
                  if (k != '修订历史') return correction(r, k == '作废');
                  final ids = {r['id']};
                  for (var i = 0; i < records.length; i++) {
                    for (final a in records) {
                      if (a['parent'] != null &&
                          (ids.contains(a['id']) ||
                              ids.contains(a['parent']))) {
                        ids.addAll([a['id'], a['parent']]);
                      }
                    }
                  }
                  await showDialog<void>(
                    context: context,
                    builder: (c) => SimpleDialog(
                      title: const Text('修订历史'),
                      children: [
                        for (final a in records.where(
                          (a) => ids.contains(a['id']),
                        ))
                          ListTile(
                            title: Text(
                              "${stateLabel(a)} · ${dateText(a['changed'] ?? a['updated_at'])}",
                            ),
                            subtitle: Text(
                              "${a['explanation'] ?? '原始记录'} ${a['reason'] ?? ''}",
                            ),
                            onTap: () {
                              Navigator.pop(c);
                              open(a['id']);
                            },
                          ),
                      ],
                    ),
                  );
                }),
              )
            : const Icon(Icons.chevron_right),
      ),
    );
  }

  Widget detail(Json p) {
    final h = records.where((r) => r['patient'] == p['id']).toList(),
        v = h.where(validRecord).toList(),
        draft = h.where((r) => r['status'] == 'draft');
    final Json info = jsonDecode(p['info']);
    final archived = p['archived'] == 1;
    return ListView(
      key: PageStorageKey('detail${p['id']}'),
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => refresh(() => selected = null),
              icon: const Icon(Icons.arrow_back),
            ),
            const Expanded(child: Text('患者详情')),
            TextButton(onPressed: () => add(p), child: const Text('编辑')),
            TextButton(
              onPressed: () => guard(() async {
                await db.customStatement(
                  'UPDATE patients SET archived=? WHERE id=?',
                  [archived ? 0 : 1, p['id']],
                );
                selected = null;
                await reload();
              }),
              child: Text(archived ? '恢复' : '归档'),
            ),
          ],
        ),
        Summary(
          person(p),
          "${h.map((r) => r['visit']).toSet().length} 次就诊",
          icon: Icons.person_outline,
        ),
        Text(
          "${info['主要诊断'] ?? '未填诊断'} · ${v.length} 次有效评估 · ${draft.length} 份草稿\n最近评估 ${v.isEmpty ? '—' : dateText(v.first['assessed_at'])}",
        ),
        if (!archived) ...[
          TextButton.icon(
            onPressed: () => guard(() => rounds(patient: p)),
            icon: const Icon(Icons.playlist_play),
            label: const Text('量表组合与续评'),
          ),
          if (runs(p).isNotEmpty)
            TextButton(
              onPressed: () => guard(() => repeat(p, runs(p).first)),
              child: Text("复用上次组合 · ${runs(p).first['name']}"),
            ),
        ],
        if (info.isNotEmpty)
          ExpansionTile(
            title: const Text('基本资料'),
            children: [
              for (final e in info.entries)
                ListTile(title: Text('${e.key} · ${e.value}')),
            ],
          ),
        if (!archived)
          FilledButton(
            onPressed: () => guard(() => choose(p)),
            child: Text(
              available.length == 1
                  ? '评估 · ${titleOf(available.single)}'
                  : '选择量表并评估',
            ),
          ),
        if (v.isNotEmpty)
          TextButton(
            onPressed: () => guard(() => exportData(context, v)),
            child: const Text('导出该患者数据'),
          ),
        for (final a in draft) record(a),
        Wrap(
          spacing: 8,
          children: [
            for (final k in ['按量表', '按就诊'])
              ChoiceChip(
                label: Text(k),
                selected: detailMode == k,
                onSelected: (_) => refresh(() => detailMode = k),
              ),
          ],
        ),
        if (detailMode == '按就诊')
          for (final visit
              in (h.toList()..sort(
                    (a, b) =>
                        b['encounter_date'].compareTo(a['encounter_date']),
                  ))
                  .map((a) => a['visit'])
                  .toSet()) ...[
            Section(
              "${h.firstWhere((r) => r['visit'] == visit)['kind']} · ${h.firstWhere((r) => r['visit'] == visit)['encounter_date']}",
            ),
            if (!archived)
              TextButton(
                onPressed: () => guard(() => choose(p, same: visit)),
                child: const Text('本次就诊加测'),
              ),
            for (final r in h.where(
              (r) => r['visit'] == visit && r['submitted'] != null,
            ))
              record(r),
          ]
        else
          for (final key in h.map((r) => r['version_id']).toSet())
            groupView(p, h.where((r) => r['version_id'] == key).toList()),
      ],
    );
  }

  Widget groupView(Json p, List<Json> h) {
    final v = h.where(validRecord).toList();
    final d = bodyOf(h.first)['scale'],
        active = available
            .where((s) => s['scale_id'] == d['scale_id'])
            .firstOrNull;
    num? score(int n) => n < v.length ? bodyOf(v[n])['result']['total'] : null;
    final a = score(0), b = score(1);
    final delta = a == null || b == null
        ? '—'
        : "${a > b ? '+' : ''}${num.parse((a - b).toStringAsFixed(2))}";
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text("${titleOf(d)} v${d['version']} · ${v.length} 次"),
            subtitle: Text(
              "最近 ${a ?? '—'}　上次 ${b ?? '—'}　变化 $delta\n${d['metadata']['direction']}",
            ),
          ),
          if (v.isNotEmpty)
            TextButton.icon(
              icon: const Icon(Icons.show_chart),
              label: const Text('趋势与逐题对比'),
              onPressed: () => compare(v.reversed.toList()),
            ),
          if (p['archived'] == 0 && active != null)
            TextButton(
              onPressed: () => guard(() => start(p, active)),
              child: Text("再次评估 · v${active['version']}"),
            ),
          for (final r in h.where((r) => r['submitted'] != null)) record(r),
        ],
      ),
    );
  }
}
