import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../shared/appearance/appearance_preferences.dart';
import '../shared/theme/app_tokens.dart';

export '../shared/theme/app_tokens.dart';

/// Windows 中文回退字体，避免逐字回退到不同字体造成同一词内字重不一。
const windowsCjkFontFallback = ['Microsoft YaHei UI', 'Microsoft YaHei'];

/// 当前平台的中文回退字体：Windows 为 [windowsCjkFontFallback]，其他平台为 null（用系统默认）。
/// 自建 `ThemeData` 的页面也要传入它，否则不继承全局主题的回退字体。
List<String>? get platformCjkFontFallback =>
    defaultTargetPlatform == TargetPlatform.windows
    ? windowsCjkFontFallback
    : null;

/// 应用主题：黑白灰加一个强调色（architecture §4.8）。Material 控件的配色都映射到这套灰阶，
/// 第 2 步的 Tsumugi 控件替换前，现有页面也不再出现种子色生成的紫色调。
ThemeData buildTheme(
  Brightness brightness, {
  AccentColor accent = AccentColor.blue,
}) {
  final c = AppColors.resolve(brightness, accent);
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.accent,
    onPrimary: c.onAccent,
    primaryContainer: Color.alphaBlend(
      c.accent.withValues(alpha: dark ? 0.24 : 0.12),
      c.background,
    ),
    onPrimaryContainer: c.text,
    secondary: c.text,
    onSecondary: c.background,
    secondaryContainer: c.selected,
    onSecondaryContainer: c.text,
    tertiary: c.accent,
    onTertiary: c.onAccent,
    error: dark ? const Color(0xFFFF6369) : const Color(0xFFD93036),
    onError: dark ? const Color(0xFF111111) : const Color(0xFFFFFFFF),
    errorContainer: dark ? const Color(0xFF3B1517) : const Color(0xFFFDECEC),
    onErrorContainer: c.text,
    surface: c.background,
    onSurface: c.text,
    onSurfaceVariant: c.textSecondary,
    surfaceContainerLowest: c.background,
    surfaceContainerLow: c.sidebar,
    surfaceContainer: c.card,
    surfaceContainerHigh: c.field,
    surfaceContainerHighest: c.selected,
    outline: dark ? const Color(0xFF5C5C5C) : const Color(0xFF9A9A9A),
    outlineVariant: c.divider,
    inverseSurface: c.text,
    onInverseSurface: c.background,
    inversePrimary: accent.light == c.accent ? accent.dark : accent.light,
    surfaceTint: Colors.transparent,
    shadow: Colors.black,
    scrim: Colors.black,
  );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamilyFallback: platformCjkFontFallback,
    useMaterial3: true,
  );
  final text = base.textTheme;
  return base.copyWith(
    scaffoldBackgroundColor: c.background,
    canvasColor: c.background,
    dividerColor: c.divider,
    extensions: [c, AppTypography.from(c)],
    textTheme: text.copyWith(
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.background,
      foregroundColor: c.text,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: c.text,
      ),
    ),
    cardTheme: CardThemeData(
      color: c.card,
      elevation: 0,
      shadowColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
    ),
    dividerTheme: DividerThemeData(color: c.divider, thickness: 1, space: 1),
    // 类型筛选：选中项反色（浅色黑底白字、深色白底黑字），不用强调色。
    chipTheme: ChipThemeData(
      color: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.text : c.card,
      ),
      side: BorderSide.none,
      showCheckmark: false,
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: WidgetStateColor.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? c.background : c.text,
        ),
      ),
      iconTheme: IconThemeData(color: c.textSecondary, size: 16),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.selected,
      linearMinHeight: 3,
      borderRadius: const BorderRadius.all(Radius.circular(2)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.sidebar,
      indicatorColor: c.selected,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.sidebar,
      indicatorColor: c.selected,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.background,
      surfaceTintColor: Colors.transparent,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dark ? c.card : c.background,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: dark ? c.card : c.background,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.text,
      contentTextStyle: TextStyle(color: c.background),
      actionTextColor: dark ? accent.light : accent.dark,
    ),
  );
}
