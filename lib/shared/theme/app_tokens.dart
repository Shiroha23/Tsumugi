import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoColors, CupertinoDynamicColor;
import 'package:material_ui/material_ui.dart';

import '../ui/platform_style.dart';
import 'cupertino_tokens.dart';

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
      : 10;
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

  /// iOS 的语义色（docs/design/ios.md §1.1）。强调色固定为系统蓝。
  factory AppColors.cupertino(
    Brightness brightness, {
    bool highContrast = false,
  }) {
    Color resolve(CupertinoDynamicColor color) =>
        AppleColors.resolve(color, brightness, highContrast: highContrast);
    return AppColors(
      background: resolve(CupertinoColors.systemBackground),
      sidebar: resolve(CupertinoColors.systemBackground),
      card: resolve(CupertinoColors.secondarySystemBackground),
      field: resolve(CupertinoColors.secondarySystemBackground),
      selected: resolve(CupertinoColors.systemGrey5),
      divider: resolve(AppleColors.divider),
      text: resolve(CupertinoColors.label),
      textSecondary: resolve(AppleColors.secondaryLabel),
      accent: resolve(AppleColors.blue),
      onAccent: AppleColors.onColor(brightness, highContrast: highContrast),
      // iOS 的封面没有描边（§4.3）。
      coverHairline: Colors.transparent,
      highContrast: highContrast,
    );
  }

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
        AppColors.cupertino(theme.brightness)
            .copyWith(accent: scheme.primary, onAccent: scheme.onPrimary);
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

/// HIG「Typography › Tracking values」里 SF Pro 的字距（pt），从 11 号到 34 号。
const _sfTracking = [
  0.06, 0.0, -0.08, -0.15, -0.23, -0.31, -0.43, -0.44, -0.45, -0.45, -0.36, //
  -0.26, -0.10, 0.07, 0.15, 0.22, 0.29, 0.38, 0.40, 0.40, 0.39, 0.41, 0.40, //
  0.40,
];

/// iOS 上字号 [size] 的字距（docs/design/ios.md §1.3），其他平台为 0。
///
/// 系统给 SF Pro 的字距 Flutter 不会加。中文界面取一半：系统的中文没有英文收得紧，
/// 而 Flutter 不能给同一段文字里的中文与英文设不同的字距。
double appleTracking(BuildContext context, double size) {
  if (AppPlatformStyle.of(context) != AppPlatformStyle.cupertino) return 0;
  final sf = _sfTracking[(size.round() - 11).clamp(0, _sfTracking.length - 1)];
  final latin = Localizations.maybeLocaleOf(context)?.languageCode == 'en';
  return latin ? sf : sf / 2;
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

  /// iOS 的 Dynamic Type 文本样式，Large 档（docs/design/ios.md §1.3）。
  /// [weightOf] 用于「粗体文字」。
  /// 字距由 [of] 按语言加上，见 [appleTracking]。
  factory AppTypography.cupertino(
    AppColors colors, {
    FontWeight Function(FontWeight weight)? weightOf,
  }) {
    TextStyle style(
      double size,
      double line, [
      FontWeight weight = FontWeight.w400,
      Color? color,
    ]) => TextStyle(
      fontSize: size,
      height: line / size,
      letterSpacing: 0,
      fontWeight: weightOf?.call(weight) ?? weight,
      color: color ?? colors.text,
    );
    return AppTypography(
      pageTitle: style(22, 28, FontWeight.w700),
      sectionTitle: style(22, 28, FontWeight.w700),
      groupTitle: style(20, 25, FontWeight.w600),
      coverTitle: style(13, 18),
      body: style(15, 20),
      supporting: style(13, 18, FontWeight.w400, colors.textSecondary),
      caption: style(12, 16, FontWeight.w400, colors.textSecondary),
    );
  }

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

  static AppTypography of(BuildContext context) {
    final type =
        Theme.of(context).extension<AppTypography>() ??
        AppTypography.cupertino(AppColors.of(context));
    if (AppPlatformStyle.of(context) != AppPlatformStyle.cupertino) return type;
    TextStyle track(TextStyle style) =>
        style.copyWith(letterSpacing: appleTracking(context, style.fontSize!));
    return AppTypography(
      display: type.display,
      pageTitle: track(type.pageTitle),
      groupTitle: track(type.groupTitle),
      coverTitle: track(type.coverTitle),
      body: track(type.body),
      caption: track(type.caption),
      sectionTitle: track(type.sectionTitle),
      supporting: track(type.supporting),
    );
  }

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
