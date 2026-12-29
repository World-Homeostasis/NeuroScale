// 分部专用导入检查。普通 JSON 导入及订阅另走通用校验。
import 'definition.dart';

class ParkinsonPart {
  final String series;
  final int number;
  final String title;
  final int count;
  const ParkinsonPart(this.series, this.number, this.title, this.count);
  String get id => '${series.toLowerCase().replaceAll("-", "_")}_p$number';
  String get label => '${const ["", "Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ"][number]} · $title';
  String get name => '$series $label';

  // 题数、分档和文字校验只约束文件结构，无法确认内容版本或授权。
  void verify(Json d) {
    validate(d);
    check(d['scale_id'] == id, '所选分部不匹配，应为 $id');
    check(d['items'].length == count, '本分部需要 $count 个评分项，请核对侧别与部位');
    check(
      d['scoring_rules'] == 'sum' &&
          d['missing_value_policy'] == 'require_visible',
      '请使用分部求和，缺项不得计算完整分数',
    );
    for (final Json q in d['items']) {
      check(
        kindOf(q) == 'single' && q['reverse'] != true && q['when'] == null,
        '每个评分项应独立单选',
      );
      final opts = choices(d, q);
      final labels = opts.map((o) => (o['label'] as String).trim()).toSet();
      check(
        labels.length == opts.length &&
            labels.every(
              (s) =>
                  RegExp(r'[a-zA-Z\u4e00-\u9fff]').hasMatch(s) &&
                  !RegExp(r'^\d+\s*分$').hasMatch(s),
            ),
        '${prompt(q)} 缺少各分值的文字说明',
      );
      if (number == 3) {
        check(
          opts.length == 5 &&
              opts.map((o) => o['score']).toSet().containsAll([0, 1, 2, 3, 4]),
          '运动检查每项需提供 0 至 4 分说明',
        );
      }
    }
  }
}

const parkinsonParts = [
  ParkinsonPart('MDS-UPDRS', 1, '非运动症状对日常生活的影响', 13),
  ParkinsonPart('MDS-UPDRS', 2, '运动症状对日常生活的影响', 13),
  ParkinsonPart('MDS-UPDRS', 3, '运动检查', 33),
  ParkinsonPart('MDS-UPDRS', 4, '运动并发症', 6),
  ParkinsonPart('UPDRS', 1, '精神、行为与情绪', 4),
  ParkinsonPart('UPDRS', 2, '日常生活活动', 13),
  ParkinsonPart('UPDRS', 3, '运动检查', 27),
  ParkinsonPart('UPDRS', 4, '治疗并发症', 11),
];
bool isParkinsonPart(Json d) {
  final known = legacyId(d);
  if (known != null) return parkinsonParts.any((p) => p.id == known);
  for (final p in parkinsonParts) {
    if (p.id != d['scale_id']) continue;
    try {
      p.verify(d);
      return true;
    } on FormatException {
      return false;
    }
  }
  return false;
}
