import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoColors, CupertinoTextThemeData, NoDefaultCupertinoThemeData;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../shared/appearance/appearance_preferences.dart';
import '../shared/appearance/system_accent.dart';
import '../shared/theme/app_tokens.dart';
import '../shared/theme/cupertino_tokens.dart';
import '../shared/theme/material_slider.dart';
import '../shared/ui/adaptive/tsumugi_styles.dart';
import '../shared/ui/bold_text.dart';
import '../shared/ui/fluent_control_motion.dart';
import '../shared/ui/platform_style.dart';
import '../shared/widgets/material_page_motion.dart';
import 'cupertino_page_transition.dart';
import 'page_transition.dart';

export '../shared/theme/app_tokens.dart';

/// Windows 中文回退字体，避免逐字回退到不同字体造成同一词内字重不一；繁体界面用正黑体。
List<String> windowsCjkFontFallback([Locale? locale]) =>
    locale?.scriptCode == 'Hant'
    ? const ['Microsoft JhengHei UI', 'Microsoft JhengHei']
    : const ['Microsoft YaHei UI', 'Microsoft YaHei'];

/// 当前平台的中文回退字体：Windows 为 [windowsCjkFontFallback]，其他平台为 null（用系统默认）。
/// 自建 `ThemeData` 的页面也要传入它，否则不继承全局主题的回退字体。
List<String>? platformCjkFontFallback([Locale? locale]) =>
    defaultTargetPlatform == TargetPlatform.windows
    ? windowsCjkFontFallback(locale)
    : null;

/// `cupertino_ui` 的默认样式，字体换成系统字体的本名。
CupertinoTextThemeData _cupertinoText(
  Color accent,
  FontWeight Function(FontWeight weight) weightOf,
) {
  final base = CupertinoTextThemeData(primaryColor: accent);
  TextStyle named(TextStyle style) => style.copyWith(
    fontFamily: appleSystemFont,
    fontWeight: weightOf(style.fontWeight ?? FontWeight.w400),
  );
  return CupertinoTextThemeData(
    primaryColor: accent,
    textStyle: named(base.textStyle),
    actionTextStyle: named(base.actionTextStyle),
    actionSmallTextStyle: named(base.actionSmallTextStyle),
    tabLabelTextStyle: named(base.tabLabelTextStyle),
    navTitleTextStyle: named(base.navTitleTextStyle),
    navLargeTitleTextStyle: named(base.navLargeTitleTextStyle),
    navActionTextStyle: named(base.navActionTextStyle),
  );
}

