// 首页按展示分类归组，保留原定义字段和同组内的传入顺序。
import 'definition.dart';
import 'parkinson.dart';

String shelfOf(Json d) {
  if (isParkinsonPart(d) || legacyId(d) == 'ns_hy') return '运动障碍';
  return switch (d['disease_category']) {
    '重症肌无力' || '运动神经元病' || '周围神经' => '神经肌肉',
    '脑卒中' || '卒中相关性肺炎' => '脑卒中',
    '蛛网膜下腔出血' => '蛛网膜下腔出血',
    _ => d['disease_category'] as String,
  };
}

const _order = [
  '运动障碍',
  '脑卒中',
  '意识与重症',
  '房颤风险',
  '神经肌肉',
  '肌张力与康复',
  '蛛网膜下腔出血',
  '癫痫',
  '头痛',
];
Map<String, List<Json>> shelves(Iterable<Json> scales) {
  final groups = <String, List<Json>>{};
  for (final scale in scales) {
    (groups[shelfOf(scale)] ??= []).add(scale);
  }
  return {
    for (final name in {..._order, ...groups.keys})
      if (groups.containsKey(name)) name: groups[name]!,
  };
}

// 归一化只用于搜索比较，不能回写标题、量表 ID 或导出变量。
String _normalize(String input) => input
    .toLowerCase()
    .replaceAll('₂', '2')
    .replaceAll('²', '2')
    .replaceAll(RegExp(r'[\s_&–—-]'), '');
bool matchesScale(Json scale, String text) {
  final aliases = switch (legacyId(scale)) {
    'ns_hy' => '帕金森病 Parkinson HY Hoehn Yahr',
    'ns_abcd2' => 'TIA',
    'ns_mas' => '痉挛 Ashworth',
    'ns_hb' => '面瘫 HB',
    'ns_gcs' => '意识 Glasgow 昏迷',
    'ns_ich' => 'ICH 脑出血',
    'ns_vasc' => '心房颤动',
    _ => isParkinsonPart(scale) ? '帕金森病 Parkinson' : '',
  };
  return _normalize(
    '${titleOf(scale)} ${scale["metadata"]["abbreviation"] ?? ""} ${scale["disease_category"]} ${shelfOf(scale)} $aliases ${(scale['aliases'] ?? []).join(' ')}',
  ).contains(_normalize(text));
}

// 最近使用沿用记录查询次序去重。普通列表同优先级按原目录排列，置顶区只在默认视图分出。
({
  List<Json> matchingScales,
  Map<String, List<Json>> sections,
  String? filter,
  List<Json> pinned,
  List<Json> unpinnedScales,
  Map<String, List<Json>> categories,
})
catalogView(
  List<Json> scales,
  List<Json> records,
  Map<String, String> prefs,
  String group,
  String? disease,
  String query,
) {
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
    final originalPositions = {
      for (final (n, d) in scales.indexed) d['scale_id']: n,
    };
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
          : originalPositions[a['scale_id']]!.compareTo(
              originalPositions[b['scale_id']]!,
            );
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
      ? matchingScales
            .where((d) => prefs['star.${d["scale_id"]}'] == '1')
            .toList()
      : <Json>[];
  final unpinnedScales = matchingScales
      .where((d) => !pinned.contains(d))
      .toList();
  final categories = shelves(unpinnedScales);
  return (
    matchingScales: matchingScales,
    sections: sections,
    filter: filter,
    pinned: pinned,
    unpinnedScales: unpinnedScales,
    categories: categories,
  );
}
