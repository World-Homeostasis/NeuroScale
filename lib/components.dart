import 'package:material_ui/material_ui.dart';

class DemoNotice extends StatelessWidget {
  const DemoNotice({super.key});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: c.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: c.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '演示用，禁止临床使用',
              style: TextStyle(fontSize: 13, color: c.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class Mark extends StatelessWidget {
  final IconData icon;
  const Mark(this.icon, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: c.primary.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, color: c.primary, size: 23),
    );
  }
}

class Summary extends StatelessWidget {
  final String heading, caption;
  final Widget? child;
  final IconData icon;
  const Summary(
    this.heading,
    this.caption, {
    this.child,
    this.icon = Icons.grid_view_rounded,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.primary, Color.lerp(c.primary, c.onPrimary, .09)!],
        ),
      ),
      child: DefaultTextStyle(
        style: Theme.of(context).textTheme.bodyMedium!
            .copyWith(color: c.onPrimary, fontSize: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    heading,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(icon, color: c.onPrimary, size: 29),
              ],
            ),
            const SizedBox(height: 8),
            Text(caption),
            if (child != null) ...[const SizedBox(height: 18), child!],
          ],
        ),
      ),
    );
  }
}

class Section extends StatelessWidget {
  final String title;
  final String? count;
  const Section(this.title, {this.count, super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
          ),
        ),
        if (count != null)
          Text(count!, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
}

class Empty extends StatelessWidget {
  final String title, help;
  final IconData icon;
  const Empty(this.title, this.help, this.icon, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 16),
      child: Column(
        children: [
          Container(
            width: 100,
            height: 100,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c.primary.withValues(alpha: .06),
            ),
            child: Center(child: Icon(icon, color: c.primary, size: 48)),
          ),
          const SizedBox(height: 20),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
          ),
          const SizedBox(height: 8),
          Text(
            help,
            textAlign: TextAlign.center,
            style: TextStyle(color: c.onSurfaceVariant, height: 1.6),
          ),
        ],
      ),
    );
  }
}
