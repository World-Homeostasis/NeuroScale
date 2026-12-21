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

late Store db;
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  db = openStore(File('${dir.path}/neuroscale.db'));
  await db.publish(
    jsonDecode(await rootBundle.loadString('assets/demo.scale.json')),
  );
  await launch();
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
      appBar: AppBar(title: const Text('设置 · 外观')),
      body: ListView(
        children: [
          const ListTile(title: Text('主题色')),
          for (final c in colors.entries)
            choice(
              'color',
              c.key,
              c.value.$1,
              (colors.containsKey(p['color']) ? p['color'] : 'blue') == c.key,
            ),
          const Divider(),
          for (final m in {
            'system': '跟随系统',
            'light': '浅色',
            'dark': '深色',
          }.entries)
            choice('mode', m.key, m.value, (p['mode'] ?? 'system') == m.key),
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
  int tab = 0;
  Json? selected;
  String query = '';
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
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${titleOf(d)} · v${d["version"]}'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(versionId(d)),
              Text('来源 · ${d["metadata"]["source"]}'),
              Text('许可声明 · ${d["license"]}'),
              Text(
                '规则 · ${rules[d["scoring_rules"]]}，${policies[d["missing_value_policy"]]}',
              ),
              const Text('仅限虚拟数据。每个量表以最高版本为当前版。已提交报告保持不变。'),
              for (final Json q in d['items'])
                ListTile(
                  title: Text(q['title']),
                  subtitle: Text(
                    "${q['dimension']} ${q['reverse'] == true ? '反向' : ''} ${q['when'] ?? ''}\n${choices(d, q).map((o) => '${o["label"]} (${o["score"]})').join(' / ')}",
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

  Future<void> choose(Json person) async {
    if (scales.length == 1) {
      return start(person, scales.single);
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
              subtitle: Text(versionId(item)),
              onTap: () => Navigator.pop(ctx, item),
            ),
        ],
      ),
    );
    if (d != null && mounted) await start(person, d);
  }

  Widget library() {
    final current = scale!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: () => guard(() => manage()),
              icon: const Icon(Icons.add),
              label: const Text('创建量表'),
            ),
            TextButton.icon(
              onPressed: () => guard(() => manage(load: true)),
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('导入量表'),
            ),
          ],
        ),
        DropdownButton<String>(
          value: current['scale_id'],
          isExpanded: true,
          items: [
            for (final d in scales)
              DropdownMenuItem(
                value: d['scale_id'],
                child: Text(
                  '${titleOf(d)} · ${d["scale_id"]}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(
            () => scale = scales.firstWhere((d) => d['scale_id'] == v),
          ),
        ),
        Summary(
          '${titleOf(current)}  v${current["version"]}',
          '${current["items"].length} 题 · ${rules[current["scoring_rules"]]} · ${current["language"]}',
        ),
        Wrap(
          spacing: 6,
          children: [
            TextButton(
              onPressed: () => guard(() => manage(source: current)),
              child: const Text('编辑新版'),
            ),
            TextButton(
              onPressed: () => guard(() => manage(source: current, copy: true)),
              child: const Text('复制'),
            ),
            TextButton(
              onPressed: () => guard(() => exportScale(current)),
              child: const Text('导出量表'),
            ),
          ],
        ),
        const Section('选择评估对象'),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    patients = await db.rows('SELECT * FROM patients ORDER BY pid');
    records = await db.records();
    scales = await db.catalog();
    scale = scales.firstWhere(
      (d) => d['scale_id'] == scale?['scale_id'],
      orElse: () => scales.first,
    );
    if (mounted) setState(() {});
  }

  Future<void> add() async {
    String pid = 'D-${uid().substring(0, 6)}', name = '', error = '';
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('新建虚拟患者'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: pid,
                  decoration: const InputDecoration(labelText: 'PID'),
                  onChanged: (v) => pid = v.trim(),
                ),
                TextField(
                  decoration: const InputDecoration(labelText: '虚拟姓名（选填）'),
                  onChanged: (v) => update(() => name = v.trim()),
                ),
                if (name.isNotEmpty && patients.any((p) => p['name'] == name))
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
                if (pid.isEmpty ||
                    patients.any(
                      (p) =>
                          p['pid'].toString().toLowerCase() ==
                          pid.toLowerCase(),
                    )) {
                  update(() => error = 'PID 为空或已存在');
                  return;
                }
                try {
                  await db.patient(pid, name);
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
    }
  }

  Future<void> open(String id) async {
    await context.push('/record/$id');
    await reload();
  }

  Future<void> start(Json p, Json chosen) async {
    final visits = await db.rows(
      'SELECT * FROM encounters WHERE patient=? ORDER BY rowid DESC',
      [p['id']],
    );
    if (!mounted) return;
    final option = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text('核对患者 · ${person(p)}'),
            subtitle: Text(
              "${titleOf(chosen)} v${chosen['version']} · 演示用，禁止临床使用",
            ),
          ),
          for (final kind in ['初诊', '随访'])
            ListTile(
              leading: const Icon(Icons.add),
              title: Text('新建$kind'),
              onTap: () => Navigator.pop(ctx, {'kind': kind}),
            ),
          for (final v in visits)
            ListTile(
              title: Text("沿用${v['kind']} · ${stamp(v['started'])}"),
              onTap: () => Navigator.pop(ctx, v),
            ),
        ],
      ),
    );
    if (option == null) return;
    final id = await db.start(
      p['id'],
      option['kind'],
      visit: option['id'],
      scaleId: chosen['scale_id'],
      expected: chosen['version'],
    );
    if (mounted) await open(id);
  }

  Widget record(Json r) {
    final body = jsonDecode(r['body']);
    final result = body['result'];
    return Card(
      child: ListTile(
        leading: Mark(
          result == null ? Icons.edit_note_rounded : Icons.task_alt_rounded,
        ),
        onTap: () => open(r['id']),
        title: Text("${person(r)} · ${r['kind']}"),
        subtitle: Text(
          "${titleOf(body['scale'])} · ${stamp(r['started'])}  v${r['version']}\n${result == null ? '草稿 · 继续评估' : '已提交 · ${result['total'] == null ? '无总分' : '总分 ${result['total']}'}'}",
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    );
  }

  Widget detail(Json p) {
    final history = records.where((r) => r['patient'] == p['id']);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => setState(() => selected = null),
              icon: const Icon(Icons.arrow_back),
            ),
            const Text(
              '患者详情',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        Summary(
          person(p),
          '${history.map((r) => r["visit"]).toSet().length} 次就诊',
          icon: Icons.person_outline_rounded,
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () => guard(() => choose(p)),
          icon: const Icon(Icons.add),
          label: Text(
            scales.length == 1 ? '评估 · ${titleOf(scales.single)}' : '选择量表并评估',
          ),
        ),
        if (history.isEmpty)
          const Empty(
            '还没有就诊记录',
            '开始一次评估，建立初诊或随访记录。',
            Icons.calendar_today_outlined,
          ),
        for (final id in history.map((r) => r['visit']).toSet()) ...[
          Section(
            "就诊 · ${stamp(history.lastWhere((r) => r['visit'] == id)['started'])}",
          ),
          for (final r in history.where((r) => r['visit'] == id)) record(r),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final matches = patients
        .where((p) => person(p).toLowerCase().contains(query.toLowerCase()))
        .toList();
    final found = records
        .where((p) => person(p).toLowerCase().contains(query.toLowerCase()))
        .toList();
    final drafts = records.where((r) => r['submitted'] == null).length;
    final list = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (tab == 0) ...[
          Summary(
            '患者档案',
            '${patients.length} 位患者    ·    ${records.length} 次评估    ·    $drafts 份草稿',
            icon: Icons.folder_shared_outlined,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.onPrimary,
                foregroundColor: Theme.of(context).colorScheme.primary,
              ),
              onPressed: add,
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: const Text('新建虚拟患者'),
            ),
          ),
        ],
        if (tab == 1 && scale != null) library(),
        if (tab == 2)
          TextButton.icon(
            onPressed: found.any((r) => r['submitted'] != null)
                ? () => guard(() => exportData(context, found))
                : null,
            icon: const Icon(Icons.download),
            label: const Text('导出筛选记录'),
          ),
        if (tab == 2)
          Summary(
            '评估概览',
            '${records.length - drafts} 份已提交    ·    $drafts 份草稿',
            icon: Icons.fact_check_outlined,
          ),
        const SizedBox(height: 12),
        if (tab == 2 ? records.isNotEmpty : patients.isNotEmpty)
          TextFormField(
            key: ValueKey(tab),
            initialValue: query,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: '搜索 PID 或姓名',
            ),
            onChanged: (s) => setState(() => query = s.trim()),
          ),
        const SizedBox(height: 12),
        if (tab != 2) ...[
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
                      : '${records.where((r) => r['patient'] == p['id']).length} 次评估',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  if (tab == 1) {
                    guard(() => start(p, scale!));
                  } else {
                    setState(() => selected = p);
                  }
                },
              ),
            ),
        ] else ...[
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
            IconButton(
              onPressed: () => context.push('/settings'),
              icon: const Icon(Icons.settings_outlined),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              const DemoNotice(),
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
            tab = i;
            selected = null;
            query = '';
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
