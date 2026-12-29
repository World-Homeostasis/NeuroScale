// 离线展示定义自带的来源，复制引用不需要请求远端。
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'definition.dart';

Future<void> showReferences(BuildContext context, Json d) {
  final refs = List<String>.from(d['references']);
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
          ],
        ),
      );
    },
  );
}