/// 按平台风格生成应用主题（architecture §4.8）。
///
/// [boldText]：iOS 开启「粗体文字」且系统不会给文字加粗，见 `SystemBoldText`。
ThemeData buildTheme(
  Brightness brightness, {
  AccentColor accent = AccentColor.blue,
  AccentColorPair? customAccent,
  WallpaperSchemes? wallpaper,
  bool highContrast = false,
  bool boldText = false,
  AppPlatformStyle? style,
}) {
  final resolvedStyle =
      style ?? AppPlatformStyle.forPlatform(defaultTargetPlatform);
  if (resolvedStyle == AppPlatformStyle.fluent) {
    return fluentBridge(
      buildFluentTheme(brightness, customAccent, highContrast),
      highContrast,
    );
  }
  if (resolvedStyle == AppPlatformStyle.material) {
    final dark = brightness == Brightness.dark;
    final dynamicScheme = dark ? wallpaper?.dark : wallpaper?.light;
    final foreground = dark ? Colors.white : Colors.black;
    final scheme = dynamicScheme == null
        ? ColorScheme.fromSeed(
            seedColor:
                (brightness == Brightness.dark
                    ? customAccent?.dark
                    : customAccent?.light) ??
                accent.light,
            brightness: brightness,
            contrastLevel: highContrast ? 1 : 0,
          )
        : highContrast
        ? dynamicScheme.copyWith(
            onSurface: foreground,
            onSurfaceVariant: foreground,
            onPrimaryContainer: foreground,
            onSecondaryContainer: foreground,
            onTertiaryContainer: foreground,
            outline: foreground,
            outlineVariant: dynamicScheme.onSurfaceVariant,
          )
        : dynamicScheme;
    final colors = AppColors(
      background: scheme.surface,
      sidebar: scheme.surfaceContainerLow,
      card: scheme.surfaceContainer,
      field: scheme.surfaceContainerHighest,
      selected: scheme.secondaryContainer,
      divider: highContrast ? scheme.outline : scheme.outlineVariant,
      text: scheme.onSurface,
      textSecondary: scheme.onSurfaceVariant,
      accent: scheme.primary,
      onAccent: scheme.onPrimary,
      coverHairline: scheme.outlineVariant,
      highContrast: highContrast,
    );
    return _materialTheme(scheme, colors);
  }
  final dark = brightness == Brightness.dark;
  // iOS 不提供强调色选项，[accent] 与 [customAccent] 不起作用（ios.md §1.1）。
  final c = AppColors.cupertino(brightness, highContrast: highContrast);
  final error = AppleColors.resolve(
    AppleColors.red,
    brightness,
    highContrast: highContrast,
  );
  final inverseAccent = AppleColors.resolve(
    AppleColors.blue,
    dark ? Brightness.light : Brightness.dark,
    highContrast: highContrast,
  );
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
    error: error,
    onError: Colors.white,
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
        ? c.textSecondary
        : AppleColors.resolve(CupertinoColors.systemGrey3, brightness),
    outlineVariant: c.divider,
    inverseSurface: c.text,
    onInverseSurface: c.background,
    inversePrimary: inverseAccent,
    surfaceTint: Colors.transparent,
    shadow: Colors.black,
    scrim: Colors.black,
  );
  FontWeight weightOf(FontWeight weight) =>
      boldText ? boldTextWeight(weight) : weight;
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: appleSystemFont,
    fontFamilyFallback: platformCjkFontFallback(),
    cupertinoOverrideTheme: NoDefaultCupertinoThemeData(
      textTheme: _cupertinoText(c.accent, weightOf),
    ),
    useMaterial3: true,
  );
  // Material 的文字样式自带字距（正文 0.25），iOS 上不要。
  TextStyle? weighted(TextStyle? style) => style?.copyWith(
    letterSpacing: 0,
    fontWeight: boldText
        ? boldTextWeight(style.fontWeight ?? FontWeight.w400)
        : null,
  );
  final plain = base.textTheme;
  final text = TextTheme(
    displayLarge: weighted(plain.displayLarge),
    displayMedium: weighted(plain.displayMedium),
    displaySmall: weighted(plain.displaySmall),
    headlineLarge: weighted(plain.headlineLarge),
    headlineMedium: weighted(plain.headlineMedium),
    headlineSmall: weighted(plain.headlineSmall),
    titleLarge: weighted(plain.titleLarge),
    titleMedium: weighted(plain.titleMedium),
    titleSmall: weighted(plain.titleSmall),
    bodyLarge: weighted(plain.bodyLarge),
    bodyMedium: weighted(plain.bodyMedium),
    bodySmall: weighted(plain.bodySmall),
    labelLarge: weighted(plain.labelLarge),
    labelMedium: weighted(plain.labelMedium),
    labelSmall: weighted(plain.labelSmall),
  );
  final surface = tsumugiSurface(c, brightness);
  // 填充式输入框用 UnderlineInputBorder：浮动标签留在框内，不会压到上一个输入框的辅助文字。
  const fieldBorder = UnderlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(10)),
    borderSide: BorderSide.none,
  );
  const indicator = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(10)),
  );
  final selectedLabel = TextStyle(
    color: c.text,
    fontWeight: weightOf(FontWeight.w700),
  );
  final unselectedLabel = TextStyle(color: c.textSecondary);
  final selectedIcon = IconThemeData(color: c.text);
  final unselectedIcon = IconThemeData(color: c.textSecondary);
  final overlay = WidgetStateProperty.resolveWith<Color?>((states) {
    if (states.contains(WidgetState.pressed)) return c.selected;
    if (states.contains(WidgetState.hovered)) {
      return c.card;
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
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) => const Icon(Icons.arrow_back),
    ),
    hoverColor: c.card,
    focusColor: c.focusColor.withValues(alpha: 0.16),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: tsumugiButtonStyle(
        c,
        foreground: c.onAccent,
        background: c.accent,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: tsumugiButtonStyle(c, foreground: c.text, background: c.selected),
    ),
    textButtonTheme: TextButtonThemeData(
      style: tsumugiButtonStyle(
        c,
        foreground: c.accent,
      ).copyWith(overlayColor: overlay),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.field,
      border: fieldBorder,
      enabledBorder: fieldBorder,
      disabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: BorderSide(
          color: c.focusColor,
          width: highContrast ? c.focusWidth : 1.5,
        ),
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
          return BorderSide(color: c.focusColor, width: c.focusWidth);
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
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const CupertinoPageMotionBuilder(),
      },
    ),
    extensions: [
      c,
      AppTypography.cupertino(c, weightOf: weightOf),
    ],
    textTheme: text.copyWith(
      titleLarge: text.titleLarge?.copyWith(
        fontWeight: weightOf(FontWeight.w700),
      ),
      titleMedium: text.titleMedium?.copyWith(
        fontWeight: weightOf(FontWeight.w600),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.background,
      foregroundColor: c.text,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: weightOf(FontWeight.w700),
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
    chipTheme: ChipThemeData(
      color: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.selected : c.card,
      ),
      side: BorderSide.none,
      showCheckmark: false,
      shape: indicator,
      labelStyle: TextStyle(fontSize: 13, color: c.text),
      iconTheme: IconThemeData(color: c.textSecondary, size: 16),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.selected,
      linearMinHeight: 4,
      borderRadius: const BorderRadius.all(Radius.circular(2)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.sidebar,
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
        fontWeight: weightOf(FontWeight.w700),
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
      contentTextStyle: TextStyle(color: c.background),
      actionTextColor: inverseAccent,
    ),
  );
}

