// 临时评分与组合续评共用首页状态。新一轮取当前可用成员，续评沿用已有记录。
part of 'main.dart';

class MultiManual extends StatefulWidget {
  final Json q, d, answers;
  const MultiManual({
    super.key,
    required this.q,
    required this.d,
    required this.answers,
  });
  @override
  State<MultiManual> createState() => _MultiManualState();
}

class _MultiManualState extends State<MultiManual> {
  @override
  Widget build(BuildContext context) {
    final a = widget.answers, k = widget.q['id'];
    return Wrap(
      children: [
        for (final o in choices(widget.d, widget.q))
          FilterChip(
            label: Text(o['label']),
            selected: a[k]?.contains(o['id']) == true,
            onSelected: (on) => setState(() {
              final l = List.of(a[k] ?? []);
              if (on) {
                l.add(o['id']);
              } else {
                l.remove(o['id']);
              }
              if (l.isEmpty) {
                a.remove(k);
              } else {
                a[k] = l;
              }
            }),
          ),
      ],
    );
  }
}

extension _Rounds on _HomeState {
  Future<void> quick(Json d) async {
    final navigator = Navigator.of(context);
    Json? resume;
    while (mounted) {
      final previous = resume;
      final result = await navigator.push<Json>(
        MaterialPageRoute(
          builder: (_) => Survey(
            db,
            '',
            temporary: d,
            advanced: prefs['ui.advanced'] == '1',
            resume: previous,
            whole: prefs['view.single'] != '1',
          ),
        ),
      );
      if (result == null || !mounted || result['action'] == '不保存并退出') return;
      if (result['action'] == '新建患者并保存') {
        final p = await add();
        if (p != null && mounted) await start(p, d, quickResult: result);
      } else {
        await pickPatient(d, quickResult: result);
      }
      if (result['saved'] == true) return;
      // 取消选档或就诊后回到原报告，避免丢掉尚未入库的答案。
      resume = result;
    }
  }

