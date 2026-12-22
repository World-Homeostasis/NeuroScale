part of 'main.dart';

String diff(num? a, num? b) => a == null || b == null
    ? '—'
    : "${a > b ? '+' : ''}${num.parse((a - b).toStringAsFixed(2))}";

extension _Compare on _HomeState {
  Future<void> compare(List<Json> records) async {
    final d = bodyOf(records.first)['scale'];
    final picked = {
      for (final a in records.skip(records.length > 2 ? records.length - 2 : 0))
        a['id'],
    };
    String? dim;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (c) => StatefulBuilder(
          builder: (c, update) {
            final values = <num?>[
              for (final r in records)
                dim == null
                    ? bodyOf(r)['result']['total']
                    : bodyOf(r)['result']['dimensions'][dim],
            ];
            final selected = records
                .where((r) => picked.contains(r['id']))
                .toList();
            final actual = values.whereType<num>().toList()..sort();
            final min = actual.firstOrNull ?? 0, max = actual.lastOrNull ?? 0;
            double y(num n) =>
                max == min ? 75 : 135 - 120 * (n - min) / (max - min);
            final points = [
              for (final (i, x) in values.indexed)
                x == null ? null : Offset(50 + 100.0 * i, y(x)),
            ];
            final width = 100.0 * records.length;
            final color = Theme.of(c).colorScheme.primary;
            return Scaffold(
              appBar: AppBar(
                title: Text(
                  "${records.first['pid']} · ${titleOf(d)} v${d['version']}",
                ),
              ),
              body: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const DemoNotice(),
                    Text("评分方向 · ${d['metadata']['direction']}"),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final k in <String?>[
                          null,
                          ...List<String>.from(d['dimensions']),
                        ])
                          ChoiceChip(
                            label: Text(k ?? '总分'),
                            selected: k == dim,
                            onSelected: (_) => update(() => dim = k),
                          ),
                      ],
                    ),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          "最近 ${values.last ?? '—'}　较首次 ${diff(values.last, values.first)}　较上次 ${diff(values.last, values.length < 2 ? null : values[values.length - 2])}",
                        ),
                      ),
                    ),
                    const Text('按实际评估先后排列 · 点按分值查看报告'),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: width,
                        height: 250,
                        child: Stack(
                          children: [
                            Positioned(
                              top: 32,
                              left: 0,
                              child: CustomPaint(
                                size: Size(width, 150),
                                painter: _Line(points, color),
                              ),
                            ),
                            for (final (i, p) in points.indexed) ...[
                              Positioned(
                                left: 100.0 * i,
                                top: p?.dy ?? 75,
                                width: 100,
                                child: TextButton(
                                  onPressed: () => Navigator.push<void>(
                                    c,
                                    MaterialPageRoute(
                                      builder: (_) => Survey(
                                        db,
                                        records[i]['id'],
                                        batch: true,
                                      ),
                                    ),
                                  ),
                                  child: Text('${values[i] ?? '—'}'),
                                ),
                              ),
                              Positioned(
                                left: 100.0 * i,
                                top: 190,
                                width: 100,
                                child: Text(
                                  "${dateText(records[i]['assessed_at']).substring(0, 10)}\n${bodyOf(records[i])['node'] ?? ''}",
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const Section('勾选两次或更多记录，按条目编号对齐'),
                    for (final (i, r) in records.indexed)
                      CheckboxListTile(
                        title: Text(
                          "${dateText(r['assessed_at'])} · ${bodyOf(r)['node'] ?? ''}",
                        ),
                        subtitle: Text("${r['kind']} · ${values[i] ?? '—'}"),
                        value: picked.contains(r['id']),
                        onChanged: (v) => update(() {
                          if (v == true) {
                            picked.add(r['id']);
                          } else {
                            picked.remove(r['id']);
                          }
                        }),
                      ),
                    if (selected.length >= 2)
                      for (final q in d['items'])
                        Builder(
                          builder: (_) {
                            final items = [
                              for (final r in selected)
                                (bodyOf(r)['result']['items'] as List)
                                    .firstWhere(
                                      (i) => i['id'] == q['id'],
                                      orElse: () => <String, dynamic>{},
                                    ),
                            ];
                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      prompt(q),
                                      style: Theme.of(c).textTheme.titleMedium,
                                    ),
                                    for (final (i, item) in items.indexed)
                                      Text(
                                        "${dateText(selected[i]['assessed_at'])}　${item['label'] ?? item['reason'] ?? '—'}\n计分 ${item['score'] ?? '—'}　变化 ${i == 0 ? '—' : diff(item['score'], items[i - 1]['score'])}　${item['note'] ?? ''}",
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Line extends CustomPainter {
  final List<Offset?> points;
  final Color color;
  _Line(this.points, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..strokeWidth = 2
      ..color = color.withValues(alpha: .14);
    for (final y in [15.0, 75.0, 135.0]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
    p.color = color;
    Offset? last;
    for (final v in points) {
      if (v != null) {
        if (last != null) canvas.drawLine(last, v, p);
        canvas.drawCircle(v, 4, p);
      }
      last = v;
    }
  }

  @override
  bool shouldRepaint(_Line old) => true;
}
