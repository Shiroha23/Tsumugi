import 'package:flutter/widgets.dart';

/// 按窗口宽度分的三档布局（architecture §4.7），取代单一的宽屏断点。
enum WindowClass {
  /// < 600：手机竖屏。底部导航栏。
  compact,

  /// 600–839：手机横屏、小平板、窄窗口。侧边导航栏（图标 + 文字）。
  medium,

  /// ≥ 840：Windows、平板横屏。展开的侧栏（含搜索框）。
  expanded;

  static const mediumMinWidth = 600.0;
  static const expandedMinWidth = 840.0;

  static WindowClass fromWidth(double width) => width >= expandedMinWidth
      ? expanded
      : width >= mediumMinWidth
      ? medium
      : compact;

  static WindowClass of(BuildContext context) =>
      fromWidth(MediaQuery.sizeOf(context).width);
}
