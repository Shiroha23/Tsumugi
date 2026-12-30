import 'package:flutter/widgets.dart';

/// iPad 布局（docs/design/ios.md §3.3）。只有 iOS 的 iPad 外壳提供；
/// 手机布局、其他平台与外壳之外的全屏页取到 null。
class CupertinoPadScope extends InheritedWidget {
  const CupertinoPadScope({
    super.key,
    required this.sidebar,
    required this.inset,
    required this.tabsWidth,
    required super.child,
  });

  /// 侧边栏与内容并排。为 false 时顶部是标签栏（或侧边栏正浮在内容上）。
  final bool sidebar;

  /// 内容左侧让给侧边栏的宽度，切换时逐帧变化。
  final double inset;

  /// 顶部标签栏的宽度，标题与按钮不能放到它的位置。
  final double tabsWidth;

  /// 侧边栏的宽度，内容从这里开始。
  static const contentStart = 320.0;

  /// 按钮占上面 44，下面留 10，与 iPhone 相同。
  static const barHeight = 54.0;

  /// 导航栏按钮到窗口边（或侧边栏）的距离。
  static const barEdge = 10.0;

  /// 顶部标签栏左侧「展开侧边栏」按钮连同间距的宽度。
  static const toggleExtent = 44.0 + 12;

  static CupertinoPadScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CupertinoPadScope>();

  /// iPhone 横屏的宽度也超过 600，但高度不到 480。
  static bool fits(Size window) => window.width >= 600 && window.height >= 480;

  static bool tiles(Size window) => window.width >= contentStart + 600;

  @override
  bool updateShouldNotify(CupertinoPadScope oldWidget) =>
      sidebar != oldWidget.sidebar ||
      inset != oldWidget.inset ||
      tabsWidth != oldWidget.tabsWidth;
}

/// 横向滚动的一行：可视区向左延伸到侧边栏下方，滑出的卡片从侧边栏下穿过（§5.24）。
/// [builder] 的参数是多出的宽度，要加进起始内边距。
class CupertinoPadBleed extends StatelessWidget {
  const CupertinoPadBleed({super.key, required this.builder});

  final Widget Function(BuildContext context, double start) builder;

  @override
  Widget build(BuildContext context) {
    final scope = CupertinoPadScope.of(context);
    if (scope == null) return builder(context, 0);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth + scope.inset;
        return OverflowBox(
          alignment: Alignment.centerRight,
          minWidth: width,
          maxWidth: width,
          child: builder(context, scope.inset),
        );
      },
    );
  }
}

/// 页面的纵向滚动视图不裁剪左侧，好让 [CupertinoPadBleed] 的内容露出来。
Clip cupertinoPadClip(BuildContext context) =>
    CupertinoPadScope.of(context) == null ? Clip.hardEdge : Clip.none;