/// 安卓主题（docs/design/android.md §1、§4）。组件的尺寸与颜色在这里统一，页面不各自写。
/// 指定明暗的应用主题（安卓与 iOS），强调色、壁纸配色与高对比度同当前应用。
/// 用于黑底、纸张与视频浮层这些不随应用明暗的地方。
ThemeData appThemeOf(BuildContext context, Brightness brightness) {
  final theme = Theme.of(context);
  if (theme.brightness == brightness) return theme;
  final app = context.findAncestorWidgetOfExactType<MaterialApp>();
  final dark = brightness == Brightness.dark;
  final other = MediaQuery.highContrastOf(context)
      ? (dark ? app?.highContrastDarkTheme : app?.highContrastTheme)
      : (dark ? app?.darkTheme : app?.theme);
  return (other != null && other.brightness == brightness
          ? other
          : buildTheme(
              brightness,
              highContrast: MediaQuery.highContrastOf(context),
              boldText: SystemBoldText.explicitOf(context),
              style: AppPlatformStyle.of(context),
            ))
      .copyWith(platform: theme.platform);
}

ThemeData _materialTheme(ColorScheme scheme, AppColors colors) {
  const expressive = StyleVariant.material3Expressive;
  // ThemeData.textTheme 只有颜色，字号要等 Theme.of 本地化后才并入；
  // 主题扩展里的样式不经过那一步，所以先并好。
  final base = Typography.englishLike2021.merge(
    ThemeData(
      colorScheme: scheme,
      fontFamilyFallback: platformCjkFontFallback(),
    ).textTheme,
  );
  // 其他平台的组件文字样式都是 inherit: true，两边一致，主题动画才能插值。
  TextStyle inherit(TextStyle? style) => style!.copyWith(inherit: true);
  final text = base.copyWith(
    headlineSmall: inherit(base.headlineSmall),
    titleLarge: inherit(base.titleLarge),
    titleMedium: inherit(base.titleMedium),
    titleSmall: inherit(base.titleSmall),
    bodyLarge: inherit(base.bodyLarge),
    bodyMedium: inherit(base.bodyMedium),
    bodySmall: inherit(base.bodySmall),
    labelLarge: inherit(base.labelLarge),
    labelMedium: inherit(base.labelMedium),
    labelSmall: inherit(base.labelSmall),
  );
  final disabled = scheme.onSurface.withValues(alpha: 0.38);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) => const Icon(Icons.arrow_back_rounded),
    ),
    fontFamilyFallback: platformCjkFontFallback(),
    appBarTheme: AppBarTheme(
      toolbarHeight: 64,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      backgroundColor: WidgetStateColor.resolveWith(
        (states) => states.contains(WidgetState.scrolledUnder)
            ? scheme.surfaceContainer
            : scheme.surface,
      ),
      titleTextStyle: text.titleLarge!.copyWith(color: scheme.onSurface),
      iconTheme: IconThemeData(color: scheme.onSurface, size: 24),
      actionsIconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 24),
    ),
    filledButtonTheme: const FilledButtonThemeData(variant: expressive),
    outlinedButtonTheme: OutlinedButtonThemeData(
      variant: expressive,
      // 令牌的文字色是 onSurfaceVariant，定稿画板用 primary（§9.2）。
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.disabled) ? disabled : scheme.primary,
        ),
        iconColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.disabled) ? disabled : scheme.primary,
        ),
      ),
    ),
    // TextButton 没有 Expressive 变体：高 40、左右 12、图标 20 在这里给出。
    textButtonTheme: const TextButtonThemeData(
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(48, 40)),
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
        iconSize: WidgetStatePropertyAll(20),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    ),
    iconButtonTheme: const IconButtonThemeData(variant: expressive),
    elevatedButtonTheme: const ElevatedButtonThemeData(variant: expressive),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      elevation: 6,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      extendedIconLabelSpacing: 12,
      extendedPadding: const EdgeInsetsDirectional.only(start: 16, end: 20),
      extendedTextStyle: text.titleMedium,
    ),
    // 画板的拇指在按下、悬停时不变色；打开且禁用时由控件整体减淡。
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? scheme.onPrimary
            : states.contains(WidgetState.disabled)
            ? disabled
            : scheme.outline,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? scheme.primary
            : scheme.surfaceContainerHighest.withValues(
                alpha: states.contains(WidgetState.disabled) ? 0.12 : 1,
              ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.transparent,
      side: BorderSide(color: scheme.outlineVariant),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      labelStyle: text.labelLarge!.copyWith(color: scheme.onSurfaceVariant),
    ),
    sliderTheme: SliderThemeData(
      // ignore: deprecated_member_use
      year2023: false,
      trackShape: const ExpressiveSliderTrackShape(),
      inactiveTickMarkColor: scheme.onSecondaryContainer,
      disabledInactiveTickMarkColor: disabled,
      // 画板没有刻度点，也没有数值气泡和手柄外的光晕。
      tickMarkShape: SliderTickMarkShape.noTickMark,
      overlayShape: SliderComponentShape.noOverlay,
      showValueIndicator: ShowValueIndicator.never,
    ),
    // 填充式输入框的底色、指示线与标签颜色与 Compose 令牌一致，沿用默认值。
    inputDecorationTheme: const InputDecorationThemeData(filled: true),
    dropdownMenuTheme: const DropdownMenuThemeData(
      inputDecorationTheme: InputDecorationThemeData(filled: true),
    ),
    dividerTheme: DividerThemeData(
      color: colors.divider,
      thickness: 1,
      space: 1,
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainer,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: text.bodyMedium!.copyWith(
        color: scheme.onInverseSurface,
      ),
      actionTextColor: scheme.inversePrimary,
      elevation: 6,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(4)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      elevation: 6,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      iconColor: scheme.secondary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      titleTextStyle: text.headlineSmall!.copyWith(color: scheme.onSurface),
      contentTextStyle: text.bodyMedium!.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      modalBarrierColor: scheme.scrim.withValues(alpha: 0.32),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      dragHandleSize: const Size(32, 4),
      dragHandleColor: scheme.onSurfaceVariant.withValues(alpha: 0.4),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      // ignore: deprecated_member_use
      year2023: false,
    ),
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const MaterialAxisPageTransitionsBuilder(),
      },
    ),
    extensions: [
      colors,
      AppTypography(
        pageTitle: text.titleLarge!,
        sectionTitle: text.titleLarge!.copyWith(fontWeight: FontWeight.w500),
        groupTitle: text.titleMedium!,
        coverTitle: text.bodyMedium!.copyWith(
          fontSize: 13,
          height: 17 / 13,
          fontWeight: FontWeight.w500,
        ),
        body: text.bodyMedium!,
        supporting: text.bodyMedium!.copyWith(
          fontSize: 13,
          height: 18 / 13,
          color: scheme.onSurfaceVariant,
        ),
        caption: text.bodySmall!.copyWith(color: scheme.onSurfaceVariant),
      ),
    ],
  );
}

