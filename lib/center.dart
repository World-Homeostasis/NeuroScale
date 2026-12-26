import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'registry.dart';
import 'definition.dart';
import 'store.dart';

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
    run(() async {
      await r.put('net.news', '0');
    });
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
          TextButton(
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

  Widget source(Json s) => Card(
    child: Column(
      children: [
        SwitchListTile(
          title: Text(
            r.cache(s)?['name'] ??
                (s['url'] == official ? 'NeuroScale Library' : '自定义源'),
          ),
          subtitle: Text(
            "${s['url']}\n维护者 · ${r.cache(s)?['maintainer'] ?? '—'}\n${s['status'] ?? '待刷新'}\n上次成功 · ${s['time'] ?? '—'}",
          ),
          value: s['enabled'],
          onChanged: (v) => run(() async {
            s['enabled'] = v;
            await r.save();
          }),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: () => run(() => r.refresh(s)),
              child: const Text('刷新'),
            ),
            TextButton(
              onPressed: () => run(() async {
                if (await confirm('删除订阅源', '保留本地量表和评估记录。')) {
                  r.sources.remove(s);
                  await r.save();
                }
              }),
              child: const Text('删除'),
            ),
          ],
        ),
      ],
    ),
  );
  Widget row(Json s, List<Json> versions) {
    final d = versions.first, id = r.key(s, d), status = state(s, d);
    return Card(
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
        title: Text(d['name']),
        subtitle: Text("$status · v${d['version']} · ${r.cache(s)?['name']}"),
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              "${d['description'] ?? ''}\n${d['author'] ?? ''} · ${d['source'] ?? ''}\n${d['license'] ?? ''}\n${d['item_count'] ?? '—'} 题 · ${d['duration'] ?? '—'} · ${d['disease_category'] ?? ''}\n${(d['tags'] ?? []).join(' · ')}",
            ),
          ),
          for (final v in versions)
            ListTile(
              title: Text(
                "v${v['version']} ${v['scoring_changed'] ? '· 计分可能变化' : ''}",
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
                          icon: const Icon(Icons.download),
                          onPressed: () => run(() => batch([(s, v)])),
                        ),
                      ],
                    ),
            ),
          if (status == '有更新')
            TextButton(
              onPressed: () =>
                  run(() => r.put('net.ignore.$id', "${d['version']}")),
              child: const Text('忽略此版本'),
            ),
        ],
      ),
    );
  }

  Widget local(Json x) {
    final id = x['scale_id'], off = r.prefs['off.$id'] == '1';
    return ListTile(
      title: Text(titleOf(x)),
      subtitle: Text("v${x['version']} · ${off ? '已停用' : '可离线使用'}"),
      trailing: Wrap(
        children: [
          IconButton(
            tooltip: '复制为个人量表',
            icon: const Icon(Icons.copy),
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
            icon: Icon(off ? Icons.restore : Icons.remove_circle_outline),
            onPressed: () => run(() async {
              if (off || await confirm('从可用列表移除', '本地保留定义和历史记录，可随时恢复。')) {
                await r.put('off.$id', off ? '0' : '1');
              }
            }),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
    );
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('量表中心'),
          actions: [
            IconButton(
              tooltip: '检查更新',
              onPressed: busy ? null : () => run(() => r.refreshAll()),
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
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
            if (busy) const LinearProgressIndicator(),
            if (message != '') Text(message),
            Expanded(
              child: TabBarView(
                children: [
                  ListView(children: mine.map(local).toList()),
                  ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      TextField(
                        decoration: const InputDecoration(
                          hintText: '搜索量表',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (v) =>
                            setState(() => search = v.toLowerCase()),
                      ),
                      Row(
                        children: [
                          dropdown('全部分类', cat, {
                            for (final g in groups)
                              if (g.$2.first['disease_category'] is String)
                                g.$2.first['disease_category'],
                          }, (x) => cat = x),
                          dropdown('全部标签', tag, {
                            for (final g in groups)
                              ...List<String>.from(g.$2.first['tags'] ?? []),
                          }, (x) => tag = x),
                        ],
                      ),
                      FilledButton(
                        onPressed: chosen.isEmpty
                            ? null
                            : () => run(
                                () => batch([
                                  for (final (s, v) in groups)
                                    if (chosen.contains(r.key(s, v.first)))
                                      (s, v.first),
                                ]),
                              ),
                        child: Text('安装所选（${chosen.length}）'),
                      ),
                      if (groups.isEmpty) const Text('暂无目录，请刷新或检查订阅源连接。'),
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
                    children: [
                      FilledButton(
                        onPressed: updates.isEmpty
                            ? null
                            : () => run(() => batch(updates)),
                        child: Text('全部更新（${updates.length}）'),
                      ),
                      for (final (s, v) in groups)
                        if (state(s, v.first) != '未安装') row(s, v),
                    ],
                  ),
                  ListView(
                    children: [
                      ListTile(
                        title: const Text('自动同步目录'),
                        trailing: DropdownButton<int>(
                          value: r.syncDays,
                          items: const [
                            DropdownMenuItem(value: 1, child: Text('每 1 天')),
                            DropdownMenuItem(value: 7, child: Text('每 1 周')),
                            DropdownMenuItem(value: 0, child: Text('不同步')),
                          ],
                          onChanged: busy
                              ? null
                              : (v) =>
                                    run(() => r.put('net.auto', v.toString())),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Text('到期后下次打开应用时同步。只获取目录，不自动安装量表。'),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: FilledButton.icon(
                          icon: const Icon(Icons.sync),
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
                      ),
                      if (!r.sources.any((s) => s['url'] == official))
                        TextButton(
                          onPressed: () => run(() async {
                            r.sources.insert(0, {
                              'url': official,
                              'enabled': true,
                            });
                            await r.save();
                          }),
                          child: const Text('恢复官方订阅源'),
                        ),
                      TextButton(
                        onPressed: () => run(addSource),
                        child: const Text('＋ 添加订阅源'),
                      ),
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