  Future<void> selectVersion(Json d) async {
    final id = d['scale_id'];
    final options = await db.rows(
      'SELECT version_id,version FROM versions WHERE scale_id=? ORDER BY version DESC',
      [id],
    );
    if (!mounted) return;
    final result = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('新评估使用的版本'),
        children: [
          for (final r in [<String, dynamic>{}, ...options])
            ListTile(
              selected: r['version_id'] == prefs['active.$id'],
              onTap: () => Navigator.pop(c, r['version_id'] ?? ''),
              title: Text(r.isEmpty ? '自动跟随最新版' : "固定 v${r['version']}"),
            ),
        ],
      ),
    );
    if (result == null) return;
    await db.activate(id, result.isEmpty ? null : result);
    await reload();
  }

  List<Json> runs(Json? p) =>
      [
          for (final e in prefs.entries)
            if (e.key.startsWith('run.')) jsonDecode(e.value) as Json,
        ].where((r) => p == null || r['patient'] == p['id']).toList()
        ..sort((a, b) => b['time'].compareTo(a['time']));
  String memberLabel(String id) {
    final d = scales.where((s) => s['scale_id'] == id).firstOrNull;
    if (d == null) return '缺少量表 · $id';
    return titleOf(d) + (prefs['off.$id'] == '1' ? '（已停用）' : '');
  }

  List<Json> members(Json pack) => [
    for (final id in pack['ids'])
      available.firstWhere(
        (d) => d['scale_id'] == id,
        orElse: () => throw StateError('组合成员缺失或已停用，请先导入、恢复或编辑组合'),
      ),
  ];
  Future<void> repeat(Json? p, Json pack) async {
    check(pack['ids'] is List && pack['ids'].isNotEmpty, '请先为组合添加量表');
    final d = members(pack).first;
    if (p == null) {
      await pickPatient(d, pack: pack);
    } else {
      await start(p, d, pack: pack);
    }
  }

  Future<void> rounds({Json? patient}) async {
    final packs = [
      for (final e in prefs.entries)
        if (e.key.startsWith('pack.')) jsonDecode(e.value) as Json,
    ];
    final action = await showModalBottomSheet<(String, Json?)>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (c) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(patient == null ? '量表组合' : person(patient)),
            trailing: TextButton(
              onPressed: () => Navigator.pop(c, ('edit', null)),
              child: const Text('创建组合'),
            ),
          ),
          for (final pack in packs)
            ListTile(
              title: Text(pack['name']),
              subtitle: Text(
                [for (final i in pack['ids']) memberLabel(i)].join(' → '),
              ),
              leading: const Icon(Icons.play_circle),
              onTap: () => Navigator.pop(c, ('use', pack)),
              trailing: IconButton(
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => Navigator.pop(c, ('edit', pack)),
              ),
            ),
          if (packs.isEmpty) const ListTile(title: Text('先创建组合，按顺序加入量表')),
          const Section('历次组合 · 点按查看进度或继续'),
          for (final r in runs(patient))
            ListTile(
              title: Text(
                "${r['name']} · ${patients.firstWhere((p) => p['id'] == r['patient'])['pid']}",
              ),
              subtitle: Text(
                "${dateText(r['time'])} · ${r['node']} · ${finished(r)}/${r['ids'].length} 已提交",
              ),
              onTap: () => Navigator.pop(c, ('resume', r)),
            ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    if (action.$1 == 'use') return repeat(patient, action.$2!);
    if (action.$1 == 'resume') return progress(action.$2!);
    final old = action.$2;
    String name = old?['name'] ?? '';
    final ids = List<String>.from(old?['ids'] ?? []);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, u) => AlertDialog(
          title: const Text('编辑组合'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: name,
                  decoration: const InputDecoration(labelText: '组合名称'),
                  onChanged: (v) => u(() => name = v.trim()),
                ),
                for (final (n, id) in ids.indexed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text("${n + 1}. ${memberLabel(id)}"),
                    leading: IconButton(
                      icon: const Icon(Icons.arrow_upward),
                      onPressed: n == 0
                          ? null
                          : () => u(() => ids.insert(n - 1, ids.removeAt(n))),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () => u(() => ids.remove(id)),
                    ),
                  ),
                const Divider(),
                for (final d in available)
                  if (!ids.contains(d['scale_id']))
                    ListTile(
                      title: Text(titleOf(d)),
                      leading: const Icon(Icons.add),
                      onTap: () => u(() => ids.add(d['scale_id'])),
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
              onPressed: name.isEmpty || ids.isEmpty
                  ? null
                  : () => Navigator.pop(c, true),
              child: const Text('保存组合'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      final key = old?['key'] ?? 'pack.${uid()}';
      await db.pref(key, jsonEncode({'key': key, 'ids': ids, 'name': name}));
      await reload();
      if (mounted) await rounds(patient: patient);
    }
  }

  // 轮次保存初始记录 ID，统计和打开时沿替代关系查找修订后的记录。
  Json linked(String id) {
    var r = records.firstWhere((r) => r['id'] == id);
    final seen = <String>{};
    while (r['replacement'] != null && seen.add(r['id'])) {
      final next = r['replacement'];
      r = records.firstWhere((a) => a['id'] == next);
    }
    return r;
  }

  int finished(Json r) =>
      r['entries'].where((id) => validRecord(linked(id))).length;
  Future<void> progress(Json run, {bool first = false}) async {
    final ids = List<String>.from(run['entries']);
    // 跳过只改变轮次进度，已补测的成员不再计入跳过。
    final skipped = List<String>.from(run['skip'])
      ..removeWhere((id) => linked(id)['submitted'] != null);
    currentVisit = run['visit'];
    int? next = first ? 0 : null;
    while (true) {
      if (!mounted) return;
      final pid = linked(ids.first)['pid'];
      final active =
          next ??
          await showModalBottomSheet<int>(
            context: context,
            useSafeArea: true,
            builder: (c) => ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text("$pid · ${run['name']}"),
                  subtitle: Text(
                    "${finished(run)}/${ids.length} 已提交 · ${skipped.length} 跳过 · ${run['node']}",
                  ),
                ),
                LinearProgressIndicator(value: finished(run) / ids.length),
                for (final (n, id) in ids.indexed)
                  Builder(
                    builder: (_) {
                      final a = linked(id);
                      return ListTile(
                        title: Text("${n + 1}. ${titleOf(bodyOf(a)['scale'])}"),
                        subtitle: Text(
                          skipped.contains(id) ? '已跳过 · 点按补测' : stateLabel(a),
                        ),
                        onTap: () => Navigator.pop(c, n),
                        trailing:
                            a['submitted'] == null && !skipped.contains(id)
                            ? TextButton(
                                onPressed: () => Navigator.pop(c, -n - 1),
                                child: const Text('跳过'),
                              )
                            : const Icon(Icons.chevron_right),
                      );
                    },
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('返回 · 进度已保存'),
                ),
              ],
            ),
          );
      if (active == null || !mounted) return;
      next = null;
      if (active < 0) {
        skipped.add(ids[-active - 1]);
        run['skip'] = skipped;
        await db.pref(run['key'], jsonEncode(run));
        await reload();
        continue;
      }
      final id = ids[active];
      if (skipped.remove(id)) {
        run['skip'] = skipped;
        await db.pref(run['key'], jsonEncode(run));
        await reload();
      }
      if (!mounted) return;
      final done = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => Survey(
            db,
            linked(id)['id'],
            batch: true,
            advanced: prefs['ui.advanced'] == '1',
            phase: '组合 ${active + 1}/${ids.length}',
          ),
        ),
      );
      await reload();
      if (done == true) {
        for (int i = active + 1; i < ids.length; i++) {
          if (!skipped.contains(ids[i]) &&
              linked(ids[i])['submitted'] == null) {
            next = i;
            break;
          }
        }
      }
    }
  }
}
