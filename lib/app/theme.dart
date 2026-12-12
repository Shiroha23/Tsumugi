import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../shared/appearance/appearance_preferences.dart';
import '../shared/theme/accent_contrast.dart';
import '../shared/theme/app_tokens.dart';
import '../shared/ui/adaptive/tsumugi_styles.dart';
import '../shared/ui/desktop_interaction.dart';

export '../shared/theme/app_tokens.dart';

/// Windows 中文回退字体，避免逐字回退到不同字体造成同一词内字重不一。
const windowsCjkFontFallback = ['Microsoft YaHei UI', 'Microsoft YaHei'];

/// 当前平台的中文回退字体：Windows 为 [windowsCjkFontFallback]，其他平台为 null（用系统默认）。
/// 自建 `ThemeData` 的页面也要传入它，否则不继承全局主题的回退字体。
List<String>? get platformCjkFontFallback =>
    defaultTargetPlatform == TargetPlatform.windows
    ? windowsCjkFontFallback
    : null;

/// 应用主题：黑白灰加一个强调色（architecture §4.8）。
ThemeData buildTheme(
  Brightness brightness, {
  AccentColor accent = AccentColor.blue,
  AccentColorPair? customAccent,
  bool highContrast = false,
  bool disableAnimations = false,
}) {
  final desktop = isDesktopPlatform(defaultTargetPlatform);
  final dark = brightness == Brightness.dark;
  var c = AppColors.resolve(brightness, accent, highContrast: highContrast);
  var inverseAccent = dark ? accent.light : accent.dark;
  // 高对比度使用应用自己的黑白灰变体，不套用系统颜色。
  if (customAccent != null && !highContrast) {
    final lightAccent = adjustAccentContrast(
      customAccent.light,
      Brightness.light,
    );
    final darkAccent = adjustAccentContrast(customAccent.dark, Brightness.dark);
    c = c.copyWith(
      accent: dark ? darkAccent : lightAccent,
      onAccent: !dark && contrastRatio(lightAccent, Colors.white) < 4.5
          ? Colors.black
          : c.onAccent,
    );
    inverseAccent = dark ? lightAccent : darkAccent;
  }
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
    outline: highContrast
        ? c.divider
        : dark
        ? const Color(0xFF5C5C5C)
        : const Color(0xFF9A9A9A),
    outlineVariant: c.divider,
    inverseSurface: c.text,
    onInverseSurface: c.background,
    inversePrimary: inverseAccent,
    surfaceTint: Colors.transparent,
    shadow: Colors.transparent,
    scrim: Colors.black,
  );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamilyFallback: platformCjkFontFallback,
    useMaterial3: true,
    visualDensity: desktop ? VisualDensity.compact : VisualDensity.standard,
    materialTapTargetSize: desktop
        ? MaterialTapTargetSize.shrinkWrap
        : MaterialTapTargetSize.padded,
  );
  final text = base.textTheme;
  final surface = tsumugiSurface(c, brightness);
  // 填充式输入框用 UnderlineInputBorder：浮动标签留在框内，不会压到上一个输入框的辅助文字。
  const fieldBorder = UnderlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(10)),
    borderSide: BorderSide.none,
  );
  const indicator = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(10)),
  );
  final selectedLabel = TextStyle(color: c.text, fontWeight: FontWeight.bold);
  final unselectedLabel = TextStyle(color: c.textSecondary);
  final selectedIcon = IconThemeData(color: c.text);
  final unselectedIcon = IconThemeData(color: c.textSecondary);
  final overlay = WidgetStateProperty.resolveWith<Color?>((states) {
    if (states.contains(WidgetState.pressed)) return c.selected;
    if (states.contains(WidgetState.hovered)) {
      return c.selected.withValues(alpha: 0.55);
    }
    if (states.contains(WidgetState.focused)) {
      return c.accent.withValues(alpha: 0.15);
    }
    return Colors.transparent;
  });
  final selectionColor = WidgetStateProperty.resolveWith<Color?>((states) {
    final color = states.contains(WidgetState.selected)
        ? c.accent
        : c.textSecondary;
    return states.contains(WidgetState.disabled)
        ? color.withValues(alpha: 0.4)
        : color;
  });
  return base.copyWith(
    scaffoldBackgroundColor: c.background,
    canvasColor: c.background,
    dividerColor: c.divider,
    shadowColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: c.selected,
    hoverColor: c.selected.withValues(alpha: 0.55),
    focusColor: c.accent.withValues(alpha: 0.15),
    listTileTheme: desktop
        ? const ListTileThemeData(
            visualDensity: VisualDensity.compact,
            minTileHeight: 40,
            minVerticalPadding: 2,
          )
        : null,
    scrollbarTheme: desktop
        ? ScrollbarThemeData(
            thickness: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.hovered) ? 8 : 4,
            ),
            radius: const Radius.circular(4),
            thumbVisibility: const WidgetStatePropertyAll(true),
            trackVisibility: const WidgetStatePropertyAll(false),
          )
        : null,
    filledButtonTheme: FilledButtonThemeData(
      style: tsumugiButtonStyle(
        c,
        foreground: c.onAccent,
        background: c.accent,
      ).copyWith(animationDuration: disableAnimations ? Duration.zero : null),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: tsumugiButtonStyle(
        c,
        foreground: c.text,
        background: c.selected,
      ).copyWith(animationDuration: disableAnimations ? Duration.zero : null),
    ),
    textButtonTheme: TextButtonThemeData(
      style: tsumugiButtonStyle(c, foreground: c.accent).copyWith(
        overlayColor: overlay,
        animationDuration: disableAnimations ? Duration.zero : null,
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.field,
      border: fieldBorder,
      enabledBorder: fieldBorder,
      disabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: BorderSide(color: c.accent, width: 1.5),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((states) {
        final color = states.contains(WidgetState.selected)
            ? c.accent
            : tsumugiSwitchOff(brightness);
        return states.contains(WidgetState.disabled)
            ? color.withValues(alpha: 0.4)
            : color;
      }),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      trackOutlineWidth: const WidgetStatePropertyAll(0),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? Colors.white.withValues(alpha: 0.4)
            : Colors.white,
      ),
      overlayColor: overlay,
    ),
    sliderTheme: tsumugiSliderTheme(c, brightness),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? selectionColor.resolve(states)
            : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(c.onAccent),
      side: WidgetStateBorderSide.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return BorderSide(color: c.accent, width: 2);
        }
        if (states.contains(WidgetState.selected)) return BorderSide.none;
        return BorderSide(color: selectionColor.resolve(states)!);
      }),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      overlayColor: overlay,
    ),
    radioTheme: RadioThemeData(
      fillColor: selectionColor,
      overlayColor: overlay,
    ),
    pageTransitionsTheme: disableAnimations
        ? PageTransitionsTheme(
            builders: {
              for (final platform in TargetPlatform.values)
                platform: const _InstantPageTransitionsBuilder(),
            },
          )
        : const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
              TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
              TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
              TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
              TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
            },
          ),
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
      backgroundColor: c.background,
      indicatorColor: c.selected,
      indicatorShape: indicator,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? selectedLabel
            : unselectedLabel,
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? selectedIcon
            : unselectedIcon,
      ),
      overlayColor: overlay,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.sidebar,
      indicatorColor: c.selected,
      indicatorShape: indicator,
      useIndicator: true,
      selectedIconTheme: selectedIcon,
      unselectedIconTheme: unselectedIcon,
      selectedLabelTextStyle: selectedLabel,
      unselectedLabelTextStyle: unselectedLabel,
      elevation: 0,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      elevation: 0,
      modalElevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shape: tsumugiSheetShape,
      dragHandleSize: const Size(36, 4),
      dragHandleColor: c.textSecondary.withValues(alpha: 0.5),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shape: tsumugiDialogShape(c),
      titleTextStyle: TextStyle(
        color: c.text,
        fontSize: 17,
        fontWeight: FontWeight.bold,
      ),
      contentTextStyle: TextStyle(
        color: dark || highContrast ? c.textSecondary : const Color(0xFF4D4D4D),
        fontSize: 14,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: surface,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shape: indicator.copyWith(side: BorderSide(color: c.divider)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.text,
      elevation: 0,
      contentTextStyle: TextStyle(color: c.background),
      actionTextColor: inverseAccent,
    ),
  );
}

class _InstantPageTransitionsBuilder extends PageTransitionsBuilder {
  const _InstantPageTransitionsBuilder();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => isDesktopPlatform(getPlatform(context))
      ? child
      : super.buildOverscrollIndicator(context, child, details);

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    final platform = getPlatform(context);
    if (isDesktopPlatform(platform)) return const ClampingScrollPhysics();
    if (platform == TargetPlatform.iOS &&
        MediaQuery.disableAnimationsOf(context)) {
      return const ClampingScrollPhysics(
        parent: RangeMaintainingScrollPhysics(),
      );
    }
    return super.getScrollPhysics(context);
  }
}
