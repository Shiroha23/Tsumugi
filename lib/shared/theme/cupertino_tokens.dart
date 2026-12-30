import 'package:cupertino_ui/cupertino_ui.dart';

/// iOS 系统字体的本名（docs/design/ios.md §1.3）。
///
/// Flutter 默认的 `CupertinoSystemText` 画出来相同，但「粗体文字」开启时 iOS 只加粗它的
/// 英文与数字，中文不变；用本名时一起加粗。
const appleSystemFont = '.AppleSystemUIFont';

/// iOS 的系统颜色（docs/design/ios.md §1.1）。用 `resolveFrom(context)` 取当前外观的值，
/// 明暗、增强对比度与弹出层的提升背景都会跟着变。
///
/// `cupertino_ui` 1.1.8 的 `systemBlue` 等仍是 HIG 2025-06-09 更新前的值，
/// 这里按 HIG「Color」规格表重新声明。灰阶、文字与背景色两者一致，直接用
/// `CupertinoColors`。
abstract final class AppleColors {
  static const blue = CupertinoDynamicColor.withBrightnessAndContrast(
    debugLabel: 'blue',
    color: Color(0xFF0088FF),
    darkColor: Color(0xFF0091FF),
    highContrastColor: Color(0xFF1E6EF4),
    darkHighContrastColor: Color(0xFF5CB8FF),
  );
  static const green = CupertinoDynamicColor.withBrightnessAndContrast(
    debugLabel: 'green',
    color: Color(0xFF34C759),
    darkColor: Color(0xFF30D158),
    highContrastColor: Color(0xFF008932),
    darkHighContrastColor: Color(0xFF4AD968),
  );
  static const red = CupertinoDynamicColor.withBrightnessAndContrast(
    debugLabel: 'red',
    color: Color(0xFFFF383C),
    darkColor: Color(0xFFFF4245),
    highContrastColor: Color(0xFFE9152D),
    darkHighContrastColor: Color(0xFFFF6165),
  );
  static const orange = CupertinoDynamicColor.withBrightnessAndContrast(
    debugLabel: 'orange',
    color: Color(0xFFFF8D28),
    darkColor: Color(0xFFFF9230),
    highContrastColor: Color(0xFFC55300),
    darkHighContrastColor: Color(0xFFFFA056),
  );
  static const indigo = CupertinoDynamicColor.withBrightnessAndContrast(
    debugLabel: 'indigo',
    color: Color(0xFF6155F5),
    darkColor: Color(0xFF6D7CFF),
    highContrastColor: Color(0xFF564ADE),
    darkHighContrastColor: Color(0xFFA7AAFF),
  );
  static const mint = CupertinoDynamicColor.withBrightnessAndContrast(
    debugLabel: 'mint',
    color: Color(0xFF00C8B3),
    darkColor: Color(0xFF00DAC3),
    highContrastColor: Color(0xFF008575),
    darkHighContrastColor: Color(0xFF54DFCB),
  );

  /// 次要文字。默认是 `secondaryLabel`，深色的不透明度照 iOS 27 为 70%（`cupertino_ui` 是
  /// 60%）；增强对比度时改用 systemGray 的对应值，
  /// 因为 `cupertino_ui` 的高对比度 `secondaryLabel` 在分组背景上不到 4.5 : 1（§8）。
  static final secondaryLabel = CupertinoDynamicColor.withBrightnessAndContrast(
    debugLabel: 'secondaryLabel',
    color: CupertinoColors.secondaryLabel.color,
    darkColor: const Color(0xB3EBEBF5),
    highContrastColor: CupertinoColors.systemGrey.highContrastColor,
    darkHighContrastColor: CupertinoColors.systemGrey.darkHighContrastColor,
  );

  /// 列表分隔线：iOS 27 比 `CupertinoColors.separator` 浅。增强对比度时仍用后者。
  static final divider = CupertinoDynamicColor.withBrightnessAndContrast(
    debugLabel: 'divider',
    color: const Color(0xFFE6E6E6),
    darkColor: const Color(0xFF363638),
    highContrastColor: CupertinoColors.separator.highContrastColor,
    darkHighContrastColor: CupertinoColors.separator.darkHighContrastColor,
  );

  /// 系统蓝、红等颜色上的文字与图标。深色外观开启增强对比度时这些颜色变浅，
  /// 白字只有 2.15 : 1，改用黑色（§8）。
  static Color onColor(Brightness brightness, {required bool highContrast}) =>
      highContrast && brightness == Brightness.dark
      ? CupertinoColors.black
      : CupertinoColors.white;

  /// 生成主题时还没有 context，按外观直接取值。
  static Color resolve(
    CupertinoDynamicColor color,
    Brightness brightness, {
    bool highContrast = false,
  }) => switch ((brightness, highContrast)) {
    (Brightness.light, false) => color.color,
    (Brightness.dark, false) => color.darkColor,
    (Brightness.light, true) => color.highContrastColor,
    (Brightness.dark, true) => color.darkHighContrastColor,
  };
}
