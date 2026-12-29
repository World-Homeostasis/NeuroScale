// 首页按展示分类归组，保留原定义字段和同组内的传入顺序。
import 'definition.dart';

String shelfOf(Json d) => d['disease_category'] as String;
Map<String, List<Json>> shelves(Iterable<Json> scales) {
  final groups = <String, List<Json>>{};
  for (final scale in scales) {
    (groups[shelfOf(scale)] ??= []).add(scale);
  }
  return groups;
}

// 归一化只用于搜索比较，不能回写标题、量表 ID 或导出变量。
String _normalize(String input) => input
    .toLowerCase()
    .replaceAll('₂', '2')
    .replaceAll('²', '2')
    .replaceAll(RegExp(r'[\s_&–—-]'), '');
bool matchesScale(Json scale, String text) {
  return _normalize(
    '${titleOf(scale)} ${scale["metadata"]["abbreviation"] ?? ""} ${scale["disease_category"]} ${(scale['aliases'] ?? []).join(' ')}',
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
        (group != '自定义' || !prefs.containsKey('net.origin.${versionId(d)}')) &&
        matchesScale(d, query);
  }).toList();
  if (group != '最近使用') {
    final originalPositions = {
      for (final (n, d) in scales.indexed) d['scale_id']: n,
    };
    matchingScales.sort((a, b) {
      int priority(Json d) => prefs['star.${d['scale_id']}'] == '1' ? 0 : 1;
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
