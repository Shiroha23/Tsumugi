import 'package:material_ui/material_ui.dart';

import '../appearance/appearance_preferences.dart';
import '../ui/platform_style.dart';

abstract final class AppTokens {
  static double cardRadius(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.material
      ? 16
      : AppPlatformStyle.of(context) == AppPlatformStyle.fluent
      ? 8
      : 12;
  static double coverRadius(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.material
      ? 12
      : AppPlatformStyle.of(context) == AppPlatformStyle.fluent
      ? 4
      : 8;
}

/// 界面的灰阶与强调色（architecture §4.8「配色」）。界面本身只有黑白灰，
/// 强调色只用于进度条、链接、更新标记、主按钮和控件的开启态。
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.sidebar,
    required this.card,
    required this.field,
    required this.selected,
    required this.divider,
    required this.text,
    required this.textSecondary,
    required this.accent,
    required this.onAccent,
    required this.coverHairline,
    this.highContrast = false,
  });

  factory AppColors.resolve(Brightness brightness, AccentColor accent) =>
      switch (brightness) {
        Brightness.light => AppColors(
          background: const Color(0xFFFFFFFF),
          sidebar: const Color(0xFFFAFAFA),
          card: const Color(0xFFF5F5F5),
          field: const Color(0xFFF2F2F2),
          selected: const Color(0xFFEDEDED),
          divider: const Color(0xFFE3E3E3),
          text: const Color(0xFF141414),
          textSecondary: const Color(0xFF6B6B6B),
          accent: accent.light,
          onAccent: const Color(0xFFFFFFFF),
          coverHairline: const Color(0x14000000),
        ),
        Brightness.dark => AppColors(
          background: const Color(0xFF111111),
          sidebar: const Color(0xFF151515),
          card: const Color(0xFF1B1B1B),
          field: const Color(0xFF1F1F1F),
          selected: const Color(0xFF262626),
          divider: const Color(0xFF2C2C2C),
          text: const Color(0xFFF0F0F0),
          textSecondary: const Color(0xFF9A9A9A),
          accent: accent.dark,
          onAccent: const Color(0xFF111111),
          coverHairline: const Color(0x1AFFFFFF),
        ),
      };

  /// 页面背景。
  final Color background;

  /// 侧栏、底栏等外框。
  final Color sidebar;

  /// 卡片（「继续」卡片、分组卡片）。
  final Color card;

  /// 输入框底。
  final Color field;

  /// 选中底（侧栏、导航、源图块）。
  final Color selected;
  final Color divider;
  final Color text;
  final Color textSecondary;
  final Color accent;

  /// 强调色上的文字与图标。
  final Color onAccent;

  /// 封面的 1px 内描边，避免浅色封面融进背景。
  final Color coverHairline;
  final bool highContrast;

  Color get focusColor => highContrast ? text : accent;
  double get focusWidth => highContrast ? 3 : 2;

  static AppColors of(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return theme.extension<AppColors>() ??
        AppColors.resolve(
          theme.brightness,
          AccentColor.blue,
        ).copyWith(accent: scheme.primary, onAccent: scheme.onPrimary);
  }

  @override
  AppColors copyWith({
    Color? background,
    Color? sidebar,
    Color? card,
    Color? field,
    Color? selected,
    Color? divider,
    Color? text,
    Color? textSecondary,
    Color? accent,
    Color? onAccent,
    Color? coverHairline,
    bool? highContrast,
  }) => AppColors(
    background: background ?? this.background,
    sidebar: sidebar ?? this.sidebar,
    card: card ?? this.card,
    field: field ?? this.field,
    selected: selected ?? this.selected,
    divider: divider ?? this.divider,
    text: text ?? this.text,
    textSecondary: textSecondary ?? this.textSecondary,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    coverHairline: coverHairline ?? this.coverHairline,
    highContrast: highContrast ?? this.highContrast,
  );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      background: mix(background, other.background),
      sidebar: mix(sidebar, other.sidebar),
      card: mix(card, other.card),
      field: mix(field, other.field),
      selected: mix(selected, other.selected),
      divider: mix(divider, other.divider),
      text: mix(text, other.text),
      textSecondary: mix(textSecondary, other.textSecondary),
      accent: mix(accent, other.accent),
      onAccent: mix(onAccent, other.onAccent),
      coverHairline: mix(coverHairline, other.coverHairline),
      highContrast: t < 0.5 ? highContrast : other.highContrast,
    );
  }
}