/// 系统默认蓝色的各档（Windows 的 `AccentPalette`）。由深到浅插值算出来的与系统不同，
/// 尤其是深色主题用的 Light2。
const defaultAccentShades = {
  'lightest': Color(0xff99ebff),
  'lighter': Color(0xff4cc2ff),
  'light': Color(0xff0091f8),
  'normal': Color(0xff0078d4),
  'dark': Color(0xff0067c0),
  'darker': Color(0xff003e92),
  'darkest': Color(0xff001a68),
};

/// WinUI 的强调色文字（`AccentTextFillColor*Brush`）：浅色依次用 Dark2、Dark3、Dark1，
/// 深色用 Light3、Light3、Light2，与填充用的 `AccentFillColorDefault` 不是同一档。
WidgetStateProperty<Color> fluentAccentText(
  f.AccentColor accent,
  f.ResourceDictionary resources,
  Brightness brightness,
) {
  final dark = brightness == Brightness.dark;
  return WidgetStateProperty.resolveWith(
    (states) => states.isDisabled
        ? resources.accentTextFillColorDisabled
        : states.isPressed
        ? (dark ? accent.lighter : accent.dark)
        : states.isHovered
        ? (dark ? accent.lightest : accent.darkest)
        : (dark ? accent.lightest : accent.darker),
  );
}

