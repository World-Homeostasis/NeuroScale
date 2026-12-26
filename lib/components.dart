import 'package:material_ui/material_ui.dart';

import 'theme.dart';

const tabular = [FontFeature.tabularFigures()];

class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({this.size = 36, super.key});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? [c.primary.withValues(alpha: .28), c.primary.withValues(alpha: .12)]
              : [c.primary, Color.lerp(c.primary, const Color(0xff0b3763), .35)!],
        ),
        borderRadius: BorderRadius.circular(size * 0.30),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: c.primary.withValues(alpha: .22),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Icon(
        Icons.monitor_heart_rounded,
        color: dark ? c.primary : Colors.white,
        size: size * 0.56,
      ),
    );
  }
}

class DemoNotice extends StatelessWidget {
  const DemoNotice({super.key});
  @override
  Widget build(BuildContext context) {
    final pal = NeuroPalette.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: pal.surfaceMuted,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: pal.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: pal.warning,
            ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              '演示用，禁止临床使用',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class Mark extends StatelessWidget {
  final IconData? icon;
  final String? label;
  final Color? accent;
  final double size;
  const Mark(this.icon, {this.label, this.accent, this.size = 42, super.key});
  const Mark.text(this.label, {this.accent, this.size = 42, super.key})
      : icon = null;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tint = accent ?? c.primary;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: dark ? .18 : .10),
        borderRadius: BorderRadius.circular(size * 0.31),
        border: Border.all(color: tint.withValues(alpha: dark ? .28 : .16)),
      ),
      child: label != null
          ? Text(
              label!,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                color: tint,
                fontSize: label!.length > 2 ? 12 : 14,
                fontWeight: FontWeight.w800,
                fontFeatures: tabular,
              ),
            )
          : Icon(icon, color: tint, size: size * 0.52),
    );
  }
}

class MetaPill extends StatelessWidget {
  final String text;
  final Color? fg;
  final Color? bg;
  final IconData? icon;
  final bool bordered;
  const MetaPill(
    this.text, {
    this.fg,
    this.bg,
    this.icon,
    this.bordered = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final pal = NeuroPalette.of(context);
    final color = fg ?? Theme.of(context).colorScheme.onSurfaceVariant;
    final fill = bg ?? pal.surfaceMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(8),
        border: bordered
            ? Border.all(color: color.withValues(alpha: .28))
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12.5, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
              fontFeatures: tabular,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class StatBox extends StatelessWidget {
  final String label;
  final String value;
  final Color? accent;
  final bool onHero;
  const StatBox({
    required this.label,
    required this.value,
    this.accent,
    this.onHero = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final pal = NeuroPalette.of(context);
    final c = Theme.of(context).colorScheme;
    if (onHero) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: c.onPrimary.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.onPrimary.withValues(alpha: .16)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(
                  color: c.onPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  fontFeatures: tabular,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  color: c.onPrimary.withValues(alpha: .84),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: pal.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: pal.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: c.onSurfaceVariant,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                color: accent ?? c.onSurface,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                fontFeatures: tabular,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Summary extends StatelessWidget {
  final String heading, caption;
  final Widget? child;
  final List<Widget>? stats;
  final IconData icon;
  final String? badge;
  const Summary(
    this.heading,
    this.caption, {
    this.child,
    this.stats,
    this.badge,
    this.icon = Icons.grid_view_rounded,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final endColor = dark
        ? Color.lerp(c.primary, const Color(0xff12263d), .65)!
        : Color.lerp(c.primary, const Color(0xff0b345c), .36)!;
    final startColor = dark
        ? Color.lerp(c.primary, const Color(0xff1a3656), .52)!
        : c.primary;
    final fg = dark ? const Color(0xfff1f6fc) : c.onPrimary;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [startColor, endColor],
        ),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: c.primary.withValues(alpha: .20),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -18,
            top: -18,
            child: IgnorePointer(
              child: Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: fg.withValues(alpha: .08),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: DefaultTextStyle(
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium!
                  .copyWith(color: fg, fontSize: 13.5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (badge != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: fg.withValues(alpha: .16),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  badge!,
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            Text(
                              heading,
                              style: TextStyle(
                                color: fg,
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                fontFeatures: tabular,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              caption,
                              style: TextStyle(
                                color: fg.withValues(alpha: .86),
                                fontSize: 13,
                                fontFeatures: tabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: fg.withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(icon, color: fg, size: 24),
                      ),
                    ],
                  ),
                  if (stats != null && stats!.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        for (final (i, s) in stats!.indexed) ...[
                          if (i > 0) const SizedBox(width: 8),
                          s,
                        ],
                      ],
                    ),
                  ],
                  if (child != null) ...[const SizedBox(height: 16), child!],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class Section extends StatelessWidget {
  final String title;
  final String? count;
  const Section(this.title, {this.count, super.key});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final pal = NeuroPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 10),
      child: Row(
        children: [
          Container(
            width: 3.5,
            height: 15,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              color: c.primary,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15.5,
                letterSpacing: -0.1,
              ),
            ),
          ),
          if (count != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
              decoration: BoxDecoration(
                color: pal.surfaceMuted,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: pal.border),
              ),
              child: Text(
                count!,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: c.onSurfaceVariant,
                  fontFeatures: tabular,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class Empty extends StatelessWidget {
  final String title, help;
  final IconData icon;
  const Empty(this.title, this.help, this.icon, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      child: Column(
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c.primary.withValues(alpha: .06),
              border: Border.all(color: c.primary.withValues(alpha: .10)),
            ),
            child: Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.primary.withValues(alpha: .10),
                ),
                child: Icon(icon, color: c.primary, size: 32),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17.5),
          ),
          const SizedBox(height: 6),
          Text(
            help,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.onSurfaceVariant,
              fontSize: 13.5,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}

class SurfaceGroup extends StatelessWidget {
  final List<Widget> children;
  final EdgeInsetsGeometry margin;
  const SurfaceGroup({
    required this.children,
    this.margin = const EdgeInsets.only(bottom: 12),
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final pal = NeuroPalette.of(context);
    return Padding(
      padding: margin,
      child: Material(
        color: pal.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: pal.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0) Divider(height: 1, color: pal.border),
              child,
            ],
          ],
        ),
      ),
    );
  }
}
