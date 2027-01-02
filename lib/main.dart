// 入口先展示设备解锁页。数据库、偏好和路由由本库与各 part 共享。
import 'catalog.dart';
import 'calc/screens.dart';
import 'drugs/screens.dart' show DrugHome, drugSettings;
import 'registry.dart';
import 'update.dart';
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

import 'references.dart';
import 'store.dart';
import 'session.dart';
import 'survey.dart';
import 'components.dart';
import 'theme.dart';

import 'package:drift/native.dart';

import 'app_lock.dart';

part 'lock.dart';
part 'library_entry.dart';
part 'starter.dart';
part 'workflow.dart';
part 'rounds.dart';
part 'compare.dart';

AppLock? deviceLock;
Directory? appDir;
bool surveyOpen = false;
late Store db;
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildNeuroTheme('blue', Brightness.light),
      darkTheme: buildNeuroTheme('blue', Brightness.dark),
      themeMode: ThemeMode.system,
      home: PasswordGate(dir),
    ),
  );
}

final prefs = <String, String>{};
// Stable keys keep a saved startup choice independent of translated labels.
const homeTabs = [
  ('patients', '患者'),
  ('scales', '量表库'),
  ('records', '评估记录'),
  ('drugs', '药物速查'),
  ('calc', '临床计算'),
];
int startupTab(String? key) {
  final index = homeTabs.indexWhere((item) => item.$1 == key);
  return index < 0 ? homeTabs.indexWhere((item) => item.$1 == 'calc') : index;
}

// 冷启动完成开库后才读取外观，避免路由在 db 初始化前访问记录。
Future<void> launch() async {
  for (final row in await db.rows('SELECT * FROM prefs')) {
    prefs[row['k']] = row['v'];
  }
  runApp(const ProviderScope(child: App()));
}

const colors = brandColors;
final appearance = Provider((ref) => Map.of(prefs));
final router = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (_, state) => const Home()),
    GoRoute(
      path: '/record/:id',
      builder: (_, state) => Survey(
        db,
        state.pathParameters['id']!,
        advanced: prefs['ui.advanced'] == '1',
      ),
    ),
    GoRoute(path: '/settings', builder: (_, state) => const Settings()),
  ],
);

