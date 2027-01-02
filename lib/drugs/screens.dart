import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../exchange.dart' show files, writeFile;
import '../store.dart';
import 'library.dart';
import '../calc/catalog.dart' as clinical;
import '../calc/screens.dart' show openCalc;
import 'services.dart';

typedef Refresh = void Function();
typedef View = Widget Function(BuildContext, Refresh);
void tell(BuildContext c, String s) {
  if (c.mounted) {
    ScaffoldMessenger.of(c)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(s)));
  }
}

Future<void> guard(BuildContext c, Future<void> Function() fn) async {
  try {
    await fn();
  } catch (e) {
    if (c.mounted) {
      tell(c, e is FormatException ? e.message : '操作失败，请检查输入、网络及服务配置');
    }
  }
}

Future<void> page(
  BuildContext c,
  String title,
  View view, {
  List<Widget> Function(BuildContext, Refresh)? actions,
}) => Navigator.push(
  c,
  MaterialPageRoute(
    builder: (_) => StatefulBuilder(
      builder: (ctx, set) {
        void update() {
          if (ctx.mounted) set(() {});
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(title),
            actions: actions?.call(ctx, update),
          ),
          body: SafeArea(child: view(ctx, update)),
        );
      },
    ),
  ),
);
Widget column(List<Widget> children) => ListView(
  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
  children: children,
);
Widget line(String title, VoidCallback tap, {String? sub, IconData? icon}) =>
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: icon == null ? null : Icon(icon),
      title: Text(title),
      subtitle: sub == null ? null : Text(sub),
      trailing: const Icon(Icons.chevron_right),
      onTap: tap,
    );
Widget input(
  J m,
  String k, {
  bool secret = false,
  int lines = 1,
  String? hint,
}) => Padding(
  key: ValueKey(k == "模型" ? "模型-${m[k]}" : k),
  padding: const EdgeInsets.symmetric(vertical: 7),
  child: TextFormField(
    initialValue: m[k],
    obscureText: secret,
    minLines: lines,
    maxLines: secret ? 1 : lines + 3,
    decoration: InputDecoration(
      labelText: k,
      hintText: hint,
      border: const OutlineInputBorder(),
    ),
    onChanged: (v) {
      if (v.trim().isEmpty) {
        m.remove(k);
      } else {
        m[k] = v.trim();
      }
    },
  ),
);
Future<J?> form(
  BuildContext c,
  String title,
  List<String> keys, {
  J? initial,
  String? help,
  int lines = 1,
  String ok = '确定',
}) async {
  final m = copy(initial ?? {});
  return showDialog<J>(
    context: c,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (help != null) Text(help),
            for (final k in keys) input(m, k, lines: lines),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: () => Navigator.pop(ctx, m), child: Text(ok)),
      ],
    ),
  );
}

Future<bool> yes(BuildContext c, String title, String text) async =>
    await form(c, title, [], help: text) != null;
Future<String?> choose(
  BuildContext c,
  String title,
  Iterable<String> options,
) => showModalBottomSheet<String>(
  context: c,
  useSafeArea: true,
  showDragHandle: true,
  builder: (ctx) => column([
    Text(title, style: Theme.of(ctx).textTheme.titleLarge),
    for (final k in options)
      ListTile(title: Text(k), onTap: () => Navigator.pop(ctx, k)),
  ]),
);
Future<void> drugSettings(BuildContext context, Store db) async {
  final lib = Drugs(db);
  await lib.load();
  final J m = {...defaults, ...lib.config};
  if (!context.mounted) return;
  await page(
    context,
    '药物与 AI 设置',
    (c, u) => column([
      const Text('仅主动查询时发送药名和问题。请勿输入患者信息、原始医嘱或在提示词中放置隐私。'),
      for (final k in [
        'Base URL',
        'API Key',
        '模型',
        '备用模型',
        '检索 URL',
        '检索 Key',
        '提示词',
      ])
        input(
          m,
          k,
          secret: k.endsWith('Key'),
          lines: k == '提示词' ? 4 : 1,
          hint: k == '备用模型' ? '多个名称用逗号隔开' : null,
        ),
      line('切换模型', () async {
        final name = await choose(c, '选择模型', split(m['备用模型'] ?? ''));
        if (name != null) {
          m['模型'] = name;
          u();
        }
      }, sub: m['模型']),
      line(
        '测试连接',
        () => guard(c, () async {
          await Compatible(m).complete('只返回 JSON 对象', '返回 {"ok":true}');
          if (c.mounted) tell(c, '模型已连接');
        }),
      ),
      const Divider(),
      const Text('公共药库 · 下载无需 Token'),
      for (final k in ['Pages', '仓库', 'GitHub Token'])
        input(m, k, secret: k.endsWith('Token')),
      line(
        '清除 AI 缓存',
        () => guard(c, () async {
          await lib.device('cache', {});
          if (c.mounted) tell(c, '已清除');
        }),
      ),
      FilledButton(
        onPressed: () => guard(c, () async {
          await lib.device('config', m);
          if (c.mounted) Navigator.pop(c);
        }),
        child: const Text('保存设置'),
      ),
    ]),
  );
}

class DrugHome extends StatefulWidget {
  final Store db;
  final Future<List<int>> Function(String, int) fetch;
  const DrugHome(this.db, {super.key, this.fetch = fetchDrugPage});
  @override
  State<DrugHome> createState() => _Home();
}

