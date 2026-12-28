// 把目录、患者、就诊和历史操作接到 Store。页面筛选结果与数据库有效状态分开处理。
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
  if (isGrade(d) ||
      d['scoring_rules'] == 'dimensions_only' ||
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
      // 先在内存库演练整库恢复，用户确认后才替换本机数据并补齐预置。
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
  // 最近使用沿用记录查询次序去重。普通列表同优先级按原目录排列，置顶区只在默认视图分出。
  Widget library() {
    final recentScaleIds = records.map((r) => r['scale_id']).toSet().toList();
    final matchingScales = scales.where((d) {
      final id = d['scale_id'];
      return (group == '已停用') == (prefs['off.$id'] == '1') &&
          (group != '收藏' || prefs['star.$id'] == '1') &&
          (group != '最近使用' || recentScaleIds.contains(id)) &&
          (group != '自定义' || !isStarter(d) && id != 'tiles') &&
          matchesScale(d, query);
    }).toList();
    if (group != '最近使用') {
      final originalPositions = {for (final (n, d) in scales.indexed) d['scale_id']: n};
      matchingScales.sort((a, b) {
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
            : originalPositions[a['scale_id']]!.compareTo(originalPositions[b['scale_id']]!);
      });
    }
    if (group == '最近使用') {
      matchingScales.sort(
        (a, b) => recentScaleIds
            .indexOf(a['scale_id'])
            .compareTo(recentScaleIds.indexOf(b['scale_id'])),
      );
    }
    final sections = shelves(matchingScales);
    final filter = disease != null && sections.containsKey(disease)
        ? disease
        : null;
    if (filter != null) matchingScales.removeWhere((d) => shelfOf(d) != filter);
    final pinned = group == '全部' && filter == null && query.isEmpty
        ? matchingScales.where((d) => prefs['star.${d["scale_id"]}'] == '1').toList()
        : <Json>[];
    final unpinnedScales = matchingScales.where((d) => !pinned.contains(d)).toList();
    final categories = shelves(unpinnedScales);
    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          key: const ValueKey('catalog'),
          initialValue: query,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search_rounded, size: 20),
            hintText: '搜索名称、缩写或疾病，如帕金森、GCS',
          ),
          onChanged: (v) => refresh(() {
            query = v.trim();
            disease = null;
          }),
        ),
        const SizedBox(height: 10),
        if (advanced)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final g in ['全部', '收藏', '最近使用']) ...[
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(g),
                    selected: group == g,
                    onSelected: (_) => refresh(() {
                      group = g;
                      disease = null;
                    }),
                  ),
                  const SizedBox(width: 6),
                ],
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
                    for (final v in sections.keys)
                      PopupMenuItem(value: 'category:$v', child: Text(v)),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color:
                          (disease != null || group == '自定义' || group == '已停用')
                          ? cs.primary.withValues(alpha: .10)
                          : pal.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color:
                            (disease != null ||
                                group == '自定义' ||
                                group == '已停用')
                            ? cs.primary.withValues(alpha: .4)
                            : pal.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.tune_rounded,
                          size: 16,
                          color:
                              (disease != null ||
                                  group == '自定义' ||
                                  group == '已停用')
                              ? cs.primary
                              : cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '筛选',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color:
                                (disease != null ||
                                    group == '自定义' ||
                                    group == '已停用')
                                ? cs.primary
                                : cs.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (sections.length > 1) ...[
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final name in <String?>[null, ...sections.keys])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        name == null
                            ? '全部分类'
                            : '$name · ${sections[name]!.length}',
                      ),
                      showCheckmark: false,
                      selected: filter == name,
                      onSelected: (_) =>
                          refresh(() => disease = filter == name ? null : name),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (group == '自定义' || group == '已停用') ...[
          const SizedBox(height: 8),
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
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                '${matchingScales.length} 个量表',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurfaceVariant,
                  fontFeatures: tabular,
                ),
              ),
            ),
            if (advanced)
              PopupMenuButton<String>(
                itemBuilder: (_) => [
                  for (final x in ['导入量表', '创建量表', '量表组合'])
                    PopupMenuItem(
                      value: x,
                      child: Row(
                        children: [
                          Icon(
                            x == '导入量表'
                                ? Icons.file_open_outlined
                                : x == '创建量表'
                                ? Icons.add_box_outlined
                                : Icons.playlist_play_rounded,
                            size: 18,
                            color: cs.primary,
                          ),
                          const SizedBox(width: 10),
                          Text(x),
                        ],
                      ),
                    ),
                ],
                onSelected: (x) => guard(
                  () => x == '量表组合' ? rounds() : manage(load: x == '导入量表'),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: pal.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 17, color: cs.primary),
                      const SizedBox(width: 3),
                      Text(
                        '量表工具',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: cs.primary,
                        ),
                      ),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 18,
                        color: cs.primary,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (matchingScales.isEmpty)
          const Empty('暂无符合条件的量表', '尝试清空搜索词或切换筛选条件。', Icons.search_off_rounded),
        if (pinned.isNotEmpty) ...[
          Section('常用置顶', count: '${pinned.length}'),
          for (final d in pinned) scaleCard(d),
        ],
        if (group == '最近使用' ||
            filter != null ||
            (categories.length <= 1 && pinned.isEmpty))
          for (final d in unpinnedScales) scaleCard(d)
        else
          for (final entry in categories.entries) ...[
            Section(entry.key, count: '${entry.value.length}'),
            for (final d in entry.value) scaleCard(d),
          ],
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

    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
    final abbr = (m['abbreviation'] ?? '').toString().trim();
    final cat = (d['disease_category'] ?? '').toString();
    final accent = off ? cs.onSurfaceVariant : categoryAccent(cat, pal.dark);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('scale.$id'),
        onTap: () => guard(() => off ? toggle('off.$id', false) : quick(d)),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 3.5,
                margin: const EdgeInsets.only(left: 10, top: 14, bottom: 14),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (abbr.isNotEmpty) ...[
                                  Wrap(
                                    runSpacing: 4,
                                    children: [
                                      MetaPill(
                                        abbr,
                                        fg: accent,
                                        bg: accent.withValues(
                                          alpha: pal.dark ? .18 : .10,
                                        ),
                                        bordered: true,
                                      ),
                                      if (advanced) const SizedBox(width: 6),
                                      if (advanced)
                                        MetaPill('v${d['version']}'),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                ],
                                Text(
                                  abbr.isNotEmpty
                                      ? titleOf(d)
                                      : titleOf(d).trim(),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    height: 1.25,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '收藏量表',
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                guard(() => toggle('star.$id', !fav)),
                            icon: Icon(
                              fav
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              color: fav
                                  ? const Color(0xffd97706)
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                          if (advanced)
                            PopupMenuButton<String>(
                              tooltip: '量表管理',
                              icon: Icon(
                                Icons.more_vert_rounded,
                                color: cs.onSurfaceVariant,
                              ),
                              itemBuilder: (_) => [
                                for (final k in [
                                  if (!off) '开始评估',
                                  '预览量表',
                                  '评分规则',
                                  '来源与文献',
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
                                if (k == '开始评估') return pickPatient(d);
                                if (k == '编辑新版' || k == '复制') {
                                  return manage(source: d, copy: k == '复制');
                                }
                                if (k == '来源与文献') {
                                  return showReferences(context, d);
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
                                if (k == '停用' || k == '恢复') {
                                  return toggle('off.$id', !off);
                                }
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
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          for (final a in defs) ...[
                                            Text(
                                              "${titleOf(a)} v${a['version']} · ${rules[a['scoring_rules']]}\n${policies[a['missing_value_policy']]}\n${a['metadata']['direction']}",
                                            ),
                                            for (final q in a['items'])
                                              Text(
                                                "\n${prompt(q)} · ${q['dimension']}${q['reverse'] == true ? '（反向）' : ''}${q['when'] != null ? '（条件显示）' : ''}\n${explain(a, q)}",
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
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        children: [
                          MetaPill(
                            "${d['items'].length} 项",
                            icon: Icons.format_list_numbered_rounded,
                          ),
                          MetaPill(range(d)),
                          MetaPill(
                            isStarter(d) && !isCommon(d)
                                ? (scoreSheet(d) ? '按原表录分' : '分项计分 · 共识版')
                                : cat,
                            fg: accent,
                            bg: accent.withValues(alpha: pal.dark ? .14 : .08),
                          ),
                        ],
                      ),
                      if (off) const Text('点按恢复'),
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
                if (!isGrade(d))
                  for (final k in [
                    '总分',
                    for (final dim in d['dimensions']) '维度 · $dim',
                  ])
                    TextField(
                      decoration: InputDecoration(labelText: k),
                      onChanged: (v) => values[k] = v.trim(),
                    ),
                ExpansionTile(
                  initiallyExpanded: isGrade(d),
                  title: Text(isGrade(d) ? '选择等级' : '已知条目'),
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
                          itemHeight: null,
                          isExpanded: true,
                          decoration: InputDecoration(labelText: prompt(q)),
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text('未记录'),
                            ),
                            for (final o in choices(d, q))
                              DropdownMenuItem(
                                value: o['id'],
                                child: Text(
                                  isGuided(d)
                                      ? "${o['score']} 分 · ${o['label']}"
                                      : o['label'],
                                ),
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
                } on FormatException catch (e) {
                  u(() => error = e.message);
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
    // 临时评分确认关联后，创建就诊记录和提交答案必须一起成功。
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

  // 修订按原记录类型和定义录入，避免套用当前活动版本。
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
    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
    final b = bodyOf(r), res = b['result'];
    final why = r['reason'] ?? r['explanation'];
    final st = r['status'];
    final statusColor = st == 'valid'
        ? pal.success
        : st == 'draft'
        ? pal.warning
        : st == 'void'
        ? pal.danger
        : cs.onSurfaceVariant;
    final statusBg = st == 'valid'
        ? pal.successBg
        : st == 'draft'
        ? pal.warningBg
        : st == 'void'
        ? pal.dangerBg
        : pal.surfaceMuted;

    return Card(
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 3.5,
              margin: const EdgeInsets.only(left: 10, top: 13, bottom: 13),
              decoration: BoxDecoration(
                color: statusColor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Expanded(
              child: InkWell(
                onTap: () => open(r['id']),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 11, 6, 11),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    "${person(r)} · ${r['kind']}",
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: tabular,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              "${titleOf(b['scale'])} v${r['version']} · ${dateText(r['assessed_at'])}",
                              style: TextStyle(
                                fontSize: 12.5,
                                color: cs.onSurfaceVariant,
                                fontFeatures: tabular,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                MetaPill(
                                  res == null
                                      ? '草稿 · 继续评估'
                                      : isGrade(b['scale'])
                                      ? '${stateLabel(r)} · ${gradeLabel(res) ?? "未记录"}'
                                      : '${stateLabel(r)} · 总分 ${res['total'] ?? '—'}',
                                  fg: statusColor,
                                  bg: statusBg,
                                ),
                                if (b['manual'] == true)
                                  MetaPill(
                                    '历史补录',
                                    fg: pal.info,
                                    bg: pal.infoBg,
                                  ),
                              ],
                            ),
                            if (why != null) ...[
                              const SizedBox(height: 5),
                              Text(
                                "${r["parent"] != null ? "修订记录 · " : ""}$why",
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      r['submitted'] != null
                          ? PopupMenuButton<String>(
                              tooltip: '评估管理',
                              icon: Icon(
                                Icons.more_vert_rounded,
                                color: cs.onSurfaceVariant,
                              ),
                              itemBuilder: (_) => [
                                for (final k in [
                                  if (validRecord(r)) ...['修订', '作废'],
                                  '修订历史',
                                ])
                                  PopupMenuItem(value: k, child: Text(k)),
                              ],
                              onSelected: (k) => guard(() async {
                                if (k != '修订历史') {
                                  return correction(r, k == '作废');
                                }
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
                          : r['parent'] != null
                          ? PopupMenuButton<String>(
                              tooltip: '修订草稿',
                              icon: Icon(
                                Icons.more_vert_rounded,
                                color: cs.onSurfaceVariant,
                              ),
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: '继续修订',
                                  child: Text('继续修订'),
                                ),
                                PopupMenuItem(
                                  value: '放弃修订',
                                  child: Text('放弃修订'),
                                ),
                              ],
                              onSelected: (k) => guard(() async {
                                if (k == '继续修订') return open(r['id']);
                                final yes = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: const Text('放弃此修订草稿？'),
                                    content: const Text(
                                      '将删除未提交的修订草稿，并解除原记录的修订锁定。',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(c),
                                        child: const Text('取消'),
                                      ),
                                      FilledButton(
                                        onPressed: () => Navigator.pop(c, true),
                                        child: const Text('确认放弃'),
                                      ),
                                    ],
                                  ),
                                );
                                if (yes == true) {
                                  await db.discardRevisionDraft(r['id']);
                                  await reload();
                                }
                              }),
                            )
                          : Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Icon(
                                Icons.chevron_right_rounded,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget detail(Json p) {
    final cs = Theme.of(context).colorScheme;
    final h = records.where((r) => r['patient'] == p['id']).toList(),
        v = h.where(validRecord).toList(),
        draft = h.where((r) => r['status'] == 'draft').toList();
    final Json info = jsonDecode(p['info']);
    final archived = p['archived'] == 1;
    return ListView(
      key: PageStorageKey('detail${p['id']}'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => refresh(() => selected = null),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const Expanded(
              child: Text(
                '患者详情',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: () => add(p),
              child: const Text('编辑'),
            ),
            const SizedBox(width: 6),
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
        const SizedBox(height: 6),
        Summary(
          person(p),
          "${h.map((r) => r['visit']).toSet().length} 次就诊",
          badge: info['主要诊断'] ?? (archived ? '已归档' : '在档患者'),
          icon: Icons.person_outline_rounded,
          stats: [
            StatBox(label: '有效评估', value: '${v.length}', onHero: true),
            StatBox(label: '草稿', value: '${draft.length}', onHero: true),
            StatBox(
              label: '最近评估',
              value: v.isEmpty
                  ? '—'
                  : dateText(v.first['assessed_at']).substring(5, 10),
              onHero: true,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (!archived) ...[
          FilledButton.icon(
            icon: const Icon(Icons.play_arrow_rounded, size: 20),
            onPressed: () => guard(() => choose(p)),
            label: Text(
              available.length == 1
                  ? '评估 · ${titleOf(available.single)}'
                  : '选择量表并评估',
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => guard(() => rounds(patient: p)),
                icon: const Icon(Icons.playlist_play_rounded, size: 18),
                label: const Text('量表组合与续评'),
              ),
              if (runs(p).isNotEmpty)
                OutlinedButton(
                  onPressed: () => guard(() => repeat(p, runs(p).first)),
                  child: Text("复用上次组合 · ${runs(p).first['name']}"),
                ),
              if (v.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => guard(() => exportData(context, v)),
                  icon: const Icon(Icons.download_rounded, size: 17),
                  label: const Text('导出该患者数据'),
                ),
            ],
          ),
        ] else if (v.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => guard(() => exportData(context, v)),
            icon: const Icon(Icons.download_rounded, size: 17),
            label: const Text('导出该患者数据'),
          ),
        if (info.isNotEmpty) ...[
          const SizedBox(height: 10),
          SurfaceGroup(
            children: [
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  dense: true,
                  leading: Icon(
                    Icons.badge_outlined,
                    size: 20,
                    color: cs.primary,
                  ),
                  title: const Text(
                    '基本资料',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  children: [
                    for (final e in info.entries)
                      ListTile(
                        dense: true,
                        title: Text(e.key),
                        trailing: Text(
                          '${e.value}',
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
        if (draft.isNotEmpty) ...[
          const Section('未完成草稿'),
          for (final a in draft) record(a),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            for (final k in ['按量表', '按就诊'])
              ChoiceChip(
                showCheckmark: false,
                label: Text(k),
                selected: detailMode == k,
                onSelected: (_) => refresh(() => detailMode = k),
              ),
          ],
        ),
        const SizedBox(height: 8),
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
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: () => guard(() => choose(p, same: visit)),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('本次就诊加测'),
                  ),
                ),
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

  // 上游按患者和版本分组。趋势只比较有效快照，停用不应隐藏旧报告。
  Widget groupView(Json p, List<Json> h) {
    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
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
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "${titleOf(d)} v${d['version']}",
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        "${d['metadata']['direction']}",
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                MetaPill('${v.length} 次有效'),
              ],
            ),
            const SizedBox(height: 10),
            if (isGrade(d))
              Text(
                v.isEmpty
                    ? '尚无分级'
                    : '最近 · ${gradeLabel(bodyOf(v.first)['result']) ?? "未记录"}',
              )
            else
              Row(
                children: [
                  StatBox(
                    label: '最近',
                    value: '${a ?? '—'}',
                    accent: cs.primary,
                  ),
                  const SizedBox(width: 8),
                  StatBox(label: '上次', value: '${b ?? '—'}'),
                  const SizedBox(width: 8),
                  StatBox(label: '变化', value: delta),
                ],
              ),
            if (v.isNotEmpty || (p['archived'] == 0 && active != null)) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (v.isNotEmpty && !isGrade(d))
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(Icons.show_chart_rounded, size: 17),
                      label: const Text('趋势与逐题对比'),
                      onPressed: () => compare(v.reversed.toList()),
                    ),
                  if (p['archived'] == 0 && active != null)
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      onPressed: () => guard(() => start(p, active)),
                      label: Text("再次评估 · v${active['version']}"),
                    ),
                ],
              ),
            ],
            if (h.any((r) => r['submitted'] != null)) ...[
              const SizedBox(height: 10),
              Divider(height: 1, color: pal.border),
              const SizedBox(height: 4),
              for (final r in h.where((r) => r['submitted'] != null)) record(r),
            ],
          ],
        ),
      ),
    );
  }
}