f.FluentThemeData buildFluentTheme(
  Brightness brightness,
  AccentColorPair? accent,
  bool highContrast, [
  Locale? locale,
]) {
  final dark = brightness == Brightness.dark;
  final foreground = dark ? Colors.white : Colors.black;
  final background = dark ? Colors.black : Colors.white;
  final accentColor = f.AccentColor.swatch(
    accent == null
        ? defaultAccentShades
        : accent.shades ??
              f.ColorExtension(dark ? accent.dark : accent.light)
                  .toAccentColor()
                  .swatch,
  );
  final resources = highContrast
      ? (dark
            ? f.ResourceDictionary.dark(
                textFillColorPrimary: foreground,
                textFillColorSecondary: foreground,
                textFillColorTertiary: foreground,
                layerFillColorDefault: background,
                solidBackgroundFillColorBase: background,
                cardBackgroundFillColorDefault: background,
                dividerStrokeColorDefault: foreground,
                cardStrokeColorDefault: foreground,
                controlStrokeColorDefault: foreground,
              )
            : f.ResourceDictionary.light(
                textFillColorPrimary: foreground,
                textFillColorSecondary: foreground,
                textFillColorTertiary: foreground,
                layerFillColorDefault: background,
                solidBackgroundFillColorBase: background,
                cardBackgroundFillColorDefault: background,
                dividerStrokeColorDefault: foreground,
                cardStrokeColorDefault: foreground,
                controlStrokeColorDefault: foreground,
              ))
      : (dark
            ? const f.ResourceDictionary.dark()
            : const f.ResourceDictionary.light());
  final accentFill = accentColor.defaultBrushFor(brightness);
  // WinUI 的 Subtle 按钮（SubtleButton*）：按下时图标变为次要色，停用时没有底色。
  final subtleButton = f.ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.isDisabled
          ? resources.subtleFillColorTransparent
          : states.isPressed
          ? resources.subtleFillColorTertiary
          : states.isHovered
          ? resources.subtleFillColorSecondary
          : resources.subtleFillColorTransparent,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.isDisabled
          ? resources.textFillColorDisabled
          : states.isPressed
          ? resources.textFillColorSecondary
          : null,
    ),
  );
  // 选中的填充色：强调色，悬停 90%，按下 80%（AccentFillColorSecondary / Tertiary）。
  Color checkedFill(Set<WidgetState> states) => states.isDisabled
      ? resources.accentFillColorDisabled
      : accentFill.withValues(
          alpha: states.isPressed
              ? .8
              : states.isHovered
              ? .9
              : 1,
        );
  // CheckBox 与 RadioButton 未选中时的底色与描边。
  BoxDecoration unchecked(Set<WidgetState> states) => BoxDecoration(
    color: states.isDisabled
        ? resources.controlAltFillColorDisabled
        : states.isPressed
        ? resources.controlAltFillColorQuarternary
        : states.isHovered
        ? resources.controlAltFillColorTertiary
        : resources.controlAltFillColorSecondary,
    border: Border.all(
      color: states.isDisabled || states.isPressed
          ? resources.controlStrongStrokeColorDisabled
          : resources.controlStrongStrokeColorDefault,
    ),
  );
  TextStyle style(double size, double line, {bool strong = false}) => TextStyle(
    fontFamily: 'Segoe UI Variable',
    fontFamilyFallback: windowsCjkFontFallback(locale),
    fontSize: size,
    height: line / size,
    fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
    color: resources.textFillColorPrimary,
  );
  return f.FluentThemeData(
    brightness: brightness,
    resources: resources,
    accentColor: accentColor,
    toggleSwitchTheme: const f.ToggleSwitchThemeData(
      animationCurve: fluentControlEntranceCurve,
    ),
    buttonTheme: f.ButtonThemeData(
      hyperlinkButtonStyle: f.ButtonStyle(
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w400, letterSpacing: 0),
        ),
        foregroundColor: fluentAccentText(accentColor, resources, brightness),
      ),
      iconButtonStyle: subtleButton,
      smallIconButtonStyle: subtleButton,
    ),
    // WinUI ToolTip：内边距 9,6,9,8 另加描边 1，最大宽 320，圆角 4。底色是应用内
    // Acrylic，这里用它的回退色（AcrylicInAppFillColorDefaultBrush）。
    tooltipTheme: f.TooltipThemeData(
      maxWidth: 320,
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 9),
      decoration: BoxDecoration(
        color: highContrast
            ? background
            : dark
            ? const Color(0xff2c2c2c)
            : const Color(0xfff9f9f9),
        border: Border.all(
          color: highContrast ? foreground : resources.surfaceStrokeColorFlyout,
        ),
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [
          BoxShadow(
            color: Color(0x24000000),
            offset: Offset(0, 2),
            blurRadius: 4,
          ),
        ],
      ),
    ),
    // WinUI Slider：滑块 18，内圈 12 再缩放 0.86（悬停、停用 1.167，按下 0.71）；轨道 4。
    sliderTheme: f.SliderThemeData(
      thumbRadius: const WidgetStatePropertyAll(9),
      trackHeight: const WidgetStatePropertyAll(4),
      thumbBallInnerFactor: WidgetStateProperty.resolveWith(
        (states) =>
            12 /
            18 *
            (states.isPressed
                ? .71
                : states.isHovered || states.isDisabled
                ? 1.167
                : .86),
      ),
    ),
    // WinUI ScrollBar：总宽 12，滑块静止宽 2、展开宽 6，都在 12 的正中，167 ms。两端各留 12 给
    // 箭头；滑块四周有 3 的透明边（描边 6 的一半），所以最小长 30 画出来是 24。
    scrollbarTheme: f.ScrollbarThemeData(
      scrollbarColor: resources.controlStrongFillColorDefault,
      scrollbarPressingColor: resources.controlStrongFillColorDefault,
      backgroundColor: dark ? const Color(0xff2c2c2c) : const Color(0xfff9f9f9),
      radius: const Radius.circular(3),
      hoveringRadius: const Radius.circular(3),
      minThumbLength: 24,
      crossAxisMargin: 3,
      hoveringCrossAxisMargin: 3,
      mainAxisMargin: 15,
      hoveringMainAxisMargin: 15,
      padding: EdgeInsets.zero,
      hoveringPadding: EdgeInsets.zero,
      expandContractAnimationDuration: const Duration(milliseconds: 167),
    ),
    // WinUI CheckBox：圆角 4。
    checkboxTheme: f.CheckboxThemeData(
      icon: f.WindowsIcons.accept,
      checkedDecoration: WidgetStateProperty.resolveWith(
        (states) => BoxDecoration(
          color: checkedFill(states),
          border: Border.all(color: checkedFill(states)),
          borderRadius: BorderRadius.circular(4),
        ),
      ),
      uncheckedDecoration: WidgetStateProperty.resolveWith(
        (states) =>
            unchecked(states).copyWith(borderRadius: BorderRadius.circular(4)),
      ),
    ),
    // WinUI RadioButton：外圈 20，选中的圆点 12，悬停与停用 14，按下 10。
    radioButtonTheme: f.RadioButtonThemeData(
      checkedDecoration: WidgetStateProperty.resolveWith(
        (states) => BoxDecoration(
          shape: BoxShape.circle,
          color: resources.textOnAccentFillColorPrimary,
          border: Border.all(
            width: states.isDisabled
                ? 3
                : states.isPressed
                ? 5
                : states.isHovered
                ? 3
                : 4,
            color: checkedFill(states),
          ),
        ),
      ),
      uncheckedDecoration: WidgetStateProperty.resolveWith(
        (states) => unchecked(states).copyWith(shape: BoxShape.circle),
      ),
    ),
    // WinUI ContentDialog：标题与正文区叠 LayerFillColorAlt（TopOverlay），
    // 按钮区保持 SolidBackgroundFillColorBase，中间 CardStrokeColorDefault 分隔线。
    dialogTheme: f.ContentDialogThemeData(
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          resources.layerFillColorAlt,
          resources.solidBackgroundFillColorBase,
        ),
        border: Border.all(color: resources.surfaceStrokeColorDefault),
        borderRadius: BorderRadius.circular(8),
      ),
      // 内边距 24、标题下 12（WinUI ContentDialogPadding / ContentDialogTitleMargin）。
      padding: const EdgeInsets.all(24),
      bodyPadding: EdgeInsets.zero,
      titlePadding: const EdgeInsets.only(bottom: 12),
      actionsDecoration: BoxDecoration(
        color: resources.solidBackgroundFillColorBase,
        border: Border(
          top: BorderSide(color: resources.cardStrokeColorDefault),
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(7)),
      ),
      titleStyle: style(20, 28, strong: true),
      actionsPadding: const EdgeInsets.all(24),
      actionsSpacing: 8,
    ),
    typography: f.Typography.raw(
      caption: style(12, 16),
      body: style(14, 20),
      bodyStrong: style(14, 20, strong: true),
      bodyLarge: style(18, 24),
      subtitle: style(20, 28, strong: true),
      title: style(28, 36, strong: true),
      titleLarge: style(40, 52, strong: true),
      display: style(68, 92, strong: true),
    ),
  );
}

