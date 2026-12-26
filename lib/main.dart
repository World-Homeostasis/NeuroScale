import 'registry.dart';
import 'center.dart';

import 'dart:convert';
import 'dart:io';

import 'editor.dart';
import 'exchange.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import 'store.dart';
import 'session.dart';
import 'survey.dart';
import 'components.dart';

import 'package:drift/native.dart';

import 'protected.dart';
part 'lock.dart';
part 'starter.dart';
part 'workflow.dart';
part 'rounds.dart';
part 'compare.dart';

Directory? appDir;
bool surveyOpen = false;
late Store db;
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  runApp(
    MaterialApp(debugShowCheckedModeBanner: false, home: PasswordGate(dir)),
  );
}

final prefs = <String, String>{};
Future<void> launch() async {
  for (final row in await db.rows('SELECT * FROM prefs')) {
    prefs[row['k']] = row['v'];
  }
  runApp(const ProviderScope(child: App()));
}

const colors = {
  'blue': ('蓝色', 0xff175eab, 0xffa6c8ff),
  'green': ('绿色', 0xff176b49, 0xff87dbb1),
  'purple': ('紫色', 0xff6941a5, 0xffd3b8ff),
  'yellow': ('黄色', 0xff805600, 0xffffd56a),
};
final appearance = Provider((ref) => Map.of(prefs));
final router = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (_, state) => const Home()),
    GoRoute(
      path: '/record/:id',
      builder: (_, state) => Survey(db, state.pathParameters['id']!),
    ),
    GoRoute(path: '/settings', builder: (_, state) => const Settings()),
  ],
);

class App extends ConsumerWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(appearance);
    final c = colors[p['color']] ?? colors['blue']!;
    ThemeData theme(Brightness b) {
      final seed = Color(b == Brightness.light ? c.$2 : c.$3);
      final dark = b == Brightness.dark;
      final scheme =
          ColorScheme.fromSeed(
            seedColor: seed,
            brightness: b,
            primary: seed,
          ).copyWith(
            surface: Color(dark ? 0xff181e26 : 0xffffffff),
            onSurface: Color(dark ? 0xffe9edf4 : 0xff192637),
            onSurfaceVariant: Color(dark ? 0xffbdc7d5 : 0xff526277),
            surfaceContainerHigh: Color(dark ? 0xff242d38 : 0xffe9eef4),
          );
      final bg = Color(dark ? 0xff10151c : 0xfff4f7fa);
      final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      );
      return ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: bg,
        appBarTheme: AppBarTheme(
          backgroundColor: bg,
          scrolledUnderElevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            fontFamily: 'Roboto',
            color: scheme.onSurface,
            fontWeight: FontWeight.w700,
            fontSize: 22,
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: scheme.surface,
          indicatorColor: seed.withValues(alpha: .14),
          height: 70,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: scheme.surface,
          margin: const EdgeInsets.only(bottom: 10),
          shape: shape.copyWith(
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: .45),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: scheme.surface,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: seed, width: 1.5),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(52, 50),
            shape: shape,
            textStyle: const TextStyle(
              fontFamily: 'Roboto',
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      builder: (_, child) =>
          appDir == null ? child! : PasswordGate(appDir!, content: child),
      locale: const Locale('zh', 'CN'),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('zh', 'CN')],
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: ThemeMode.values.firstWhere(
        (v) => v.name == p['mode'],
        orElse: () => ThemeMode.system,
      ),
    );
  }
}

