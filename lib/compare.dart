// 比较同一档案、同一版本的有效快照。按题号对齐，缺少分值时保留空缺。
part of 'main.dart';

String diff(num? a, num? b) => a == null || b == null
    ? '—'
    : "${a > b ? '+' : ''}${num.parse((a - b).toStringAsFixed(2))}";

extension _Compare on _HomeState {
  Future<void> compare(List<Json> records) async {
    final d = bodyOf(records.first)['scale'];
    // 调用方按评估时间正序传入，因此默认选择末尾两条。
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
            final pal = NeuroPalette.of(c);
            final cs = Theme.of(c).colorScheme;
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
            final minVal = actual.firstOrNull ?? 0;
            final maxVal = actual.lastOrNull ?? 0;
            double y(num n) => maxVal == minVal
                ? 88
                : 148 - 104 * (n - minVal) / (maxVal - minVal);
            final spacing = records.length <= 2 ? 128.0 : 104.0;
            final width = (spacing * records.length).clamp(
              280.0,
              double.infinity,
            );
            final startX = width / 2 - spacing * (records.length - 1) / 2;
            final points = [
              for (final (i, x) in values.indexed)
                x == null ? null : Offset(startX + spacing * i, y(x)),
            ];
            final latest = values.lastOrNull;
            final first = values.firstOrNull;
            final prev = values.length < 2 ? null : values[values.length - 2];

            return Scaffold(
              appBar: AppBar(
                title: Text(
                  "${records.first['pid']} · ${titleOf(d)} v${d['version']}",
                ),
              ),
              body: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                  children: [
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        MetaPill(
                          "评分方向 · ${d['metadata']['direction']}",
                          fg: pal.info,
                          bg: pal.infoBg,
                          icon: Icons.compare_arrows_rounded,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final k in <String?>[
                            null,
                            ...List<String>.from(d['dimensions']),
                          ]) ...[
                            ChoiceChip(
                              showCheckmark: false,
                              label: Text(k ?? '总分'),
                              selected: k == dim,
                              onSelected: (_) => update(() => dim = k),
                            ),
                            const SizedBox(width: 6),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        StatBox(
                          label: '最近',
                          value: '${latest ?? '—'}',
                          accent: cs.primary,
                        ),
                        const SizedBox(width: 8),
                        StatBox(label: '较首次', value: diff(latest, first)),
                        const SizedBox(width: 8),
                        StatBox(label: '较上次', value: diff(latest, prev)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                      decoration: BoxDecoration(
                        color: pal.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: pal.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  dim ?? '总分趋势',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                '点按分值查看报告',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: width,
                              height: 236,
                              child: Stack(
                                children: [
                                  Positioned(
                                    top: 0,
                                    left: 0,
                                    child: CustomPaint(
                                      size: Size(width, 180),
                                      painter: _Line(
                                        points,
                                        cs.primary,
                                        pal.border,
                                        pal.surface,
                                      ),
                                    ),
                                  ),
                                  for (final (i, p) in points.indexed) ...[
                                    Positioned(
                                      left:
                                          (p?.dx ?? (startX + spacing * i)) -
                                          34,
                                      bottom: 236 - (p?.dy ?? 88) + 9,
                                      height: 32,
                                      width: 68,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          onTap: () => Navigator.push<void>(
                                            c,
                                            MaterialPageRoute(
                                              builder: (_) => Survey(
                                                db,
                                                records[i]['id'],
                                                batch: true,
                                                advanced:
                                                    prefs['ui.advanced'] == '1',
                                              ),
                                            ),
                                          ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: cs.primary.withValues(
                                                alpha: pal.dark ? .22 : .10,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: cs.primary.withValues(
                                                  alpha: .26,
                                                ),
                                              ),
                                            ),
                                            child: Text(
                                              '${values[i] ?? '—'}',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w800,
                                                color: cs.primary,
                                                fontFeatures: tabular,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left:
                                          (startX + spacing * i) - spacing / 2,
                                      top: 184,
                                      width: spacing,
                                      child: Column(
                                        children: [
                                          Text(
                                            dateText(records[i]['assessed_at'])
                                                .substring(0, 10),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: cs.onSurfaceVariant,
                                              fontFeatures: tabular,
                                            ),
                                          ),
                                          if ((bodyOf(records[i])['node'] ?? '')
                                              .toString()
                                              .isNotEmpty)
                                            Text(
                                              '${bodyOf(records[i])['node']}',
                                              textAlign: TextAlign.center,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: cs.onSurfaceVariant,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Section('勾选两次或更多记录，按条目编号对齐'),
                    SurfaceGroup(
                      children: [
                        for (final (i, r) in records.indexed)
                          CheckboxListTile(
                            dense: true,
                            title: Text(
                              "${dateText(r['assessed_at'])} · ${bodyOf(r)['node'] ?? ''}",
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                fontFeatures: tabular,
                              ),
                            ),
                            subtitle: Text(
                              "${r['kind']} · 分值 ${values[i] ?? '—'}",
                              style: const TextStyle(fontFeatures: tabular),
                            ),
                            value: picked.contains(r['id']),
                            onChanged: (v) => update(() {
                              if (v == true) {
                                picked.add(r['id']);
                              } else {
                                picked.remove(r['id']);
                              }
                            }),
                          ),
                      ],
                    ),
                    if (selected.length >= 2) ...[
                      Section('逐题变化', count: '${selected.length} 次'),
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
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      prompt(q),
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    for (final (i, item) in items.indexed) ...[
                                      if (i > 0)
                                        Divider(height: 12, color: pal.border),
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  dateText(
                                                    selected[i]['assessed_at'],
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: cs.onSurfaceVariant,
                                                    fontFeatures: tabular,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  "${item['label'] ?? item['reason'] ?? '—'}",
                                                  style: const TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                if ((item['note'] ?? '')
                                                    .toString()
                                                    .isNotEmpty)
                                                  Text(
                                                    '${item['note']}',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color:
                                                          cs.onSurfaceVariant,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              MetaPill(
                                                "计分 ${item['score'] ?? '—'}",
                                                fg: cs.primary,
                                                bg: cs.primary.withValues(
                                                  alpha: .10,
                                                ),
                                              ),
                                              if (i > 0) ...[
                                                const SizedBox(height: 3),
                                                Text(
                                                  "变化 ${diff(item['score'], items[i - 1]['score'])}",
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color: cs.onSurfaceVariant,
                                                    fontFeatures: tabular,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                    ],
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
  final Color gridColor;
  final Color dotFill;
  _Line(this.points, this.color, this.gridColor, this.dotFill);
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..strokeWidth = 1
      ..color = gridColor;
    for (final y in [44.0, 96.0, 148.0]) {
      canvas.drawLine(Offset(12, y), Offset(size.width - 12, y), grid);
    }

    final valid = points.whereType<Offset>().toList();
    if (valid.length >= 2) {
      final path = Path();
      final fillPath = Path();
      Offset? prev;
      for (final v in points) {
        if (v == null) {
          if (prev != null) {
            fillPath.lineTo(prev.dx, 148);
            fillPath.close();
          }
          prev = null;
          continue;
        }
        if (prev == null) {
          path.moveTo(v.dx, v.dy);
          fillPath.moveTo(v.dx, 148);
          fillPath.lineTo(v.dx, v.dy);
        } else {
          path.lineTo(v.dx, v.dy);
          fillPath.lineTo(v.dx, v.dy);
        }
        prev = v;
      }
      if (prev != null) {
        fillPath.lineTo(prev.dx, 148);
        fillPath.close();
      }
      final grad = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .18), color.withValues(alpha: .01)],
        ).createShader(Rect.fromLTWH(0, 24, size.width, 130));
      canvas.drawPath(fillPath, grad);

      final line = Paint()
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke
        ..color = color;
      canvas.drawPath(path, line);
    }

    final outer = Paint()..color = color;
    final inner = Paint()..color = dotFill;
    for (final v in valid) {
      canvas.drawCircle(v, 5.5, outer);
      canvas.drawCircle(v, 2.7, inner);
    }
  }

  @override
  bool shouldRepaint(_Line old) => true;
}