/// 页面内的字号层级（architecture §4.8「字体与字号」）。导航栏标题仍按平台。
@immutable
class AppTypography extends ThemeExtension<AppTypography> {
  const AppTypography({
    this.display,
    required this.pageTitle,
    required this.groupTitle,
    required this.coverTitle,
    required this.body,
    required this.caption,
    this._sectionTitle,
    this._supporting,
  });

  factory AppTypography.from(AppColors colors) => AppTypography(
    pageTitle: TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w700,
      height: 1.3,
      color: colors.text,
    ),
    groupTitle: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      height: 1.4,
      color: colors.text,
    ),
    coverTitle: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      height: 1.35,
      color: colors.text,
    ),
    body: TextStyle(fontSize: 14, height: 1.6, color: colors.text),
    caption: TextStyle(fontSize: 12, height: 1.4, color: colors.textSecondary),
  );

  final TextStyle? display;

  /// 页面标题。
  final TextStyle pageTitle;

  /// 分组标题：15 粗。
  final TextStyle groupTitle;

  /// 封面下的标题：13 中。
  final TextStyle coverTitle;

  /// 正文：14 常规，行高 1.6。
  final TextStyle body;

  /// 辅助信息：12 次要色。
  final TextStyle caption;

  final TextStyle? _sectionTitle;
  final TextStyle? _supporting;

  /// 页面级区块标题（「继续」）：安卓为 22 Medium，其他平台同 [groupTitle]。
  TextStyle get sectionTitle => _sectionTitle ?? groupTitle;

  /// 列表副文字与元数据：安卓为 13 次要色，其他平台同 [caption]。
  TextStyle get supporting => _supporting ?? caption;

  static AppTypography of(BuildContext context) =>
      Theme.of(context).extension<AppTypography>() ??
      AppTypography.from(AppColors.of(context));

  @override
  AppTypography copyWith({
    TextStyle? display,
    TextStyle? pageTitle,
    TextStyle? groupTitle,
    TextStyle? coverTitle,
    TextStyle? body,
    TextStyle? caption,
    TextStyle? sectionTitle,
    TextStyle? supporting,
  }) => AppTypography(
    display: display ?? this.display,
    pageTitle: pageTitle ?? this.pageTitle,
    groupTitle: groupTitle ?? this.groupTitle,
    coverTitle: coverTitle ?? this.coverTitle,
    body: body ?? this.body,
    caption: caption ?? this.caption,
    sectionTitle: sectionTitle ?? _sectionTitle,
    supporting: supporting ?? _supporting,
  );

  @override
  AppTypography lerp(AppTypography? other, double t) {
    if (other == null) return this;
    return AppTypography(
      display: TextStyle.lerp(display, other.display, t),
      pageTitle: TextStyle.lerp(pageTitle, other.pageTitle, t)!,
      groupTitle: TextStyle.lerp(groupTitle, other.groupTitle, t)!,
      coverTitle: TextStyle.lerp(coverTitle, other.coverTitle, t)!,
      body: TextStyle.lerp(body, other.body, t)!,
      caption: TextStyle.lerp(caption, other.caption, t)!,
      sectionTitle: TextStyle.lerp(_sectionTitle, other._sectionTitle, t),
      supporting: TextStyle.lerp(_supporting, other._supporting, t),
    );
  }
}
