// 离线展示定义自带的来源及补充阅读，复制引用不需要请求远端。
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'definition.dart';

// Supplemental reading, kept separate from the versioned source supplied by each scale.
const _papers = <String, (String, String)>{
  'ns_mgadl': ('MG-ADL · 日常活动量表介绍（1999）', '10227640'),
  'ns_qmg': ('QMG · 与临床、电生理及实验室指标的比较研究（2012）', '22622164'),
  'ns_als': ('ALSFRS-R · 纳入呼吸功能评估的修订版（1999）', '10540002'),
  'ns_nihss': ('NIHSS · 急性脑梗死神经功能检查量表（1989）', '2749846'),
  'ns_ais_aps': ('AIS-APS · 急性缺血性卒中后肺炎风险预测（2013）', '23482598'),
  'ns_ich_aps_a': _ich,
  'ns_ich_aps_b': _ich,
};
const _ich = ('ICH-APS · 自发性脑出血后院内肺炎风险预测（2014）', '25028448');

// 七张预置的补充引文按版本限定。分部资料按独立 ID 匹配。
List<String> relatedReading(Json d) {
  final id = d['scale_id'] as String;
  final paper = _papers[id];
  if (paper != null && (d['version'] == 1 || isGuided(d))) {
    return [
      '${paper.$1}\nPMID ${paper.$2}\nhttps://pubmed.ncbi.nlm.nih.gov/${paper.$2}/',
    ];
  }
  if (RegExp(r'^mds_updrs_p[1-4]$').hasMatch(id)) {
    return [
      'MDS-UPDRS · 修订版介绍与测量学验证（2008）\nPMID 19025984\nhttps://pubmed.ncbi.nlm.nih.gov/19025984/',
    ];
  }
  if (RegExp(r'^updrs_p[1-4]$').hasMatch(id)) {
    return [
      'UPDRS · 原版量表资料（1987）\nhttps://parkinsons.va.gov/PARKINSONS/resources/UPDRS.asp',
    ];
  }
  return [];
}

Future<void> showReferences(BuildContext context, Json d) {
  final refs = List<String>.from(d['references']);
  final extra = relatedReading(d);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      Widget heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Text(
          text,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      );
      Widget citation(String raw) {
        final lastLine = raw.split('\n').last;
        final uri = Uri.tryParse(lastLine);
        final link =
            uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
        var display = raw;
        if (link && raw == lastLine) {
          try {
            display = Uri.decodeFull(raw);
          } on FormatException {
            display = raw;
          }
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: SelectableText(display),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.copy_rounded, size: 19),
              tooltip: link ? '复制链接' : '复制文献',
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: link ? lastLine : raw),
                );
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text('已复制'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                }
              },
            ),
          ],
        );
      }

      return FractionallySizedBox(
        heightFactor: .78,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 34),
          children: [
            Text('量表来源与文献', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text('${titleOf(d)} · v${d["version"]} · ${d["language"]}'),
            heading('量表包声明的来源'),
            SelectableText(
              '${d["metadata"]["source"]}\n作者：${d["author"]}\n许可：${d["license"]}',
            ),
            heading('随量表提供的参考文献'),
            if (refs.isEmpty) const Text('此版本未附参考文献。'),
            for (final ref in refs) citation(ref),
            if (extra.isNotEmpty) ...[
              heading('延伸阅读'),
              const Text('以下资料用于了解量表，不代表当前译本或评分实现已获验证。'),
              for (final ref in extra) citation(ref),
            ],
          ],
        ),
      );
    },
  );
}
