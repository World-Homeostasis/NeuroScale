// 集中管理亮暗主题和语义色。状态颜色由 NeuroPalette 提供，分类色仅用于视觉区分。
import 'package:material_ui/material_ui.dart';

const brandColors = <String, (String label, int light, int dark)>{
  'blue': ('蓝色', 0xff0e5a9e, 0xff78b7ff),
  'green': ('绿色', 0xff0f6d59, 0xff6cd9bd),
  'purple': ('紫色', 0xff5e3fa3, 0xffc6aeff),
  'yellow': ('黄色', 0xff9a6700, 0xfff8c95b),
};

class NeuroPalette {
  final Color bg;
  final Color surface;
  final Color surfaceMuted;
  final Color border;
  final Color success;
  final Color successBg;
  final Color warning;
  final Color warningBg;
  final Color danger;
  final Color dangerBg;
  final Color info;
  final Color infoBg;
  final bool dark;

  const NeuroPalette({
    required this.bg,
    required this.surface,
    required this.surfaceMuted,
    required this.border,
    required this.success,
    required this.successBg,
    required this.warning,
    required this.warningBg,
    required this.danger,
    required this.dangerBg,
    required this.info,
    required this.infoBg,
    required this.dark,
  });

  static NeuroPalette of(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return NeuroPalette(
      bg: Color(dark ? 0xff0d1219 : 0xfff3f6fa),
      surface: Color(dark ? 0xff151c26 : 0xffffffff),
      surfaceMuted: Color(dark ? 0xff1d2633 : 0xffeef2f7),
      border: Color(dark ? 0xff263242 : 0xffdce4ee),
      success: Color(dark ? 0xff5dd39e : 0xff0f766e),
      successBg: Color(dark ? 0xff112b29 : 0xffe6f4f1),
      warning: Color(dark ? 0xfff6c15c : 0xffa16207),
      warningBg: Color(dark ? 0xff2f2514 : 0xfffef5e4),
      danger: Color(dark ? 0xfff87171 : 0xffb91c1c),
      dangerBg: Color(dark ? 0xff32181a : 0xfffdecec),
      info: Color(dark ? 0xff78b7ff : 0xff0e5a9e),
      infoBg: Color(dark ? 0xff142438 : 0xffeaf2fb),
      dark: dark,
    );
  }
}

// 这里按关键词选色，目录实际归类由 catalog.dart 决定。
Color categoryAccent(String category, bool dark) {
  final c = category.toLowerCase();
  if (c.contains('运动障碍') || c.contains('肌张力')) {
    return Color(dark ? 0xffa7adff : 0xff5542ae);
  }
  if (c.contains('意识') || c.contains('周围神经')) {
    return Color(dark ? 0xff6ddbcc : 0xff09736a);
  }
  if (c.contains('房颤') || c.contains('蛛网膜')) {
    return Color(dark ? 0xfff3b36b : 0xff995018);
  }
  if (c.contains('肌无力') || c.contains('神经肌肉') || c.contains('mg')) {
    return Color(dark ? 0xff6cd9bd : 0xff0f6d59);
  }
  if (c.contains('卒中') ||
      c.contains('脑出血') ||
      c.contains('ais') ||
      c.contains('ich')) {
    return Color(dark ? 0xfff49a8e : 0xffb44c3e);
  }
  if (c.contains('运动神经元') || c.contains('als')) {
    return Color(dark ? 0xffc6aeff : 0xff5e3fa3);
  }
  if (c.contains('认知') || c.contains('记忆')) {
    return Color(dark ? 0xff78b7ff : 0xff0e5a9e);
  }
  if (c.contains('练习') || c.contains('演示') || c.contains('自定义')) {
    return Color(dark ? 0xfff8c95b : 0xff9a6700);
  }
  return Color(dark ? 0xff8bb4dc : 0xff3b648a);
}

ThemeData buildNeuroTheme(String? colorKey, Brightness b) {
  final entry = brandColors[colorKey] ?? brandColors['blue']!;
  final dark = b == Brightness.dark;
  final seed = Color(dark ? entry.$3 : entry.$2);
  final bg = Color(dark ? 0xff0d1219 : 0xfff3f6fa);
  final surface = Color(dark ? 0xff151c26 : 0xffffffff);
  final surfaceHigh = Color(dark ? 0xff1f2937 : 0xffe9eff6);
  final border = Color(dark ? 0xff263242 : 0xffdce4ee);
  final onSurface = Color(dark ? 0xffeaf0f7 : 0xff142030);
  final onSurfaceVariant = Color(dark ? 0xff9fb0c4 : 0xff52637a);

  final scheme =
      ColorScheme.fromSeed(
        seedColor: seed,
        brightness: b,
        primary: seed,
      ).copyWith(
        surface: surface,
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceVariant,
        surfaceContainerLow: Color(dark ? 0xff121821 : 0xfff8fafc),
        surfaceContainer: Color(dark ? 0xff18202c : 0xfff1f5f9),
        surfaceContainerHigh: surfaceHigh,
        outlineVariant: border,
        outline: Color(dark ? 0xff3a4a60 : 0xffc3d0df),
      );

  final cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(18),
    side: BorderSide(color: border),
  );
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: onSurface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Roboto',
        color: onSurface,
        fontWeight: FontWeight.w700,
        fontSize: 20,
        letterSpacing: -0.2,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: seed.withValues(alpha: dark ? .20 : .12),
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      height: 68,
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? seed : onSurfaceVariant,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 23,
          color: selected ? seed : onSurfaceVariant,
        );
      }),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: surface,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.only(bottom: 10),
      shape: cardShape,
      clipBehavior: Clip.antiAlias,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      hintStyle: TextStyle(color: onSurfaceVariant.withValues(alpha: .8)),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: seed, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.error),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        elevation: 0,
        minimumSize: const Size(52, 46),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: buttonShape,
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        shape: buttonShape,
        side: BorderSide(color: border),
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: surface,
      selectedColor: seed.withValues(alpha: dark ? .22 : .12),
      side: BorderSide(color: border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      labelStyle: TextStyle(
        fontFamily: 'Roboto',
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: onSurface,
      ),
      secondaryLabelStyle: TextStyle(
        fontFamily: 'Roboto',
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: seed,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: border),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: border,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: surface,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Color(dark ? 0xff253142 : 0xff162232),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: seed,
      unselectedLabelColor: onSurfaceVariant,
      indicatorColor: seed,
      dividerColor: border,
      labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      unselectedLabelStyle: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: onSurfaceVariant,
      titleTextStyle: TextStyle(
        fontFamily: 'Roboto',
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: onSurface,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: 'Roboto',
        fontSize: 13,
        color: onSurfaceVariant,
        height: 1.4,
      ),
    ),
  );
}