// Shared page frames and readers still consume Material theme extensions.
ThemeData fluentBridge(f.FluentThemeData theme, bool highContrast) {
  final r = theme.resources;
  final t = theme.typography;
  final accent = theme.accentColor.defaultBrushFor(theme.brightness);
  final c = AppColors(
    background: r.solidBackgroundFillColorBase,
    sidebar: r.solidBackgroundFillColorBase,
    card: r.cardBackgroundFillColorDefault,
    field: r.controlFillColorDefault,
    selected: r.subtleFillColorSecondary,
    divider: r.dividerStrokeColorDefault,
    text: r.textFillColorPrimary,
    textSecondary: r.textFillColorSecondary,
    accent: accent,
    onAccent: r.textOnAccentFillColorPrimary,
    coverHairline: highContrast
        ? r.dividerStrokeColorDefault
        : r.subtleFillColorTransparent,
    highContrast: highContrast,
  );
  final type = AppTypography(
    display: t.display,
    pageTitle: t.title!,
    groupTitle: t.subtitle!,
    coverTitle: t.body!.copyWith(fontSize: 13, fontWeight: FontWeight.w400),
    body: t.body!,
    caption: t.caption!.copyWith(color: c.textSecondary),
  );
  return ThemeData(
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const AppPageTransitionsBuilder(),
      },
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    brightness: theme.brightness,
    fontFamily: 'Segoe UI Variable',
    fontFamilyFallback: t.body?.fontFamilyFallback ?? windowsCjkFontFallback(),
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: theme.brightness,
          contrastLevel: highContrast ? 1 : 0,
        ).copyWith(
          primary: c.accent,
          onPrimary: c.onAccent,
          surface: c.background,
          onSurface: c.text,
          onSurfaceVariant: c.textSecondary,
          outlineVariant: c.divider,
          error: r.systemFillColorCritical,
          errorContainer: r.systemFillColorCriticalBackground,
        ),
    textTheme: TextTheme(
      displayLarge: t.display,
      headlineLarge: t.title,
      titleLarge: t.subtitle,
      titleMedium: t.bodyStrong,
      bodyLarge: t.body,
      bodyMedium: t.body,
      bodySmall: t.caption,
      labelLarge: t.bodyStrong,
    ),
    extensions: [c, type],
  );
}