class _Home extends State<DrugHome> {
  late final lib = Drugs(widget.db);
  String q = '', filter = '全部';
  bool ready = false;
  @override
  void initState() {
    super.initState();
    guard(context, () async {
      await lib.load();
      ready = true;
      refresh();
    });
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  Future<void> save() async {
    await lib.save();
    refresh();
  }

  bool importing = false;
  Future<void> importLibrary(BuildContext c, Refresh update) async {
    if (importing) return;
    importing = true;
    update();
    try {
      await guard(c, () async {
        final plan = await DrugSync(lib, fetch: widget.fetch).preview();
        if (!mounted || !c.mounted) return;
        final ok = await form(
          c,
          '从药库导入 · v${plan.version}',
          [],
          help:
              '新增 ${plan.added} 种　更新 ${plan.updated} 种\n待处理冲突 ${plan.conflicts} 条'
              '${plan.other > 0 ? '\n分类与模板变动 ${plan.other} 条' : ''}'
              '\n\n冲突项保留本地版本，可在药库管理中处理。收藏和个人展示偏好保留。待补全药名未经核实。',
          ok: '确认导入',
        );
        if (ok == null || !mounted || !c.mounted) return;
        await plan.apply();
        refresh();
        if (c.mounted) {
          tell(
            c,
            '已同步 · 新增 ${plan.added} 种，更新 ${plan.updated} 种，冲突 ${plan.conflicts} 条',
          );
        }
      });
    } finally {
      importing = false;
      update();
    }
  }

  String title(String id) {
    final d = lib.items[id];
    if (d == null || d['通用名'] == null) return id;
    return [d['通用名'], if (d['商品名'] != null) '（${d['商品名']}）'].join();
  }

  Widget tile(BuildContext c, String id, Refresh u) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title(id)),
    subtitle: Text(
      [
        lib.items[id]['药理分类'],
        lib.items[id]['临床分类'],
        if (lib.items[id]['审核'] != '已审核') drugStatus(lib.items[id]),
      ].whereType<String>().join(' · '),
    ),
    trailing: star(c, id, u),
    onTap: () => guard(c, () async {
      await detail(c, id);
      u();
    }),
  );
  Widget star(BuildContext c, String id, Refresh u) => IconButton(
    tooltip: '收藏',
    icon: Icon(lib.stars.contains(id) ? Icons.star : Icons.star_border),
    onPressed: () => guard(c, () async {
      if (!lib.stars.remove(id)) lib.stars.add(id);
      await save();
      u();
    }),
  );
  @override
  Widget build(BuildContext context) {
    if (!ready) return const Center(child: CircularProgressIndicator());
    final list =
        (filter == '收藏'
                ? lib.stars.cast<String>()
                : filter == '最近'
                ? lib.recent.cast<String>()
                : lib.ids)
            .where(
              (id) =>
                  lib.items.containsKey(id) &&
                  (q.isEmpty || matches(lib.items[id], q)),
            )
            .toList();
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: list.length + 1,
      itemBuilder: (c, i) => i > 0
          ? tile(c, list[i - 1], refresh)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '药名、首字母、类别或本院药名',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (s) => setState(() => q = s.trim()),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final k in ['全部', '收藏', '最近'])
                      ChoiceChip(
                        label: Text(k),
                        selected: filter == k,
                        onSelected: (_) => setState(() => filter = k),
                      ),
                    ActionChip(
                      label: const Text('分类'),
                      onPressed: () => categories(c),
                    ),
                  ],
                ),
                FilledButton.tonalIcon(
                  onPressed: importing
                      ? null
                      : () => importLibrary(context, refresh),
                  icon: Icon(
                    importing
                        ? Icons.hourglass_top
                        : Icons.cloud_download_outlined,
                  ),
                  label: Text(importing ? '正在获取药库…' : '从药库导入'),
                ),
                OutlinedButton.icon(
                  onPressed: () => reviewHub(c),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: Text('药库草稿 · 下载与审核 ${lib.reviews.length}'),
                ),
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => edit(c, 'd:${uid()}'),
                      child: const Text('新增药物'),
                    ),
                    TextButton(
                      onPressed: () => imports(c),
                      child: const Text('批量导入'),
                    ),
                    TextButton(
                      onPressed: () => manage(c),
                      child: const Text('药库管理'),
                    ),
                    TextButton(
                      onPressed: () => query(c),
                      child: const Text('AI 查药'),
                    ),
                  ],
                ),
                if (lib.drafts.isNotEmpty || queue.isNotEmpty)
                  line('AI 任务与审核 · ${lib.drafts.length} 份草稿', () => jobs(c)),
                if (q.isNotEmpty &&
                    filter == '全部' &&
                    matches({'通用名': '替罗非班', '简称': '盐酸替罗非班、tirofiban'}, q))
                  line(
                    '替罗非班微泵',
                    () => openCalc(
                      c,
                      clinical.catalog.singleWhere(
                        (item) => item.name == '替罗非班微泵',
                      ),
                    ),
                    icon: Icons.calculate_outlined,
                  ),
                if (list.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Text(q.isEmpty ? '这里还没有药物' : '未找到匹配药物'),
                          if (q.isNotEmpty)
                            FilledButton.tonal(
                              onPressed: () => query(c),
                              child: const Text('用 AI 查询此药'),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Future<void> reviewCard(BuildContext parent, String id) async {
    final J draft = lib.reviews[id];
    final J? local = lib.items[id];
    final changed = local != null && !lib.untouchedDraft(id);
    final blocked = lib.part('conflicts').containsKey(id) || local == null;
    final info = fields(draft);
    final previous = local == null ? <String, dynamic>{} : fields(local);
    bool checked = false;
    await page(
      parent,
      '核对 · ${draft['通用名']}',
      (c, u) => column([
        const Text('待审核 · 请逐项核对具体制剂、用法与原始来源。未列出不代表无风险。'),
        if (blocked) alert(c, '请先在药库管理中处理同名或远端冲突，并同步正式药库。'),
        if (changed) alert(c, '本机已有资料。下载不会覆盖，以下显示本机与草稿的差异。'),
        for (final k in info.keys.where(critical)) alert(c, info[k]),
        for (final k in <String>{
          ...meta.where((k) => k != '本院药名'),
          ...info.keys,
          ...previous.keys,
        })
          if ((draft[k] ?? info[k] ?? local?[k] ?? previous[k]) != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(k),
              subtitle: SelectableText(
                [
                  if (changed &&
                      (local[k] ?? previous[k]) != (draft[k] ?? info[k]))
                    '本机：${local[k] ?? previous[k] ?? '未填'}\n草稿：${draft[k] ?? info[k] ?? '未填'}'
                  else
                    '${draft[k] ?? info[k] ?? ''}',
                ].join(),
              ),
            ),
        if (!blocked) ...[
          if (changed)
            line('保留本机资料，移除此份草稿', () async {
              if (!await yes(c, '保留本机资料？', '本机审核状态不变。此份草稿下次有变动时再提示。')) return;
              lib.reviews.remove(id);
              await save();
              if (c.mounted) Navigator.pop(c);
            }),
          line('编辑后审核', () async {
            final merged = copy(draft);
            if (changed) {
              merged.addAll(copy(local));
              merged['字段'] = <String, dynamic>{
                ...?draft['字段'],
                ...?local['字段'],
              };
              if (local['来源'] != draft['来源']) {
                merged['来源'] = [
                  local['来源'],
                  draft['来源'],
                ].whereType<String>().join('\n');
              }
            }
            if (local['本院药名'] != null) merged['本院药名'] = local['本院药名'];
            await edit(c, id, initial: merged, reviewId: id);
            if (!lib.reviews.containsKey(id) && c.mounted) Navigator.pop(c);
          }, sub: '同名字段优先保留本机内容，请核对后保存'),
          if (!changed) ...[
            CheckboxListTile(
              value: checked,
              title: const Text('已人工核对内容和来源'),
              onChanged: (v) {
                checked = v!;
                u();
              },
            ),
            FilledButton(
              onPressed: !checked
                  ? null
                  : () => guard(c, () async {
                      require(
                        lib.untouchedDraft(id) &&
                            hash(lib.publishable(id)) == hash(draft),
                        '内容已改变，请重新核对',
                      );
                      final d = copy(lib.items[id])..['审核'] = '已审核';
                      validateItem(id, d);
                      lib.items[id] = d;
                      lib.reviews.remove(id);
                      await save();
                      if (c.mounted) Navigator.pop(c);
                    }),
              child: const Text('审核通过并保存到本机'),
            ),
          ],
        ],
      ]),
    );
  }

  Future<void> reviewHub(BuildContext parent) async {
    String query = '';
    bool busy = false;
    await page(parent, '药库草稿', (c, u) {
      final ids = lib.reviews.keys
          .where((id) => query.isEmpty || matches(lib.reviews[id], query))
          .toList();
      return column([
        Text(
          '草稿版本 ${lib.data['reviewVersion'] ?? 0}  ·  待核对 ${lib.reviews.length} 条',
        ),
        const Text('同时同步正式库。草稿可离线查阅，未经核实不能直接用于处方。'),
        FilledButton.icon(
          icon: const Icon(Icons.cloud_download_outlined),
          label: Text(busy ? '正在检查版本…' : '下载或更新草稿'),
          onPressed: busy
              ? null
              : () async {
                  busy = true;
                  u();
                  try {
                    await guard(c, () async {
                      final r = await DrugSync(
                        lib,
                        fetch: widget.fetch,
                      ).reviewPreview();
                      if (!c.mounted ||
                          !await yes(
                            c,
                            '同步草稿 v${r.version}？',
                            '草稿包 ${r.changed} 条，同步后待核对 ${r.pending} 条。\n正式库新增 ${r.plan.added}，更新 ${r.plan.updated}，冲突 ${r.plan.conflicts}。\n\n仅自动填充未修改的药名卡和旧草稿。保留本机修改、收藏与个人展示。',
                          )) {
                        return;
                      }
                      await r.plan.apply();
                      refresh();
                      if (c.mounted) tell(c, '已同步，可离线核对');
                    });
                  } finally {
                    busy = false;
                    u();
                  }
                },
        ),
        OutlinedButton(
          onPressed: busy
              ? null
              : () async {
                  await upload(c, reviewedOnly: true);
                  u();
                },
          child: const Text('批量发布已审核药物'),
        ),
        TextField(
          decoration: const InputDecoration(
            hintText: '筛选待审核药名、拼音或分类',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (s) {
            query = s.trim();
            u();
          },
        ),
        if (ids.isEmpty) const ListTile(title: Text('当前没有匹配的待审草稿')),
        for (final id in ids)
          line(
            lib.reviews[id]['通用名'],
            () async {
              if (busy) return;
              await reviewCard(c, id);
              u();
            },
            sub: lib.part('conflicts').containsKey(id)
                ? '冲突 · 请在药库管理处理'
                : lib.untouchedDraft(id)
                ? lib.reviews[id]['药理分类'] ?? '待审核'
                : '对照本机资料',
          ),
      ]);
    });
    refresh();
  }

  Future<void> edit(
    BuildContext parent,
    String id, {
    J? initial,
    String? draftKey,
    String? reviewId,
  }) async {
    final d = copy(initial ?? lib.items[id] ?? {});
    final J f = d.putIfAbsent('字段', () => <String, dynamic>{});
    bool reviewed = false;
    await page(
      parent,
      reviewId != null
          ? '编辑药库草稿'
          : draftKey == null
          ? '编辑药物'
          : '审核 AI 草稿',
      (c, u) => column([
        if (draftKey != null) ...[
          const Text('请逐项对照原始来源。保存后仍可保留为待审核。'),
          if (lib.items[id] != null)
            ExpansionTile(
              title: const Text('对照现有资料'),
              children: [
                for (final e in fields(lib.items[id]).entries)
                  ListTile(title: Text(e.key), subtitle: Text(e.value)),
              ],
            ),
        ],
        for (final k in meta)
          input(d, k, hint: groups.contains(k) ? '多项用顿号分隔，如 系统 → 类别' : null),
        for (final key in ['制剂', '方案']) ...[
          for (final J row in d[key] ?? [])
            ListTile(
              title: Text(row.values.join(' · ')),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  d[key].remove(row);
                  u();
                },
              ),
              onTap: () async {
                final m = await form(
                  c,
                  key,
                  key == '制剂' ? product : plan,
                  initial: row,
                );
                if (m != null) {
                  row
                    ..clear()
                    ..addAll(m);
                  u();
                }
              },
            ),
          line('添加$key', () async {
            final m = await form(c, key, key == '制剂' ? product : plan);
            if (m != null && m.isNotEmpty) {
              (d[key] ??= []).add(m);
              u();
            }
          }, icon: Icons.add),
        ],
        for (final k in <String>{...labels, ...f.keys}) input(f, k),
        line('新增自定义字段', () async {
          final m = await form(c, '自定义字段', ['标题', '内容']);
          if (m?['标题'] != null && meta.contains(m!['标题'])) return;
          if (m?['标题'] != null &&
              m?['内容'] != null &&
              !f.containsKey(m!['标题'])) {
            f[m['标题']] = m['内容'];
            u();
          }
        }),
        CheckboxListTile(
          value: reviewed,
          title: const Text('已人工核对内容和来源'),
          onChanged: (v) {
            reviewed = v!;
            u();
          },
        ),
        FilledButton(
          onPressed: () => guard(c, () async {
            d['审核'] = reviewed ? '已审核' : '待审核';
            validateItem(id, d);
            final other = lib.find(d);
            if (other != null &&
                other != id &&
                !await yes(c, '可能重复', '已匹配 ${title(other)}，仍单独保存？')) {
              return;
            }
            lib.classify(d);
            lib.items[id] = d;
            if (reviewed) lib.reviews.remove(id);
            if (draftKey != null) lib.drafts.remove(draftKey);
            await save();
            if (c.mounted) Navigator.pop(c);
          }),
          child: const Text('保存到本机'),
        ),
      ]),
    );
  }

  Future<void> categories(BuildContext parent) => page(
    parent,
    '药物分类',
    (c, u) => column([
      line('新增分类', () async {
        await editCategory(c, null);
        u();
      }, icon: Icons.add),
      for (final g in groups) ...[
        Text(g, style: Theme.of(c).textTheme.titleMedium),
        for (final s in lib.classes.where((s) => s.startsWith('$g/')))
          line(s.substring(g.length + 1), () async {
            await group(c, s);
            u();
          }),
      ],
    ]),
  );
  Future<void> editCategory(BuildContext c, String? s) async {
    final g = s?.split('/').first ?? await choose(c, '分类维度', groups);
    if (g == null || !c.mounted) return;
    final m = await form(
      c,
      g,
      [if (s == null) '名称', '关键词', '共性', '重大警示', '来源'],
      initial:
          lib.items['c:$s'] ??
          {'维度': g, if (s != null) '名称': s.substring(g.length + 1)},
      help: '关键词用顿号分隔，按药名匹配已有和新增药物。',
    );
    if (m == null || m['名称'] == null) return;
    lib.items['c:$g/${m['名称']}'] = m;
    for (final id in lib.ids) {
      lib.classify(lib.items[id]);
    }
    await save();
  }

  Future<void> group(
    BuildContext parent,
    String s,
  ) => page(parent, s.split('/').last, (c, u) {
    final d = lib.items['c:$s'] ?? {};
    final ids = lib.ids.where((id) => cats(lib.items[id]).contains(s)).toList();
    final all = {for (final id in ids) id: fields(lib.items[id])};
    return column([
      if (d['重大警示'] != null) alert(c, d['重大警示']),
      if (d['共性'] != null) Text(d['共性']),
      if (d['来源'] != null) Text(d['来源']),
      line('编辑分类', () async {
        await editCategory(c, s);
        u();
      }),
      if (ids.length > 1)
        ExpansionTile(
          title: const Text('同类差异 · 空缺不代表无风险'),
          children: [
            for (final k in <String>{for (final f in all.values) ...f.keys})
              if (all.values
                          .map((f) => f[k])
                          .whereType<String>()
                          .toSet()
                          .length >
                      1 ||
                  critical(k))
                ListTile(
                  title: Text(k),
                  subtitle: Text(
                    [
                      for (final id in ids)
                        if (all[id]![k] != null) '${title(id)}  ${all[id]![k]}',
                    ].join('\n'),
                  ),
                ),
          ],
        ),
      for (final id in ids) tile(c, id, u),
    ]);
  });
  Widget alert(BuildContext c, String s) => Card(
    color: Theme.of(c).colorScheme.errorContainer,
    child: ListTile(leading: const Icon(Icons.warning_amber), title: Text(s)),
  );

  List<Widget> compactFields(
    List<String> order,
    J style,
    J f,
    Widget Function(String) field,
  ) {
    final result = <Widget>[];
    const clusters = [
      ['作用靶点', '常用规格'],
      ['单次剂量', '途径', '频次', '服药时间'],
      ['起效时间', '半衰期'],
    ];
    final visible = order
        .where((k) => !critical(k) && style[k] != '隐藏')
        .toList();
    for (int i = 0; i < visible.length; i++) {
      final k = visible[i];
      final group = clusters.where((g) => g.contains(k)).firstOrNull;
      if (group == null || !['常显', null].contains(style[k])) {
        result.add(field(k));
        continue;
      }
      final run = [k];
      while (i + 1 < visible.length &&
          group.contains(visible[i + 1]) &&
          ['常显', null].contains(style[visible[i + 1]])) {
        run.add(visible[++i]);
      }
      if (run.length == 1) {
        result.add(field(k));
        continue;
      }
      result.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
          child: Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              for (final key in run)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$key  ',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextSpan(text: f[key]),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return result;
  }

  Future<void> detail(BuildContext parent, String id) async {
    lib.recent
      ..remove(id)
      ..insert(0, id);
    if (lib.recent.length > 40) lib.recent.removeLast();
    await save();
    if (!parent.mounted) return;
    await page(
      parent,
      '速查',
      (c, u) {
        final J? d = lib.items[id];
        if (d == null) return const SizedBox();
        final l = lib.effective(id), f = fields(d);
        final order = lib.order(id, l);
        final J style = l['模式'];
        Widget field(String k) {
          final mode = style[k];
          if (mode == '展开') {
            return ExpansionTile(
              title: Text(k),
              children: [ListTile(title: Text(f[k]))],
            );
          }
          return Container(
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 8),
            color: mode == '重点'
                ? Theme.of(c).colorScheme.secondaryContainer
                : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 86,
                  child: Text(
                    k,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Expanded(child: SelectableText(f[k])),
              ],
            ),
          );
        }

        return column([
          Text(title(id), style: Theme.of(c).textTheme.titleLarge),
          Text(
            [
              d['药理分类'],
              d['临床分类'],
              drugStatus(d),
            ].whereType<String>().join('  ·  '),
          ),
          for (final item in clinical.catalog)
            if (relatedCalculator(d['通用名']) == item.name)
              line(
                item.name,
                () => openCalc(c, item, drugName: d['通用名']),
                icon: Icons.calculate_outlined,
              ),
          if (lib.reviews.containsKey(id))
            line('核对药库草稿', () async {
              await reviewCard(c, id);
              u();
            }),
          for (final s in cats(d))
            if (lib.items['c:$s']?['重大警示'] != null)
              alert(c, lib.items['c:$s']['重大警示']),
          for (final k in order.where(critical)) alert(c, '$k  ${f[k]}'),
          const Divider(),
          ...compactFields(order, style, f, field),
          if (order.any((k) => style[k] == '隐藏' && !critical(k)))
            ExpansionTile(
              title: const Text('查看隐藏信息'),
              children: [
                for (final k in order)
                  if (style[k] == '隐藏' && !critical(k)) field(k),
              ],
            ),
          const Divider(),
          const Text('未列出不代表无风险。使用前请核对原始资料。'),
          if (d['来源'] != null) SelectableText('来源  ${d['来源']}'),
          Wrap(
            spacing: 6,
            children: [
              for (final s in cats(d))
                ActionChip(
                  label: Text(s.split('/').last),
                  onPressed: () async {
                    await group(c, s);
                    u();
                  },
                ),
            ],
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: () async {
                  await edit(c, id);
                  u();
                },
                child: const Text('编辑资料'),
              ),
              TextButton(
                onPressed: () async {
                  final task = await choose(
                    c,
                    '选择补全方式',
                    tasks.where((t) => t != '追问'),
                  );
                  if (task != null && c.mounted) {
                    await query(c, id: id, task: task);
                    u();
                  }
                },
                child: const Text('AI 补全'),
              ),
              TextButton(
                onPressed: () async {
                  await query(c, id: id, task: '追问');
                  u();
                },
                child: const Text('AI 追问'),
              ),
            ],
          ),
          line('个人备注', () async {
            final m = await form(
              c,
              '个人备注',
              ['备注'],
              initial: {'备注': lib.part('notes')[id] ?? ''},
              lines: 3,
            );
            if (m != null) {
              lib.part('notes')[id] = m['备注'];
              await save();
              u();
            }
          }, sub: lib.part('notes')[id]),
          TextButton(
            onPressed: () async {
              if (await yes(c, '仅删除本机药物？', title(id))) {
                lib.items.remove(id);
                lib.stars.remove(id);
                lib.recent.remove(id);
                lib.part('notes').remove(id);
                lib.personal.remove(id);
                await save();
                if (c.mounted) Navigator.pop(c);
              }
            },
            child: const Text('从本机删除'),
          ),
        ]);
      },
      actions: (c, u) => [
        star(c, id, u),
        TextButton(
          onPressed: () async {
            await trim(c, id);
            u();
          },
          child: const Text('编辑展示'),
        ),
      ],
    );
  }

  Future<void> trim(BuildContext parent, String id) async {
    final scope = await choose(parent, '应用范围', [
      '当前药物',
      ...cats(lib.items[id]),
      '全局药物',
    ]);
    if (scope == null || !parent.mounted) return;
    final s = scope == '当前药物'
        ? id
        : scope == '全局药物'
        ? '*'
        : scope;
    final l = lib.effective(id, through: s);
    final J local = copy(lib.personal[s] ?? {}), d = copy(lib.items[id]);
    final J mode = local.putIfAbsent('模式', () => <String, dynamic>{});
    final order = lib.order(id, l)..removeWhere(critical);
    final J f = d.putIfAbsent('字段', () => <String, dynamic>{});
    bool changed = false;
    await page(
      parent,
      '编辑展示',
      (c, u) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('$scope · 拖动排序。展示偏好仅存本机，文字编辑仅修改当前药物资料。重大警示独立常显。'),
          ),
          Expanded(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: order.length,
              onReorderItem: (a, b) {
                order.insert(b, order.removeAt(a));
                local['顺序'] = order;
                u();
              },
              itemBuilder: (_, i) {
                final k = order[i];
                return ListTile(
                  key: ValueKey(k),
                  leading: ReorderableDragStartListener(
                    index: i,
                    child: const Icon(Icons.drag_handle),
                  ),
                  title: Text(k),
                  subtitle: Text(fields(d)[k] ?? ''),
                  onTap: !f.containsKey(k)
                      ? () async {
                          final parts = k.split(' ');
                          final J row =
                              d[parts.first][int.parse(parts.last) - 1];
                          final m = await form(
                            c,
                            k,
                            parts.first == '制剂' ? product : plan,
                            initial: row,
                          );
                          if (m != null && m.isNotEmpty) {
                            row
                              ..clear()
                              ..addAll(m);
                            changed = true;
                            u();
                          }
                        }
                      : () async {
                          final m = await form(
                            c,
                            '精简内容',
                            [k],
                            initial: {k: f[k]},
                            lines: 3,
                          );
                          if (m?[k] != null) {
                            f[k] = m![k];
                            changed = true;
                            u();
                          }
                        },
                  trailing: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      IconButton(
                        tooltip: '置顶',
                        icon: const Icon(Icons.vertical_align_top),
                        onPressed: () {
                          order
                            ..remove(k)
                            ..insert(0, k);
                          local['顺序'] = order;
                          u();
                        },
                      ),
                      DropdownButton<String>(
                        value: mode[k] ?? l['模式'][k] ?? '常显',
                        items: [
                          for (final a in modes)
                            DropdownMenuItem(value: a, child: Text(a)),
                        ],
                        onChanged: (a) {
                          mode[k] = a;
                          u();
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: () async {
                  final m = await form(c, '当前药物', ['标题', '内容']);
                  final k = m?['标题'];
                  if (k == null ||
                      m?['内容'] == null ||
                      fields(d).containsKey(k)) {
                    return;
                  }
                  f[k] = m!['内容'];
                  if (!critical(k)) order.add(k);
                  changed = true;
                  u();
                },
                child: const Text('新增字段'),
              ),
              TextButton(
                onPressed: () async {
                  lib.personal.remove(s);
                  await save();
                  if (c.mounted) Navigator.pop(c);
                },
                child: const Text('恢复此范围默认'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('撤销本次'),
              ),
              FilledButton(
                onPressed: () async {
                  try {
                    validateItem(id, d);
                  } on FormatException catch (e) {
                    tell(c, e.message);
                    return;
                  }
                  lib.personal[s] = local;
                  if (changed) {
                    d['审核'] = '待审核';
                    lib.items[id] = d;
                  }
                  await save();
                  if (c.mounted) Navigator.pop(c);
                },
                child: const Text('保存'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<String?> read() async {
    final b = await files.invokeMethod<Uint8List>('openBackup');
    return b == null ? null : utf8.decode(b);
  }

  List get queue => lib.data.putIfAbsent('queue', () => []);
  Future<void> imports(BuildContext parent) async {
    final m = <String, dynamic>{};
    await page(
      parent,
      '批量导入',
      (c, u) => column([
        const Text('每行一个药名，也可导入 UTF-8 TXT、CSV 或药库 JSON。重复名称会跳过。'),
        input(m, '药名', lines: 6),
        line(
          '选择文件并导入',
          () => guard(c, () async {
            final s = await read();
            if (s != null && c.mounted) await ingest(c, s, false);
          }),
        ),
        FilledButton(
          onPressed: () => guard(c, () => ingest(c, m['药名'] ?? '', false)),
          child: const Text('导入本机'),
        ),
        OutlinedButton(
          onPressed: () => guard(c, () => ingest(c, m['药名'] ?? '', true)),
          child: const Text('AI 批量整理'),
        ),
      ]),
    );
  }

  Future<void> ingest(BuildContext c, String s, bool ai) async {
    final data = parseInput(s);
    data.forEach((k, v) => validateItem(k, v));
    if (!ai) {
      final n = lib.add(data);
      await save();
      if (c.mounted) {
        Navigator.pop(c);
        if (mounted) tell(context, '已添加 $n 条，跳过 ${data.length - n} 条');
      }
      return;
    }
    final t = await choose(c, '选择任务', ['识别与分类', '简要卡片', '详细卡片', '仅补缺失']);
    if (t == null) return;
    final names = <String>{};
    for (final d in data.values) {
      if (d['通用名'] == null) continue;
      final id = lib.find(d);
      final name = id == null ? d['通用名'] : lib.items[id]['通用名'];
      checkInput(name);
      names.add(name);
    }
    for (final n in names) {
      if (!queue.any((r) => norm(r['name']) == norm(n) && r['task'] == t)) {
        queue.add({'name': n, 'task': t, 'state': '等待'});
      }
    }
    await save();
    if (c.mounted) {
      Navigator.pop(c);
      if (mounted) await jobs(context);
    }
  }

  Future<void> query(BuildContext c, {String? id, String task = '详细卡片'}) =>
      guard(c, () async {
        final d = lib.items[id];
        final m = await form(
          c,
          'AI · $task',
          [
            if (id == null) '药名',
            '厂家与规格',
            if (task == '追问') '问题',
            if (task == '指定字段') '字段名',
          ],
          initial: ifName(id),
          help: '将发送 ${d?['通用名'] ?? '所填药名'} 和本次输入。请勿填写患者资料或医嘱。',
        );
        if (m == null || !c.mounted) return;
        final String name = d?['通用名'] ?? m['药名'] ?? '';
        if (id == null) {
          final hit = lib.find({'通用名': name});
          if (hit != null && m['厂家与规格'] == null) {
            await detail(c, hit);
            return;
          }
        }
        final String extra = m['问题'] ?? m['字段名'] ?? '';
        if (['追问', '指定字段'].contains(task)) {
          require(extra.isNotEmpty, '请填写问题或字段');
        }
        tell(c, '正在查询，结果待人工核实');
        final a = await DrugAI(lib).run(
          [name, m['厂家与规格']].whereType<String>().join(' '),
          task,
          extra: extra,
          existing: ifFields(d),
          refresh: ['重新生成', '指定字段'].contains(task),
        );
        if (!mounted || !c.mounted) return;
        if (task == '追问') {
          final choice = await choose(c, '${a['回答']}\n${a['来源']}', [
            '个人备注',
            '特殊',
            '自定义字段',
            ...fields(d).keys.where((k) => d['字段']?[k] != null),
          ]);
          if (choice == null || !c.mounted) return;
          final v = await form(
            c,
            '追加到$choice',
            [if (choice == '自定义字段') '标题', '内容'],
            initial: {'内容': a['回答']},
            lines: 2,
          );
          if (v?['内容'] == null) return;
          if (choice == '个人备注') {
            final notes = lib.part('notes');
            notes[id!] = [notes[id], v!['内容']].whereType<String>().join('\n');
            await save();
            return;
          }
          final k = choice == '自定义字段' ? v!['标题'] : choice;
          if (k == null) return;
          a.remove('回答');
          a['通用名'] = name;
          a['字段'] = {
            k: [d['字段']?[k], v!['内容']].whereType<String>().join('\n'),
          };
          task = '追加';
        }
        final key = uid();
        lib.drafts[key] = {'id': id, 'result': a, 'task': task, 'field': extra};
        await save();
        if (c.mounted) await review(c, key);
      });
  J ifName(String? id) => id == null ? {'药名': q} : {};
  List<String> ifFields(J? d) =>
      d == null ? [] : fields(d).keys.where(labels.contains).toList();
  Future<void> review(BuildContext c, String key) async {
    final r = lib.drafts[key];
    final J a = copy(r['result']);
    final id = r['id'] ?? lib.find(a) ?? 'd:${uid()}';
    final J? old = lib.items[id];
    final task = r['task'];
    if (['指定字段', '特殊风险', '同类区别', '追加'].contains(task)) {
      final k = task == '指定字段'
          ? r['field']
          : task == '同类区别'
          ? '同类区别'
          : '特殊';
      retainProductAlerts(a);
      a.removeWhere((key, v) => !['字段', '来源', '通用名'].contains(key));
      if (task != '追加') {
        a['字段']?.removeWhere((name, v) => !critical(name) && name != k);
      }
    }
    bool replace = task == '追加';
    if (old != null &&
        norm(a['通用名']) != norm(old['通用名']) &&
        !names(a).map(norm).contains(norm(old['通用名']))) {
      if (!await yes(
        c,
        '药名不一致',
        'AI 返回 ${a['通用名']}，本机为 ${title(id)}。确认是同一药品？',
      )) {
        return;
      }
    }
    if (!c.mounted) return;
    if (old != null && ['重新生成', '指定字段'].contains(task)) {
      final x = await choose(c, '${title(id)} · 现有内容可能已审核', [
        '仅补缺失',
        '允许替换已有资料',
        '取消',
      ]);
      if (x == null || x == '取消') return;
      replace = x == '允许替换已有资料';
    }
    final next = old == null
        ? a
        : mergeDraft(old, a, lib.effective(id), replace: replace);
    if (old != null &&
        task == '识别与分类' &&
        old.length == 1 &&
        a['通用名'] != old['通用名']) {
      next['通用名'] = a['通用名'];
      next['简称'] = {...split(next['简称'] ?? ''), old['通用名']}.join('、');
    }
    if (c.mounted) await edit(c, id, initial: next, draftKey: key);
  }

  bool running = false, pausing = false;
  Future<void> jobs(BuildContext parent) async {
    await page(
      parent,
      'AI 任务与审核',
      (c, u) => column([
        Text(
          '完成 ${queue.where((r) => r['state'] == '完成').length} / ${queue.length} · 暂停会等待当前项结束',
        ),
        if (queue.isNotEmpty)
          LinearProgressIndicator(
            value: queue.where((r) => r['state'] == '完成').length / queue.length,
          ),
        Wrap(
          children: [
            FilledButton(
              onPressed: running
                  ? () {
                      pausing = true;
                      u();
                    }
                  : () => guard(c, () async {
                      if (!await yes(
                        c,
                        '发送待处理药名？',
                        '仅可发送药名，确认列表没有患者信息或原始医嘱。',
                      )) {
                        return;
                      }
                      if (running || !c.mounted) return;
                      running = true;
                      pausing = false;
                      u();
                      try {
                        for (final row in queue.toList()) {
                          if (pausing || !c.mounted) break;
                          if (row['state'] != '等待') continue;
                          final light = row['task'] == '识别与分类';
                          final batch = light
                              ? queue
                                    .where(
                                      (r) =>
                                          r['state'] == '等待' &&
                                          r['task'] == row['task'],
                                    )
                                    .take(10)
                                    .toList()
                              : [row];
                          try {
                            final ai = DrugAI(lib);
                            final results = light
                                ? await ai.classifyBatch([
                                    for (final r in batch) r['name'],
                                  ])
                                : {
                                    row['name']: await ai.run(
                                      row['name'],
                                      row['task'],
                                      existing: ifFields(
                                        lib.items[lib.find({
                                          '通用名': row['name'],
                                        })],
                                      ),
                                    ),
                                  };
                            if (!mounted || !c.mounted) break;
                            for (final r in batch) {
                              final a = results[r['name']];
                              if (a == null) {
                                r['state'] = '失败';
                                continue;
                              }
                              lib.drafts[uid()] = {
                                'id': lib.find({'通用名': r['name']}),
                                'result': a,
                                'task': r['task'],
                                'input': r['name'],
                              };
                              r['state'] = '完成';
                            }
                          } catch (e) {
                            for (final r in batch) {
                              r['state'] = '失败';
                            }
                          }
                          if (!mounted || !c.mounted) break;
                          await save();
                          u();
                        }
                      } finally {
                        running = false;
                        u();
                      }
                    }),
              child: Text(running ? (pausing ? '正在暂停' : '暂停') : '开始 / 恢复'),
            ),
            TextButton(
              onPressed: running
                  ? null
                  : () async {
                      for (final r in queue) {
                        if (r['state'] == '失败') r['state'] = '等待';
                      }
                      await save();
                      u();
                    },
              child: const Text('重试失败项'),
            ),
            TextButton(
              onPressed: running
                  ? null
                  : () async {
                      queue.removeWhere((r) => r['state'] == '完成');
                      await save();
                      u();
                    },
              child: const Text('清除已完成'),
            ),
          ],
        ),
        for (final k in lib.drafts.keys)
          ListTile(
            title: Text(lib.drafts[k]['result']['通用名']),
            subtitle: Text(
              '待审核 · ${lib.drafts[k]['task']} ${lib.drafts[k]['input'] ?? ''}',
            ),
            onTap: () async {
              await review(c, k);
              u();
            },
            trailing: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () async {
                lib.drafts.remove(k);
                await save();
                u();
              },
            ),
          ),
        for (final r in queue)
          ListTile(
            title: Text(r['name']),
            subtitle: Text('${r['task']} · ${r['state']}'),
            trailing: running
                ? null
                : IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () async {
                      queue.remove(r);
                      await save();
                      u();
                    },
                  ),
          ),
      ]),
    );
    pausing = true;
  }

  Future<void> manage(BuildContext parent) => page(parent, '药库管理', (c, u) {
    final conflicts = lib.part('conflicts');
    return column([
      Text('本机 ${lib.ids.length} 种药物  ·  公共版本 ${lib.data['version'] ?? 0}'),
      line('药物与 AI 设置', () async {
        await drugSettings(c, widget.db);
        await lib.load();
        u();
        refresh();
      }),
      line('药库草稿 · 下载与审核', () async {
        await reviewHub(c);
        u();
      }),
      line('AI 任务与审核', () async {
        await jobs(c);
        u();
      }),
      line(
        '导出本机 JSON',
        () => guard(c, () async {
          if (await yes(c, '明文导出', '包含本院药名、备注、草稿和展示偏好，不包含设备密钥。')) {
            await writeFile(
              'NeuroScale-drugs.json',
              jsonEncode({
                ...pack(lib.items, lib.data['version'] ?? 0),
                'local': lib.data,
              }),
            );
          }
        }),
      ),
      line(
        '从 JSON 恢复',
        () => guard(c, () async {
          final s = await read();
          if (s == null) return;
          final J x = jsonDecode(s);
          final items = readPack(x);
          final data = restoreData(x);
          if (c.mounted &&
              await yes(c, '替换本机药库？', '将恢复 ${items.length} 条记录。建议先导出。')) {
            lib.data = data;
            await save();
            u();
          }
        }),
      ),
      const Divider(),
      line(
        importing ? '正在获取药库…' : '从药库导入',
        () => importLibrary(c, u),
        icon: Icons.cloud_download_outlined,
      ),
      for (final id in conflicts.keys)
        line('冲突 · ${title(id)}', () async {
          final match = lib.items[id] == null && id.startsWith('d:')
              ? lib.find(conflicts[id])
              : null;
          final x = await choose(
            c,
            '远端 ${conflicts[id]}\n本机 ${lib.items[match ?? id]}',
            [if (match != null) '关联同一药物并保留本地', '保留本地', '采用远端'],
          );
          if (x == null) return;
          if (x == '关联同一药物并保留本地') {
            lib.linkLocal(match!, id);
          }
          if (x == '采用远端') {
            lib.accept(id, conflicts[id]);
          } else {
            lib.base[id] = hash(conflicts[id]);
          }
          conflicts.remove(id);
          await save();
          u();
        }),
      line('将个人展示另存为公共模板', () async {
        final s = await choose(c, '仅复制顺序与可见性', lib.personal.keys);
        if (s == null) return;
        lib.items['t:$s'] = copy(lib.personal[s]);
        await save();
        u();
      }),
      line(
        '批量上传变更',
        () => upload(c),
        icon: Icons.cloud_upload_outlined,
        sub: '待补全药名、已审核资料、分类与公共模板',
      ),
    ]);
  });
  Future<void> upload(BuildContext parent, {bool reviewedOnly = false}) async {
    final selected = <String>{};
    final pending = lib.items.keys
        .where(
          (id) =>
              (!reviewedOnly ||
                  id.startsWith('d:') && lib.items[id]['审核'] == '已审核') &&
              !lib.part('conflicts').containsKey(id) &&
              (!id.startsWith('d:') ||
                  lib.items[id]['审核'] == '已审核' ||
                  nameOnly(lib.publishable(id))) &&
              hash(lib.publishable(id)) != lib.base[id],
        )
        .toList();
    await page(
      parent,
      '选择公开上传内容',
      (c, u) => column([
        const Text('确认无患者信息、个人信息或受限内容。将直接提交至 main。'),
        if (pending.isEmpty) const Text('没有可上传的变更'),
        if (reviewedOnly && pending.isNotEmpty)
          CheckboxListTile(
            value: selected.length == pending.length,
            title: Text('全选已审核变更（${pending.length}）'),
            onChanged: (v) {
              if (v!) {
                selected.addAll(pending);
              } else {
                selected.clear();
              }
              u();
            },
          ),
        for (final id in pending)
          CheckboxListTile(
            value: selected.contains(id),
            title: Text(title(id)),
            subtitle: Text(lib.publishable(id).values.join(' · ')),
            onChanged: (v) {
              v! ? selected.add(id) : selected.remove(id);
              u();
            },
          ),
        FilledButton(
          onPressed: selected.isEmpty
              ? null
              : () => guard(c, () async {
                  if (!await yes(c, '确认公开发布？', '将上传 ${selected.length} 条。')) {
                    return;
                  }
                  await DrugSync(lib).push({...selected});
                  if (c.mounted) Navigator.pop(c);
                }),
          child: Text('发布 ${selected.length} 条'),
        ),
      ]),
    );
  }
}

String? relatedCalculator(String? name) => switch (name) {
  '阿替普酶' => '阿替普酶溶栓',
  '替奈普酶' => '替奈普酶溶栓',
  '替罗非班' || '盐酸替罗非班' || '盐酸替罗非班氯化钠注射液' || '盐酸替罗非班注射用浓溶液' => '替罗非班微泵',
  '氯化钾' => '补钾 · 氯化钾',
  '静注人免疫球蛋白' || '静注人免疫球蛋白(pH4)' || '静注人免疫球蛋白（pH4）' => '静丙用量与瓶数',
  '地塞米松' || '泼尼松' || '氢化可的松' || '泼尼松龙' || '甲泼尼龙' => '糖皮质激素等效',
  '阿托伐他汀' ||
  '瑞舒伐他汀' ||
  '辛伐他汀' ||
  '依折麦布' ||
  '依洛尤单抗' ||
  '阿利西尤单抗' => 'LDL-C 降幅与强度',
  _ => null,
};
