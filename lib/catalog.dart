// 首页按展示分类归组，保留原定义字段和同组内的传入顺序。
import 'definition.dart';
import 'parkinson.dart';

String shelfOf(Json d) {
  if (isParkinsonPart(d) || d['scale_id'] == 'ns_hy') return '运动障碍';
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
  final aliases = switch (scale['scale_id']) {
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
    '${titleOf(scale)} ${scale["metadata"]["abbreviation"] ?? ""} ${scale["disease_category"]} ${shelfOf(scale)} $aliases',
  ).contains(_normalize(text));
}
