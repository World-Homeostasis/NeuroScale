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
  for (final d in scales) {
    (groups[shelfOf(d)] ??= []).add(d);
  }
  return {
    for (final name in {..._order, ...groups.keys})
      if (groups.containsKey(name)) name: groups[name]!,
  };
}

String _normalize(String s) => s
    .toLowerCase()
    .replaceAll('₂', '2')
    .replaceAll('²', '2')
    .replaceAll(RegExp(r'[\s_&–—-]'), '');
bool matchesScale(Json d, String text) {
  final aliases = switch (d['scale_id']) {
    'ns_hy' => '帕金森病 Parkinson HY Hoehn Yahr',
    'ns_abcd2' => 'TIA',
    'ns_mas' => '痉挛 Ashworth',
    'ns_hb' => '面瘫 HB',
    'ns_gcs' => '意识 Glasgow 昏迷',
    'ns_ich' => 'ICH 脑出血',
    'ns_vasc' => '心房颤动',
    _ => isParkinsonPart(d) ? '帕金森病 Parkinson' : '',
  };
  return _normalize(
    '${titleOf(d)} ${d["metadata"]["abbreviation"] ?? ""} ${d["disease_category"]} ${shelfOf(d)} $aliases',
  ).contains(_normalize(text));
}