class Settings extends ConsumerWidget {
  const Settings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(appearance);
    Widget choice(String k, String value, String label, bool selected) =>
        ListTile(
          leading: k == 'color'
              ? CircleAvatar(
                  radius: 10,
                  backgroundColor: Color(colors[value]!.$2),
                )
              : null,
          title: Text(label),
          selected: selected,
          trailing: selected ? const Icon(Icons.check) : null,
          onTap: () async {
            await db.pref(k, value);
            prefs[k] = value;
            ref.invalidate(appearance);
          },
        );
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          if (appDir != null && !surveyOpen)
            ListTile(
              leading: const Icon(Icons.lock_outline),
              title: const Text('修改本机密码'),
              subtitle: const Text('至少 4 位，可用数字'),
              onTap: () => editPassword(context),
            ),
          ExpansionTile(
            title: const Text('外观'),
            leading: const Icon(Icons.palette_outlined),
            children: [
              const ListTile(title: Text('主题色')),
              for (final c in colors.entries)
                choice(
                  'color',
                  c.key,
                  c.value.$1,
                  (colors.containsKey(p['color']) ? p['color'] : 'blue') ==
                      c.key,
                ),
              const Divider(),
              for (final m in {
                'system': '跟随系统',
                'light': '浅色',
                'dark': '深色',
              }.entries)
                choice(
                  'mode',
                  m.key,
                  m.value,
                  (p['mode'] ?? 'system') == m.key,
                ),
            ],
          ),
          ExpansionTile(
            title: const Text('高级设置'),
            leading: const Icon(Icons.tune),
            children: [
              SwitchListTile(
                title: const Text('新评估默认逐题显示'),
                subtitle: const Text('关闭时整表显示，已有草稿保持原样'),
                value: p['view.single'] == '1',
                onChanged: (v) async {
                  final value = v ? '1' : '0';
                  await db.pref('view.single', value);
                  prefs['view.single'] = value;
                  ref.invalidate(appearance);
                },
              ),
              if (!GoRouter.of(context)
                      .routerDelegate
                      .currentConfiguration
                      .uri
                      .path
                      .contains('record') &&
                  !surveyOpen) ...[
                const Section('完整备份 · 独立备份密码'),
                ListTile(
                  title: const Text('创建加密备份'),
                  onTap: () => backup(context, ref, false),
                ),
                ListTile(
                  title: const Text('恢复加密备份'),
                  onTap: () => backup(context, ref, true),
                ),
              ],
              ListTile(
                title: const Text('开源许可'),
                onTap: () async {
                  final text = await rootBundle.loadString(
                    'assets/THIRD_PARTY.txt',
                  );
                  if (!context.mounted) return;
                  await showDialog<void>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('SQLCipher / OpenSSL'),
                      content: SingleChildScrollView(child: Text(text)),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('关闭'),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String stamp(dynamic s) => s.toString().substring(0, 19).replaceFirst('T', ' ');
String person(Json p) => "${p['pid']}  ${p['name']}";

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late final Registry registry = Registry(db);
  Future<void> startRegistry() async {
    try {
      await registry.load();
      if (appDir != null) await registry.refreshAll(automatic: true);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  int tab = 1;
  Json? selected;
  final queries = ['', '', ''];
  String get query => queries[tab];
  set query(String x) => queries[tab] = x;
  String group = '全部',
      detailMode = '按量表',
      sort = 'PID',
      filter = '',
      filterBy = '主要诊断';
  String? currentVisit, disease;
  bool archivedOnly = false;
  List<Json> get available =>
      scales.where((d) => prefs['off.${d["scale_id"]}'] != '1').toList();
  void refresh(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  List<Json> patients = [], records = [];
  Json? scale;
  List<Json> scales = [];
  Future<void> guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is FormatException
                  ? e.message
                  : e is StateError
                  ? e.message
                  : '操作失败，请检查 JSON 格式、文件大小（上限 512 KiB）及存储权限',
            ),
          ),
        );
      }
    }
  }

  Future<void> manage({
    Json? source,
    bool copy = false,
    bool load = false,
    Json? draft,
  }) async {
    final Json? d = load
        ? await readPackage()
        : await Navigator.push<Json>(
            context,
            MaterialPageRoute(
              builder: (_) => Editor(source: source, copy: copy, draft: draft),
            ),
          );
    if (d == null || !mounted) return;
    if (!copy && source != null && draft == null) {
      final max = (await db.rows(
        'SELECT max(version) AS top FROM versions WHERE scale_id=?',
        [source['scale_id']],
      )).single['top'];
      d['version'] = max + 1;
    }
    if (!mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${titleOf(d)} · v${d["version"]}'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('来源 · ${d["metadata"]["source"]}'),
              Text('许可声明 · ${d["license"]}'),
              Text(
                '规则 · ${rules[d["scoring_rules"]]}，${policies[d["missing_value_policy"]]}',
              ),
              const Text('仅限虚拟数据。未固定活动版本时使用最高版。已提交报告保持不变。'),
              for (final Json q in d['items'])
                ListTile(
                  title: Text(prompt(q)),
                  subtitle: Text(
                    "${q['dimension']} ${q['reverse'] == true ? '反向' : ''} ${q['when'] == null ? '' : '条件显示'}\n${explain(d, q)}",
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认发布'),
          ),
        ],
      ),
    );
    if (confirm != true) {
      if (!load && mounted) return manage(source: source, copy: copy, draft: d);
      return;
    }
    final added = await db.publish(d);
    if (added &&
        !load &&
        !copy &&
        source != null &&
        registry.prefs.containsKey("net.inst.${d['scale_id']}")) {
      await db.activate(d['scale_id'], versionId(d));
    }
    group = "全部";
    disease = null;
    query = "";
    scale = await db.active(d['scale_id']);
    await reload();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added ? '量表已保存，当前 v${scale!["version"]}' : '相同内容已存在，未重复导入',
          ),
        ),
      );
    }
  }

  Future<void> exportScale(Json d) async {
    final saved = await writeFile(
      '${d["scale_id"]}-v${d["version"]}.scale.json',
      packageText(d),
    );
    if (saved && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已导出量表定义，不含评估数据')));
    }
  }

  Future<void> choose(Json person, {String? same}) async {
    final scales = available;
    check(scales.isNotEmpty, "请先恢复或导入量表");
    if (scales.length == 1) {
      return start(person, scales.single, same: same);
    }
    final d = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('选择量表')),
          for (final item in scales)
            ListTile(
              title: Text(titleOf(item)),
              subtitle: Text('v${item['version']}'),
              onTap: () => Navigator.pop(ctx, item),
            ),
        ],
      ),
    );
    if (d != null && mounted) await start(person, d, same: same);
  }

  @override
  void initState() {
    super.initState();
    reload();
    startRegistry();
  }

  Future<void> reload() async {
    prefs.clear();
    for (final a in await db.rows('SELECT * FROM prefs')) {
      prefs[a['k']] = a['v'];
    }
    patients = await db.rows('SELECT * FROM patients ORDER BY pid');
    selected = patients.where((p) => p['id'] == selected?['id']).firstOrNull;
    records = await db.records();
    scales = await db.catalog();
    scale = scales.firstWhere(
      (d) => d['scale_id'] == scale?['scale_id'],
      orElse: () => scales.first,
    );
    if (mounted) setState(() {});
  }

  Future<Json?> add([Json? old]) async {
    final Json info = jsonDecode(old?['info'] ?? '{}');
    const dates = ['出生日期', '起病日期', '确诊日期'];
    String pid = old?['pid'] ?? 'D-${uid().substring(0, 6)}',
        name = old?['name'] ?? '',
        error = '';
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(old == null ? '新建虚拟患者' : '编辑患者'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: pid,
                  decoration: const InputDecoration(labelText: 'PID'),
                  onChanged: (v) => pid = v.trim(),
                ),
                TextFormField(
                  initialValue: name,
                  decoration: const InputDecoration(labelText: '虚拟姓名（选填）'),
                  onChanged: (v) => update(() => name = v.trim()),
                ),
                ExpansionTile(
                  title: const Text('补充资料（可选）'),
                  children: [
                    for (final k in [
                      '性别',
                      '主要诊断',
                      '其他诊断',
                      ...dates,
                      '标签',
                      '研究项目',
                      '备注',
                    ])
                      TextFormField(
                        initialValue: info[k] ?? '',
                        decoration: InputDecoration(
                          labelText: k,
                          hintText: dates.contains(k)
                              ? 'YYYY / YYYY-MM / YYYY-MM-DD'
                              : ['标签', '研究项目'].contains(k)
                              ? '多项用逗号分隔'
                              : null,
                        ),
                        onChanged: (v) {
                          if (v.trim().isEmpty) {
                            info.remove(k);
                          } else {
                            info[k] = v.trim();
                          }
                        },
                      ),
                  ],
                ),
                if (name.isNotEmpty &&
                    patients.any(
                      (p) => p['id'] != old?['id'] && p['name'] == name,
                    ))
                  const Text('已有同名患者，请核对 PID'),
                if (error.isNotEmpty) Text(error),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                if (dates.any((k) => !dateOK(info[k] ?? ''))) {
                  update(() => error = '请检查日期，例如 2024、2024-01、2024-01-02');
                  return;
                }
                if (pid.isEmpty ||
                    patients.any(
                      (p) =>
                          p['id'] != old?['id'] &&
                          p['pid'].toString().toLowerCase() ==
                              pid.toLowerCase(),
                    )) {
                  update(() => error = 'PID 为空或已存在');
                  return;
                }
                try {
                  if (old == null) {
                    await db.patient(pid, name, info);
                    archivedOnly = false;
                  } else {
                    await db.customStatement(
                      'UPDATE patients SET pid=?,name=?,info=? WHERE id=?',
                      [pid, name, jsonEncode(info), old['id']],
                    );
                  }
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (_) {
                  if (ctx.mounted) update(() => error = '未保存，请检查编号和存储空间');
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (yes == true) {
      query = '';
      await reload();
      return patients.firstWhere((p) => p['pid'] == pid);
    }
    return null;
  }

  Future<void> open(String id) async {
    surveyOpen = true;
    try {
      await context.push('/record/$id');
    } finally {
      surveyOpen = false;
    }
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final current = records
        .where((a) => a['visit'] == currentVisit)
        .firstOrNull;
    final matches = patients
        .where(
          (p) =>
              (p['archived'] == 1) == archivedOnly &&
              (jsonDecode(p['info'])[filterBy] ?? '')
                  .toString()
                  .toLowerCase()
                  .contains(filter.toLowerCase()),
        )
        .where((p) => person(p).toLowerCase().contains(query.toLowerCase()))
        .toList();
    String latest(Json p) =>
        records
            .where((r) => r['patient'] == p['id'] && validRecord(r))
            .firstOrNull?['assessed_at'] ??
        '';
    if (sort != 'PID') {
      String key(Json p) => sort == '建档时间' ? p['created'] ?? '' : latest(p);
      matches.sort((a, b) => key(b).compareTo(key(a)));
    }
    final found = records
        .where((p) => person(p).toLowerCase().contains(query.toLowerCase()))
        .toList();
    final drafts = records.where((r) => r['submitted'] == null).length;
    final list = ListView(
      key: PageStorageKey('tab$tab'),
      padding: const EdgeInsets.all(16),
      children: [
        if (tab == 0) ...[
          Summary(
            '患者档案',
            '${patients.length} 位患者    ·    ${records.where(validRecord).length} 次有效评估    ·    $drafts 份草稿',
            icon: Icons.folder_shared_outlined,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.onPrimary,
                foregroundColor: Theme.of(context).colorScheme.primary,
              ),
              onPressed: () => add(),
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: const Text('新建虚拟患者'),
            ),
          ),
        ],
        if (tab == 1 && scale != null) library(),
        if (tab == 0) ...[
          Wrap(
            spacing: 8,
            children: [
              FilterChip(
                label: const Text('已归档'),
                selected: archivedOnly,
                onSelected: (v) => setState(() => archivedOnly = v),
              ),
              DropdownButton<String>(
                value: sort,
                items: [
                  for (final k in ['PID', '最近评估', '建档时间'])
                    DropdownMenuItem(value: k, child: Text(k)),
                ],
                onChanged: (v) => setState(() => sort = v!),
              ),
            ],
          ),
          ExpansionTile(
            title: const Text('筛选疾病、标签或项目'),
            initiallyExpanded: filter.isNotEmpty,
            children: [
              DropdownButton<String>(
                value: filterBy,
                items: [
                  for (final k in ['主要诊断', '其他诊断', '标签', '研究项目'])
                    DropdownMenuItem(value: k, child: Text(k)),
                ],
                onChanged: (v) => setState(() => filterBy = v!),
              ),
              TextFormField(
                initialValue: filter,
                decoration: const InputDecoration(hintText: '输入关键词，清空取消筛选'),
                onChanged: (v) => setState(() => filter = v.trim()),
              ),
            ],
          ),
        ],
        if (tab == 2 &&
            found.any(
              (r) => r['status'] == 'replaced' || r['status'] == 'void',
            ))
          TextButton(
            onPressed: () => guard(() async {
              final yes = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('导出完整修订历史？'),
                  content: const Text('明文 JSON 含 PID、姓名、备注、原因与原记录，仅限虚拟资料。'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('取消'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('确认导出'),
                    ),
                  ],
                ),
              );
              if (yes == true) {
                await writeFile('history.json', jsonEncode(found));
              }
            }),
            child: const Text('导出完整修订历史'),
          ),
        if (tab == 2)
          TextButton.icon(
            onPressed: found.any(validRecord)
                ? () => guard(() => exportData(context, found))
                : null,
            icon: const Icon(Icons.download),
            label: const Text('导出筛选记录'),
          ),
        if (tab == 2)
          Summary(
            '评估概览',
            '${records.where(validRecord).length} 份有效    ·    $drafts 份草稿',
            icon: Icons.fact_check_outlined,
          ),
        const SizedBox(height: 12),
        if (tab != 1 && (tab == 2 ? records.isNotEmpty : patients.isNotEmpty))
          TextFormField(
            key: ValueKey("$tab-$archivedOnly"),
            initialValue: query,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: '搜索 PID 或姓名',
            ),
            onChanged: (s) => setState(() => query = s.trim()),
          ),
        const SizedBox(height: 12),
        if (tab == 0) ...[
          if (patients.isEmpty)
            const Empty(
              '还没有患者档案',
              '在患者页新建虚拟档案后，即可开始评估。',
              Icons.folder_open_rounded,
            )
          else if (matches.isEmpty)
            const Empty('没有匹配的患者', '请检查 PID 或姓名。', Icons.search_off)
          else if (tab == 0)
            Section('全部患者', count: '${matches.length} 人'),
          for (final p in matches)
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 5,
                  horizontal: 16,
                ),
                leading: const Mark(Icons.person_outline_rounded),
                title: Text(person(p)),
                subtitle: Text(
                  records.any(
                        (r) =>
                            r['patient'] == p['id'] && r['submitted'] == null,
                      )
                      ? '有未完成的草稿'
                      : '${records.where((r) => r['patient'] == p['id'] && validRecord(r)).length} 次评估',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  setState(() {
                    currentVisit = null;
                    selected = p;
                  });
                },
              ),
            ),
        ] else if (tab == 2) ...[
          if (records.isEmpty)
            const Empty(
              '暂无评估记录',
              '开始评估后，草稿和报告会保存在这里。',
              Icons.assignment_outlined,
            )
          else if (found.isEmpty)
            const Empty('没有匹配的记录', '请检查 PID 或姓名。', Icons.search_off)
          else
            Section('最近评估', count: '${found.length} 条'),
          for (final r in found) record(r),
        ],
      ],
    );
    return PopScope(
      canPop: selected == null,
      onPopInvokedWithResult: (did, _) {
        if (!did) setState(() => selected = null);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Icon(
              Icons.monitor_heart_outlined,
              color: Theme.of(context).colorScheme.primary,
              size: 29,
            ),
          ),
          titleSpacing: 6,
          title: Text(['患者', '量表库', '评估记录'][tab]),
          actions: [
            if (tab == 1)
              TextButton.icon(
                label: const Text('量表中心'),
                icon: Badge(
                  isLabelVisible: registry.prefs['net.news'] == '1',
                  child: const Icon(Icons.cloud_download_outlined),
                ),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => CenterPage(registry)),
                  );
                  await reload();
                },
              ),
            IconButton(
              onPressed: () async {
                await context.push('/settings');
                currentVisit = null;
                disease = null;
                await reload();
              },
              icon: const Icon(Icons.settings_outlined),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              const DemoNotice(),
              if (tab != 2 &&
                  current != null &&
                  patients.any(
                    (p) => p['id'] == current['patient'] && p['archived'] == 0,
                  ))
                ListTile(
                  title: Text(
                    "${current['pid']} · ${current['kind']} ${current['encounter_date']}",
                  ),
                  subtitle: const Text('本次就诊加测'),
                  leading: const Icon(Icons.add_circle_outline),
                  onTap: () => guard(
                    () => choose(
                      patients.firstWhere((p) => p['id'] == current['patient']),
                      same: currentVisit,
                    ),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => currentVisit = null),
                  ),
                ),
              Expanded(
                child: wide && tab == 0
                    ? Row(
                        children: [
                          Expanded(child: list),
                          const VerticalDivider(),
                          Expanded(
                            child: selected == null
                                ? const Center(child: Text('选择患者查看就诊'))
                                : detail(selected!),
                          ),
                        ],
                      )
                    : selected == null
                    ? list
                    : detail(selected!),
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() {
            if (tab != i) {
              currentVisit = null;
            }
            tab = i;
            selected = null;
          }),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.people_outline),
              label: '患者',
            ),
            NavigationDestination(
              icon: Icon(Icons.library_books_outlined),
              label: '量表',
            ),
            NavigationDestination(icon: Icon(Icons.history), label: '评估记录'),
          ],
        ),
      ),
    );
  }
}