class App extends ConsumerWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(appearance);
    final colorKey = p['color'];
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      builder: (_, child) =>
          appDir == null ? child! : PasswordGate(appDir!, content: child),
      locale: const Locale('zh', 'CN'),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('zh', 'CN')],
      theme: buildNeuroTheme(colorKey, Brightness.light),
      darkTheme: buildNeuroTheme(colorKey, Brightness.dark),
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
    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
    final activeColor = colors.containsKey(p['color']) ? p['color']! : 'blue';
    final activeMode = p['mode'] ?? 'system';
    Future<void> setPref(String k, String value) async {
      await db.pref(k, value);
      prefs[k] = value;
      ref.invalidate(appearance);
    }

    Widget choice(String k, String value, String label, bool selected) =>
        ListTile(
          leading: k == 'color'
              ? Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(colors[value]!.$2),
                    border: Border.all(
                      color: selected ? cs.onSurface : Colors.transparent,
                      width: 2,
                    ),
                  ),
                )
              : Icon(
                  value == 'system'
                      ? Icons.brightness_auto_outlined
                      : value == 'light'
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                  size: 20,
                  color: selected ? cs.primary : cs.onSurfaceVariant,
                ),
          title: Text(label),
          selected: selected,
          trailing: selected
              ? Icon(Icons.check_circle_rounded, color: cs.primary, size: 20)
              : null,
          onTap: () => setPref(k, value),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: pal.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: pal.border),
            ),
            child: Row(
              children: [
                const BrandMark(size: 46),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'NeuroScale',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '离线量表 · 本机加密',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                MetaPill(
                  'v$appVersion',
                  fg: cs.primary,
                  bg: cs.primary.withValues(alpha: .10),
                  bordered: true,
                ),
              ],
            ),
          ),
          if (appDir != null && !surveyOpen) const UpdateTile(),
          SurfaceGroup(
            children: [
              ListTile(
                leading: const Icon(Icons.home_outlined),
                title: const Text('启动首页'),
                subtitle: const Text('下次启动生效'),
                trailing: DropdownButton<String>(
                  value: homeTabs[startupTab(p['ui.home'])].$1,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final (key, label) in homeTabs)
                      DropdownMenuItem(value: key, child: Text(label)),
                  ],
                  onChanged: (key) async {
                    if (key != null) await setPref('ui.home', key);
                  },
                ),
              ),
              ListTile(
                title: const Text('药物与 AI 设置'),
                onTap: () => drugSettings(context, db),
              ),
              SwitchListTile(
                title: const Text('高级功能'),
                subtitle: const Text('量表管理、组合、筛选和文献'),
                value: p['ui.advanced'] == '1',
                onChanged: (v) => setPref('ui.advanced', v ? '1' : '0'),
              ),
              if (deviceLock != null && !surveyOpen) ...[
                SwitchListTile(
                  title: const Text('开屏锁'),
                  subtitle: const Text('启动或离开应用 1 分钟后验证'),
                  value: deviceLock!.enabled,
                  onChanged: (v) async {
                    await editPassword(context, disable: !v);
                    if (context.mounted) ref.invalidate(appearance);
                  },
                ),
                if (deviceLock!.enabled) ...[
                  SwitchListTile(
                    title: const Text('指纹 / 生物识别解锁'),
                    value: deviceLock!.biometric,
                    onChanged: (v) async {
                      await editPassword(context, biometric: v);
                      if (context.mounted) ref.invalidate(appearance);
                    },
                  ),
                  ListTile(
                    title: const Text('修改密码'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => editPassword(context),
                  ),
                ],
              ],
            ],
          ),
          SurfaceGroup(
            children: [
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  title: const Text(
                    '外观',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                  subtitle: Text(
                    '${colors[activeColor]!.$1} · ${{'system': '跟随系统', 'light': '浅色', 'dark': '深色'}[activeMode] ?? '跟随系统'}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  leading: const Mark(Icons.palette_outlined, size: 36),
                  children: [
                    Divider(height: 1, color: pal.border),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '主题色',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    for (final c in colors.entries)
                      choice('color', c.key, c.value.$1, activeColor == c.key),
                    Divider(height: 1, color: pal.border),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '深浅模式',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    for (final m in {
                      'system': '跟随系统',
                      'light': '浅色',
                      'dark': '深色',
                    }.entries)
                      choice('mode', m.key, m.value, activeMode == m.key),
                  ],
                ),
              ),
            ],
          ),
          SurfaceGroup(
            children: [
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  title: const Text(
                    '高级设置',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                  subtitle: Text(
                    '视图偏好、加密备份与开源许可',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  leading: const Mark(Icons.tune_rounded, size: 36),
                  children: [
                    Divider(height: 1, color: pal.border),
                    SwitchListTile(
                      title: const Text('新评估默认逐题显示'),
                      subtitle: const Text('关闭时整表显示，已有草稿保持原样'),
                      value: p['view.single'] == '1',
                      onChanged: (v) => setPref('view.single', v ? '1' : '0'),
                    ),
                    if (!GoRouter.of(context)
                            .routerDelegate
                            .currentConfiguration
                            .uri
                            .path
                            .contains('record') &&
                        !surveyOpen) ...[
                      Divider(height: 1, color: pal.border),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Section('完整备份 · 独立备份密码'),
                      ),
                      ListTile(
                        leading: const Icon(Icons.backup_outlined),
                        title: const Text('创建加密备份'),
                        subtitle: const Text('导出 .nsb 加密文件，独立 12 位口令'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => backup(context, ref, false),
                      ),
                      ListTile(
                        leading: const Icon(Icons.restore_outlined),
                        title: const Text('恢复加密备份'),
                        subtitle: const Text('校验通过后覆盖本机全部数据'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => backup(context, ref, true),
                      ),
                    ],
                    Divider(height: 1, color: pal.border),
                    ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: const Text('开源许可'),
                      trailing: const Icon(Icons.chevron_right_rounded),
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
  // 这里只读缓存。即使旧库留有定时同步偏好，也由用户主动刷新。
  Future<void> startRegistry() async {
    try {
      await registry.load();
      if (mounted) setState(() {});
    } catch (_) {}
  }

  bool get advanced => prefs['ui.advanced'] == '1';
  int tab = startupTab(prefs['ui.home']);
  int drugRevision = 0;
  Json? selected;
  final queries = ['', '', '', '', ''];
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
  bool catalogReady = false;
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
        ? await importSelected()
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
              const Text('未固定活动版本时使用最高版。已提交报告保持不变。'),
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
    d = registry.portable(d);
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
    scale =
        scales.where((d) => d['scale_id'] == scale?['scale_id']).firstOrNull ??
        scales.firstOrNull;
    catalogReady = true;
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
          title: Text(old == null ? '新建患者' : '编辑患者'),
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
                  decoration: const InputDecoration(labelText: '姓名（选填）'),
                  onChanged: (v) => update(() => name = v.trim()),
                ),
                ExpansionTile(
                  title: const Text('补充资料（可选）'),
                  children: [
                    for (final k in patientFields)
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
      final edit = await context.push<bool>('/record/$id');
      if (edit == true && mounted) {
        await reload();
        if (!mounted) return;
        final r = records
            .where((r) => r['id'] == id && validRecord(r))
            .firstOrNull;
        if (r != null) await guard(() => correction(r, false));
      }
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
    final pal = NeuroPalette.of(context);
    final cs = Theme.of(context).colorScheme;
    final list = ListView(
      key: PageStorageKey('tab$tab'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: [
        if (tab == 0) ...[
          Summary(
            '患者档案',
            '离线加密存储',
            icon: Icons.folder_shared_outlined,
            stats: [
              StatBox(label: '患者', value: '${patients.length}', onHero: true),
              StatBox(
                label: '有效评估',
                value: '${records.where(validRecord).length}',
                onHero: true,
              ),
              StatBox(label: '草稿', value: '$drafts', onHero: true),
            ],
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: pal.dark
                    ? cs.onPrimary.withValues(alpha: .94)
                    : Colors.white,
                foregroundColor: pal.dark
                    ? const Color(0xff0d1e33)
                    : cs.primary,
              ),
              onPressed: () => add(),
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 19),
              label: const Text('新建患者'),
            ),
          ),
        ],
        if (tab == 1 && catalogReady)
          if (scales.isEmpty || available.isEmpty && group != '已停用')
            acquisition()
          else
            library(),
        if (tab == 0) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.download_rounded),
            label: const Text('导出全部患者资料'),
            onPressed: patients.isEmpty
                ? null
                : () => guard(() => exportPatients(context, patients)),
          ),
          Row(
            children: [
              FilterChip(
                showCheckmark: false,
                avatar: Icon(
                  archivedOnly ? Icons.archive_rounded : Icons.archive_outlined,
                  size: 16,
                  color: archivedOnly ? cs.primary : cs.onSurfaceVariant,
                ),
                label: const Text('已停用'),
                selected: archivedOnly,
                onSelected: (v) => setState(() => archivedOnly = v),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: pal.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: pal.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: sort,
                    isDense: true,
                    borderRadius: BorderRadius.circular(14),
                    items: [
                      for (final k in ['PID', '最近评估', '建档时间'])
                        DropdownMenuItem(value: k, child: Text('按 $k')),
                    ],
                    onChanged: (v) => setState(() => sort = v!),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SurfaceGroup(
            margin: const EdgeInsets.only(bottom: 10),
            children: [
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  dense: true,
                  leading: Icon(
                    Icons.filter_list_rounded,
                    size: 20,
                    color: filter.isNotEmpty ? cs.primary : cs.onSurfaceVariant,
                  ),
                  title: Text(
                    filter.isEmpty ? '筛选疾病、标签或项目' : '筛选：$filterBy 包含 "$filter"',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: filter.isNotEmpty ? cs.primary : cs.onSurface,
                    ),
                  ),
                  initiallyExpanded: filter.isNotEmpty,
                  childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: pal.surfaceMuted,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: pal.border),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: filterBy,
                              isDense: true,
                              items: [
                                for (final k in ['主要诊断', '其他诊断', '标签', '研究项目'])
                                  DropdownMenuItem(value: k, child: Text(k)),
                              ],
                              onChanged: (v) => setState(() => filterBy = v!),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            initialValue: filter,
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: '输入关键词',
                            ),
                            onChanged: (v) => setState(() => filter = v.trim()),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
        if (tab == 2) ...[
          Summary(
            '评估概览',
            '历史报告保持原始版本快照',
            icon: Icons.fact_check_outlined,
            stats: [
              StatBox(
                label: '有效记录',
                value: '${records.where(validRecord).length}',
                onHero: true,
              ),
              StatBox(label: '草稿', value: '$drafts', onHero: true),
              StatBox(label: '全部', value: '${records.length}', onHero: true),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: found.any(validRecord)
                    ? () => guard(() => exportData(context, found))
                    : null,
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('导出筛选记录'),
              ),
              if (found.any(
                (r) => r['status'] == 'replaced' || r['status'] == 'void',
              ))
                OutlinedButton.icon(
                  onPressed: () => guard(() async {
                    final yes = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('导出完整修订历史？'),
                        content: const Text('明文 JSON 含 PID、姓名、备注、原因与原记录。'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('取消'),
                          ),
                          FilledButton(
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
                  icon: const Icon(Icons.history_edu_outlined, size: 18),
                  label: const Text('导出完整修订历史'),
                ),
            ],
          ),
        ],
        if (tab != 1 &&
            (tab == 2 ? records.isNotEmpty : patients.isNotEmpty)) ...[
          const SizedBox(height: 10),
          TextFormField(
            key: ValueKey("$tab-$archivedOnly"),
            initialValue: query,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded, size: 20),
              hintText: '搜索 PID 或姓名',
            ),
            onChanged: (s) => setState(() => query = s.trim()),
          ),
        ],
        if (tab == 0) ...[
          if (patients.isEmpty)
            const Empty(
              '还没有患者档案',
              '在患者页新建档案后，即可开始评估。',
              Icons.folder_open_rounded,
            )
          else if (matches.isEmpty)
            const Empty('没有匹配的患者', '请检查 PID 或姓名。', Icons.search_off_rounded)
          else if (tab == 0)
            Section(
              archivedOnly ? '已停用患者' : '在用患者',
              count: '${matches.length} 人',
            ),
          for (final p in matches) ...[
            Builder(
              builder: (_) {
                final hasDraft = records.any(
                  (r) => r['patient'] == p['id'] && r['submitted'] == null,
                );
                final validCount = records
                    .where((r) => r['patient'] == p['id'] && validRecord(r))
                    .length;
                final diag = (jsonDecode(p['info'])['主要诊断'] ?? '')
                    .toString()
                    .trim();
                final pName = p['name'].toString().trim();
                final initial = pName.isNotEmpty
                    ? pName.characters.first
                    : p['pid'].toString().characters.take(2).toString();
                return Card(
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        currentVisit = null;
                        selected = p;
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 14,
                      ),
                      child: Row(
                        children: [
                          Mark.text(
                            initial,
                            size: 44,
                            accent: p['archived'] == 1
                                ? cs.onSurfaceVariant
                                : cs.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  person(p),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: tabular,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    if (hasDraft)
                                      MetaPill(
                                        '有未完成的草稿',
                                        fg: pal.warning,
                                        bg: pal.warningBg,
                                        icon: Icons.edit_note_rounded,
                                      )
                                    else
                                      MetaPill(
                                        '$validCount 次评估',
                                        fg: validCount > 0
                                            ? pal.success
                                            : cs.onSurfaceVariant,
                                        bg: validCount > 0
                                            ? pal.successBg
                                            : pal.surfaceMuted,
                                      ),
                                    if (diag.isNotEmpty) MetaPill(diag),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ] else if (tab == 2) ...[
          if (records.isEmpty)
            const Empty(
              '暂无评估记录',
              '开始评估后，草稿和报告会保存在这里。',
              Icons.assignment_outlined,
            )
          else if (found.isEmpty)
            const Empty('没有匹配的记录', '请检查 PID 或姓名。', Icons.search_off_rounded)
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
          leadingWidth: 52,
          leading: const Padding(
            padding: EdgeInsets.only(left: 16),
            child: Center(child: BrandMark(size: 32)),
          ),
          titleSpacing: 8,
          title: Text(homeTabs[tab].$2),
          actions: [
            if (tab == 1 && available.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    backgroundColor: pal.surface,
                    foregroundColor: cs.primary,
                    side: BorderSide(color: pal.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  label: const Text('量表中心', style: TextStyle(fontSize: 13)),
                  icon: const Icon(Icons.cloud_download_outlined, size: 18),
                  onPressed: () => guard(openCenter),
                ),
              ),
            IconButton(
              onPressed: () async {
                await context.push('/settings');
                drugRevision++;
                await registry.load();
                if (!advanced) group = '全部';
                currentVisit = null;
                disease = null;
                await reload();
              },
              icon: const Icon(Icons.settings_outlined),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if ((tab == 0 || (tab == 1 && advanced)) &&
                  current != null &&
                  patients.any(
                    (p) => p['id'] == current['patient'] && p['archived'] == 0,
                  ))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
                  child: Material(
                    color: pal.infoBg,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: pal.info.withValues(alpha: .28)),
                    ),
                    child: ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 0,
                      ),
                      title: Text(
                        "${current['pid']} · ${current['kind']} ${current['encounter_date']}",
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: pal.info,
                        ),
                      ),
                      subtitle: Text(
                        '本次就诊加测',
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      leading: Icon(Icons.add_circle_outline, color: pal.info),
                      onTap: () => guard(
                        () => choose(
                          patients.firstWhere(
                            (p) => p['id'] == current['patient'],
                          ),
                          same: currentVisit,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => setState(() => currentVisit = null),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: tab == 4
                    ? const CalcHome()
                    : tab == 3
                    ? DrugHome(db, key: ValueKey(drugRevision))
                    : wide && tab == 0
                    ? Row(
                        children: [
                          Expanded(child: list),
                          VerticalDivider(width: 1, color: pal.border),
                          Expanded(
                            child: selected == null
                                ? const Empty(
                                    '选择患者查看详情',
                                    '点击左侧患者卡片以查看历史记录与趋势。',
                                    Icons.person_search_outlined,
                                  )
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
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: pal.border)),
          ),
          child: NavigationBar(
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
                icon: Icon(Icons.people_outline_rounded),
                selectedIcon: Icon(Icons.people_rounded),
                label: '患者',
              ),
              NavigationDestination(
                icon: Icon(Icons.library_books_outlined),
                selectedIcon: Icon(Icons.library_books_rounded),
                label: '量表',
              ),
              NavigationDestination(
                icon: Icon(Icons.history_rounded),
                selectedIcon: Icon(Icons.history_rounded),
                label: '评估记录',
              ),
              NavigationDestination(
                icon: Icon(Icons.medication_outlined),
                selectedIcon: Icon(Icons.medication),
                label: '药物',
              ),
              NavigationDestination(
                icon: Icon(Icons.calculate_outlined),
                selectedIcon: Icon(Icons.calculate),
                label: '计算',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
