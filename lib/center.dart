// 量表中心将本地目录与缓存的来源版本并列展示，进入页面只加载本机内容。
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'catalog.dart';
import 'registry.dart';
import 'parkinson.dart';
import 'exchange.dart' show readPackage;
import 'definition.dart';
import 'store.dart';
import 'components.dart';
import 'theme.dart';

class CenterPage extends StatefulWidget {
  final Registry reg;
  const CenterPage(this.reg, {super.key});
  @override
  State<CenterPage> createState() => _CenterState();
}

class _CenterState extends State<CenterPage> {
  Registry get r => widget.reg;
  List<Json> mine = [];
  String search = '', cat = '', tag = '', message = '';
  bool busy = false;
  final failed = <String>{};
  final chosen = <String>{};
  @override
  void initState() {
    super.initState();
    run(() async {});
  }

  Future<void> run(Future<void> Function() f) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await f();
      mine = await r.db.catalog();
    } catch (e) {
      message = e is FormatException ? e.message : '操作失败，请检查网络或版本冲突';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  String state(Json s, Json d) {
    final id = r.key(s, d),
        a = mine.where((x) => x['scale_id'] == id).firstOrNull;
    if (d['withdrawn']) return '已下架';
    if (!compatible(d)) return '版本不兼容';
    if (failed.contains(id)) return '下载失败';
    if (a == null || r.prefs['off.$id'] == '1') return '未安装';
    if (r.prefs['net.hash.${versionId(a)}'] == null) return '已自行修改';
    if (a['version'] < d['version']) {
      return r.prefs['net.ignore.$id'] == '${d['version']}' ? '已忽略' : '有更新';
    }
    return '已安装';
  }

  (Color, Color) statusTone(NeuroPalette pal, String status) =>
      switch (status) {
        '已安装' => (pal.success, pal.successBg),
        '有更新' => (pal.warning, pal.warningBg),
        '已下架' || '下载失败' || '版本不兼容' => (pal.danger, pal.dangerBg),
        '已自行修改' => (pal.info, pal.infoBg),
        _ => (Theme.of(context).colorScheme.onSurfaceVariant, pal.surfaceMuted),
      };

  Future<bool> confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(text)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> batch(List<(Json, Json)> entries) async {
    if (entries.isEmpty) return;
    if (!await confirm(
      '安装所选版本',
      '${entries.map((e) => "${e.$2['name']} v${e.$2['version']} · ${state(e.$1, e.$2)}${e.$2['scoring_changed'] ? ' · 计分可能变化' : ''}\n${e.$2['license'] ?? ''}").join('\n\n')}\n\n将切换当前版本，历史记录保留。',
    )) {
      return;
    }
    int errors = 0;
    // 每个安装都有自己的事务，一项失败仍继续处理其余已确认的版本。
    for (final (s, d) in entries) {
      final id = r.key(s, d);
      try {
        await r.install(s, d);
        failed.remove(id);
        chosen.remove(id);
      } catch (_) {
        failed.add(id);
        errors++;
      }
    }
    await r.load();
    message = '已安装 ${entries.length - errors} 项，失败 $errors 项';
  }

  Future<void> addSource() async {
    String raw = '';
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加订阅源'),
        content: TextField(
          onChanged: (x) => raw = x,
          decoration: const InputDecoration(hintText: '粘贴 HTTPS 目录地址'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'scan'),
            child: const Text('扫码'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, raw),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    if (!mounted || value == null) return;
    final url = value == 'scan'
        ? await Navigator.push<String>(
            context,
            MaterialPageRoute(builder: (_) => const ScanPage()),
          )
        : value;
    if (url == null || !mounted) return;
    final u = safeUrl(url.trim()).toString();
    check(!r.sources.any((s) => s['url'] == u), '已订阅');
    if (!await confirm('仅添加可信的公开目录', u)) return;
    final s = <String, dynamic>{'url': u, 'enabled': true};
    r.sources.add(s);
    await r.refresh(s);
  }

  Widget source(Json s) {
    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
    final statusText = (s['status'] ?? '待刷新').toString();
    final ok = statusText == '连接正常';
    return Card(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(
          children: [
            SwitchListTile(
              title: Text(
                r.cache(s)?['name'] ??
                    (s['url'] == official ? 'NeuroScale Library' : '自定义源'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "${s['url']}",
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        MetaPill(
                          statusText,
                          fg: ok ? pal.success : pal.warning,
                          bg: ok ? pal.successBg : pal.warningBg,
                        ),
                        MetaPill("维护者 · ${r.cache(s)?['maintainer'] ?? '—'}"),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "上次成功 · ${s['time'] ?? '—'}",
                      style: TextStyle(
                        fontSize: 11.5,
                        color: cs.onSurfaceVariant,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ),
              ),
              value: s['enabled'],
              onChanged: (v) => run(() async {
                s['enabled'] = v;
                await r.save();
              }),
            ),
            Divider(height: 1, color: pal.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () => run(() => r.refresh(s)),
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('刷新'),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: pal.danger),
                    onPressed: () => run(() async {
                      if (await confirm('删除订阅源', '保留本地量表和评估记录。')) {
                        r.sources.remove(s);
                        await r.save();
                      }
                    }),
                    icon: const Icon(Icons.delete_outline_rounded, size: 17),
                    label: const Text('删除'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget row(Json s, List<Json> versions) {
    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
    final d = versions.first, id = r.key(s, d), status = state(s, d);
    final tone = statusTone(pal, status);
    return Card(
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          leading: Checkbox(
            value: chosen.contains(id),
            onChanged: !compatible(d) || d['withdrawn']
                ? null
                : (v) => setState(() {
                    if (v!) {
                      chosen.add(id);
                    } else {
                      chosen.remove(id);
                    }
                  }),
          ),
          title: Text(
            d['name'],
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                MetaPill(status, fg: tone.$1, bg: tone.$2),
                MetaPill('v${d['version']}'),
                if (r.cache(s)?['name'] != null)
                  MetaPill('${r.cache(s)?['name']}'),
              ],
            ),
          ),
          children: [
            Divider(height: 1, color: pal.border),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: pal.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if ((d['description'] ?? '').toString().isNotEmpty) ...[
                      Text(
                        '${d['description']}',
                        style: const TextStyle(fontSize: 13.5, height: 1.45),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      "${d['author'] ?? ''} · ${d['source'] ?? ''}\n${d['license'] ?? ''}\n${d['item_count'] ?? '—'} 题 · ${d['duration'] ?? '—'} · ${d['disease_category'] ?? ''}",
                      style: TextStyle(
                        fontSize: 12.5,
                        color: cs.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                    if ((d['tags'] ?? []).isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          for (final t in List<String>.from(d['tags'] ?? []))
                            MetaPill(t, bg: pal.surface),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            for (final v in versions)
              ListTile(
                dense: true,
                title: Text(
                  "v${v['version']} ${v['scoring_changed'] ? '· 计分可能变化' : ''}",
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: v['scoring_changed'] ? pal.warning : cs.onSurface,
                  ),
                ),
                subtitle: Text("${v['changelog'] ?? ''}\n最低版本 ${v['min_app']}"),
                trailing: d['withdrawn'] || v['withdrawn'] || !compatible(v)
                    ? null
                    : Wrap(
                        children: [
                          IconButton(
                            tooltip: '预览',
                            icon: const Icon(Icons.visibility_outlined),
                            onPressed: () => run(() async {
                              final x = await r.preview(s, v);
                              if (mounted) {
                                await showDialog<void>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text(titleOf(x)),
                                    content: SingleChildScrollView(
                                      child: Text(
                                        [
                                          x['metadata']['warning'] ?? '',
                                          rules[x['scoring_rules']],
                                          for (final Json q in x['items'])
                                            "${q['title']}\n${choices(x, q).map((o) => o['label']).join(' / ')}",
                                        ].join('\n'),
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('关闭'),
                                      ),
                                    ],
                                  ),
                                );
                              }
                            }),
                          ),
                          IconButton(
                            tooltip: '安装此版本',
                            icon: Icon(
                              Icons.download_rounded,
                              color: cs.primary,
                            ),
                            onPressed: () => run(() => batch([(s, v)])),
                          ),
                        ],
                      ),
              ),
            if (status == '有更新')
              Padding(
                padding: const EdgeInsets.only(right: 12, bottom: 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () =>
                        run(() => r.put('net.ignore.$id', "${d['version']}")),
                    child: const Text('忽略此版本'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> importPart(ParkinsonPart part) async {
    if (!await confirm(
      '导入 ${part.name}',
      '请选择获授权的中文量表 JSON 文件。分部编号 ${part.id}，共 ${part.count} 个评分项。请逐项核对评分说明，文件格式检查不能代替专业审核。',
    )) {
      return;
    }
    final d = await readPackage();
    if (d == null || !mounted) return;
    // 分部专用入口还需核对所选部分，不能仅凭文件名决定。
    part.verify(d);
    if (!await confirm(
      '核对分部与来源',
      '${titleOf(d)} · v${d["version"]}\n${d["metadata"]["source"]}\n\n${d["license"]}\n\n仅保存到本机。确认内容与所选分部一致？',
    )) {
      return;
    }
    await r.db.publish(d);
    await r.put('off.${part.id}', '0');
    message = '已导入 ${part.name}，可在量表页单独开始评估。';
  }

  Widget parkinsonGroup() => SurfaceGroup(
    children: [
      ExpansionTile(
        title: const Text('帕金森病分部量表'),
        subtitle: const Text('MDS-UPDRS / UPDRS · 可单独导入第Ⅲ部分'),
        children: [
          for (final series in ['MDS-UPDRS', 'UPDRS']) ...[
            ListTile(
              title: Text(
                series,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            for (final p in parkinsonParts.where((p) => p.series == series))
              ListTile(
                title: Text(p.label),
                subtitle: Text(
                  '${p.count} 个评分项 · ${mine.any((d) => d["scale_id"] == p.id) ? "已导入" : "待导入授权文件"}',
                ),
                trailing: const Icon(Icons.file_open_outlined),
                onTap: busy ? null : () => run(() => importPart(p)),
              ),
          ],
        ],
      ),
    ],
  );

  Widget local(Json x) {
    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
    final id = x['scale_id'], off = r.prefs['off.$id'] == '1';
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: Mark(
          off ? Icons.block_rounded : Icons.inventory_2_outlined,
          size: 40,
          accent: off ? cs.onSurfaceVariant : cs.primary,
        ),
        title: Text(
          [
            x['metadata']['abbreviation'],
            titleOf(x),
          ].whereType<String>().where((v) => v.isNotEmpty).join(' · '),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 6,
            children: [
              MetaPill("v${x['version']}"),
              MetaPill(
                off ? '已停用' : '可离线使用',
                fg: off ? cs.onSurfaceVariant : pal.success,
                bg: off ? pal.surfaceMuted : pal.successBg,
              ),
            ],
          ),
        ),
        trailing: Wrap(
          children: [
            IconButton(
              tooltip: '复制为个人量表',
              icon: const Icon(Icons.copy_rounded, size: 20),
              onPressed: () => run(() async {
                final Json y = jsonDecode(jsonEncode(x));
                y['scale_id'] = 'copy_${uid()}';
                y['version'] = 1;
                y['metadata']['name'] = '${titleOf(x)}（副本）';
                await r.db.publish(y);
                message = '已创建独立副本';
              }),
            ),
            IconButton(
              tooltip: off ? '恢复' : '卸载并保留历史',
              icon: Icon(
                off ? Icons.restore_rounded : Icons.remove_circle_outline,
                size: 20,
                color: off ? cs.primary : cs.onSurfaceVariant,
              ),
              onPressed: () => run(() async {
                if (off || await confirm('从可用列表移除', '本地保留定义和历史记录，可随时恢复。')) {
                  await r.put('off.$id', off ? '0' : '1');
                }
              }),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = NeuroPalette.of(context);
    final groups = <(Json, List<Json>)>[];
    for (final s in r.sources.where((s) => s['enabled'] == true)) {
      final map = <String, List<Json>>{};
      for (final Json d in r.cache(s)?['scales'] ?? []) {
        (map[d['scale_id']] ??= []).add(d);
      }
      for (final vs in map.values) {
        vs.sort((a, b) => b['version'].compareTo(a['version']));
        groups.add((s, vs));
      }
    }
    final updates = [
      for (final (s, vs) in groups)
        if (state(s, vs.first) == '有更新') (s, vs.first),
    ];
    Widget dropdown(
      String title,
      String v,
      Set<String> values,
      ValueChanged<String> change,
    ) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: pal.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: pal.border),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            isExpanded: true,
            value: values.contains(v) ? v : '',
            items: [
              DropdownMenuItem(value: '', child: Text(title)),
              for (final x in values)
                if (x != '') DropdownMenuItem(value: x, child: Text(x)),
            ],
            onChanged: (x) => setState(() => change(x!)),
          ),
        ),
      ),
    );
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('量表中心'),
          actions: [
            IconButton(
              tooltip: '同步量表目录',
              onPressed: busy ? null : () => run(() => r.refreshAll()),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: '我的量表'),
              Tab(text: '在线量表'),
              Tab(text: '更新管理'),
              Tab(text: '订阅源'),
            ],
          ),
        ),
        body: Column(
          children: [
            if (busy) const LinearProgressIndicator(minHeight: 2.5),
            if (message != '')
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(14, 10, 14, 2),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: pal.infoBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: pal.info.withValues(alpha: .28)),
                ),
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: pal.info,
                  ),
                ),
              ),
            Expanded(
              child: TabBarView(
                children: [
                  ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      parkinsonGroup(),
                      const SizedBox(height: 10),
                      if (mine.isEmpty)
                        const Empty(
                          '还没有本地量表',
                          '可前往「在线量表」安装或导入量表包。',
                          Icons.inventory_2_outlined,
                        ),
                      for (final entry in shelves(mine).entries) ...[
                        Section(entry.key, count: '${entry.value.length}'),
                        ...entry.value.map(local),
                      ],
                    ],
                  ),
                  ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      TextField(
                        decoration: const InputDecoration(
                          hintText: '搜索量表',
                          prefixIcon: Icon(Icons.search_rounded, size: 20),
                        ),
                        onChanged: (v) =>
                            setState(() => search = v.toLowerCase()),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          dropdown('全部分类', cat, {
                            for (final g in groups)
                              if (g.$2.first['disease_category'] is String)
                                g.$2.first['disease_category'],
                          }, (x) => cat = x),
                          const SizedBox(width: 8),
                          dropdown('全部标签', tag, {
                            for (final g in groups)
                              ...List<String>.from(g.$2.first['tags'] ?? []),
                          }, (x) => tag = x),
                        ],
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        icon: const Icon(Icons.download_rounded, size: 18),
                        onPressed: chosen.isEmpty
                            ? null
                            : () => run(
                                () => batch([
                                  for (final (s, v) in groups)
                                    if (chosen.contains(r.key(s, v.first)))
                                      (s, v.first),
                                ]),
                              ),
                        label: Text('安装所选（${chosen.length}）'),
                      ),
                      const SizedBox(height: 10),
                      if (groups.isEmpty)
                        const Empty(
                          '暂无目录',
                          '请点击右上角刷新或检查订阅源连接。',
                          Icons.cloud_off_rounded,
                        ),
                      for (final (s, vs) in groups)
                        if (jsonEncode(vs.first)
                                .toLowerCase()
                                .contains(search) &&
                            (cat == '' ||
                                cat == vs.first['disease_category']) &&
                            (tag == '' ||
                                (vs.first['tags'] ?? []).contains(tag)))
                          row(s, vs),
                    ],
                  ),
                  ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      FilledButton.icon(
                        icon: const Icon(
                          Icons.system_update_alt_rounded,
                          size: 18,
                        ),
                        onPressed: updates.isEmpty
                            ? null
                            : () => run(() => batch(updates)),
                        label: Text('全部更新（${updates.length}）'),
                      ),
                      const SizedBox(height: 10),
                      for (final (s, v) in groups)
                        if (state(s, v.first) != '未安装') row(s, v),
                    ],
                  ),
                  ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      SurfaceGroup(
                        children: [
                          ListTile(
                            leading: const Mark(Icons.sync_rounded, size: 36),
                            title: const Text('手动同步目录'),
                            subtitle: const Text('平时只读取本地缓存。同步、添加来源或下载量表时才联网。'),
                          ),
                        ],
                      ),
                      FilledButton.icon(
                        icon: const Icon(Icons.sync_rounded, size: 19),
                        label: const Text('马上同步'),
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                await r.refreshAll();
                                final enabled = r.sources.where(
                                  (s) => s['enabled'] == true,
                                );
                                final ok = enabled
                                    .where((s) => s['status'] == '连接正常')
                                    .length;
                                message = enabled.isEmpty
                                    ? '请先启用订阅源'
                                    : '已同步 $ok / ${enabled.length} 个订阅源';
                              }),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => run(addSource),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('添加订阅源'),
                          ),
                          if (!r.sources.any((s) => s['url'] == official))
                            OutlinedButton(
                              onPressed: () => run(() async {
                                r.sources.insert(0, {
                                  'url': official,
                                  'enabled': true,
                                });
                                await r.save();
                              }),
                              child: const Text('恢复官方订阅源'),
                            ),
                        ],
                      ),
                      Section('已订阅来源', count: '${r.sources.length}'),
                      ...r.sources.map(source),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanState();
}

class _ScanState extends State<ScanPage> {
  bool done = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('扫描订阅二维码')),
    body: MobileScanner(
      onDetect: (capture) {
        final v = capture.barcodes.firstOrNull?.rawValue;
        if (!done && v != null) {
          done = true;
          Navigator.pop(context, v);
        }
      },
    ),
  );
}
