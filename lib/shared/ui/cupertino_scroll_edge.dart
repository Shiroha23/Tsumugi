import 'package:cupertino_native_better/cupertino_native_better.dart'
    show CNScrollEdge, CNScrollEdgeEffect, CNScrollEdgeStyle, PlatformVersion;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

// iOS 26 起的滚动边缘效果（docs/design/ios.md §3.4）：内容从浮着的导航栏、标签栏下面
// 经过时，由系统在边缘模糊、淡出内容。更早的系统导航栏是实底，这里都不起作用。

/// 内容区顶部被浮着的导航栏盖住的高度；导航栏是实底时为 0。
///
/// 滚动视图把 [SliverBarInset] 放在最前面，不滚动的内容用 [CupertinoBelowBar]。
class CupertinoBarInset extends InheritedWidget {
  const CupertinoBarInset({super.key, required this.top, required super.child});

  final double top;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CupertinoBarInset>()?.top ?? 0;

  @override
  bool updateShouldNotify(CupertinoBarInset oldWidget) => top != oldWidget.top;
}

/// 滚动视图最前面的占位，与导航栏一样高。它是固定的：后面停住的搜索框会停在导航栏
/// 下缘；下拉时又跟着内容移动，刷新指示出现在导航栏下面。
class SliverBarInset extends StatelessWidget {
  const SliverBarInset({super.key});

  @override
  // 高度为 0 时也用固定标题：普通的 sliver 会截住下拉的位移，后面的刷新收不到。
  Widget build(BuildContext context) => SliverPersistentHeader(
    pinned: true,
    delegate: _InsetDelegate(CupertinoBarInset.of(context)),
  );
}

class _InsetDelegate extends SliverPersistentHeaderDelegate {
  const _InsetDelegate(this.height);

  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      const IgnorePointer(child: SizedBox.expand());

  @override
  bool shouldRebuild(_InsetDelegate old) => height != old.height;
}

/// 不滚动的内容（空状态、出错提示）整个放在导航栏下面。
class CupertinoBelowBar extends StatelessWidget {
  const CupertinoBelowBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: CupertinoBarInset.of(context)),
    child: CupertinoBarInset(top: 0, child: child),
  );
}

/// 固定在导航栏下面的 [header]（搜索框、分类），[body] 从导航栏与它的下面滚过。
/// 导航栏是实底时就是上下排列。
class CupertinoBarHeader extends StatelessWidget {
  const CupertinoBarHeader({
    super.key,
    required this.header,
    required this.body,
  });

  final Widget header;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final top = CupertinoBarInset.of(context);
    if (top == 0) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(child: body),
        ],
      );
    }
    return CustomMultiChildLayout(
      delegate: _HeaderDelegate(top),
      children: [
        LayoutId(
          id: _Slot.body,
          child: LayoutBuilder(
            builder: (context, constraints) => CupertinoBarInset(
              top: (constraints as _InsetConstraints).top,
              child: _HeaderExtent(extent: constraints.top - top, child: body),
            ),
          ),
        ),
        LayoutId(id: _Slot.header, child: header),
      ],
    );
  }
}

enum _Slot { header, body }

/// 与 Scaffold 的 `extendBodyBehindAppBar` 相同：先排标题，高度经约束传给内容。
class _InsetConstraints extends BoxConstraints {
  _InsetConstraints(Size size, this.top)
    : super.tightFor(width: size.width, height: size.height);

  final double top;

  @override
  bool operator ==(Object other) =>
      super == other && other is _InsetConstraints && other.top == top;

  @override
  int get hashCode => Object.hash(super.hashCode, top);
}

class _HeaderDelegate extends MultiChildLayoutDelegate {
  _HeaderDelegate(this.top);

  final double top;

  @override
  void performLayout(Size size) {
    final header = layoutChild(
      _Slot.header,
      BoxConstraints.tightFor(width: size.width),
    );
    layoutChild(_Slot.body, _InsetConstraints(size, top + header.height));
    positionChild(_Slot.header, Offset(0, top));
  }

  @override
  bool shouldRelayout(_HeaderDelegate old) => top != old.top;
}

/// 停在导航栏下面的内容（[CupertinoBarHeader]、停住的搜索框）让顶部的效果加高 [extent]。
class _HeaderExtent extends StatefulWidget {
  const _HeaderExtent({required this.extent, required this.child});

  final double extent;
  final Widget child;

  @override
  State<_HeaderExtent> createState() => _HeaderExtentState();
}

class _HeaderExtentState extends State<_HeaderExtent> {
  _CupertinoScrollEdgesState? _edges;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _edges = context.findAncestorStateOfType<_CupertinoScrollEdgesState>();
    _report();
  }

  @override
  void didUpdateWidget(_HeaderExtent old) {
    super.didUpdateWidget(old);
    if (old.extent != widget.extent) _report();
  }

  void _report() {
    final edges = _edges;
    final extent = widget.extent;
    // 在排版途中得到，下一帧再改效果的高度。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || edges == null || !edges.mounted) return;
      edges
        .._headerOwner = this
        .._header.value = extent;
    });
  }

  @override
  void dispose() {
    final edges = _edges;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 已经换成别的标题时不动。
      if (edges == null || !edges.mounted || edges._headerOwner != this) return;
      edges._header.value = 0;
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 列表里停住的标题（搜索框）：停住时顶部的效果盖到它的下缘。
class CupertinoPinnedExtent extends StatelessWidget {
  const CupertinoPinnedExtent({
    super.key,
    required this.extent,
    required this.child,
  });

  final double extent;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _HeaderExtent(extent: extent, child: child);
}

/// 在 [child] 的滚动内容上面放系统的滚动边缘效果，每页一份。顶部盖住导航栏
/// （[CupertinoBarInset]），底部盖住标签栏或主屏指示条的安全区。
///
/// 效果只在内容位于边缘下面时出现，由系统决定样式。
class CupertinoScrollEdges extends StatefulWidget {
  const CupertinoScrollEdges({
    super.key,
    this.enabled = true,
    this.top,
    this.topStart,
    this.style = CNScrollEdgeStyle.automatic,
    this.band,
    required this.child,
  });

  /// iOS 26 的标签栏后面有柔和的渐隐；iOS 27 没有效果，内容直接从玻璃下面经过
  /// （照 iOS 27 的 App Store）。那里的默认样式是不透明的硬边，会把内容盖住。
  static bool get hasBottomEdge => debugIOSVersion != null
      ? debugIOSVersion! < 27
      : (PlatformVersion.iosVersion ?? 26) < 27;

  @visibleForTesting
  static int? debugIOSVersion;

  /// 为 false 时不放效果，但仍记着滚动位置（没有显示的标签）。
  final bool enabled;

  /// 顶部效果的高度，缺省为导航栏的高度。
  final double? top;

  /// 滚过多少才算有内容位于顶部的效果下面，缺省为 0。
  final double Function()? topStart;

  /// 顶部的样式。栏里有不在玻璃上的标题文字时用系统默认（iOS 27 为硬边）；只有玻璃
  /// 控件时用柔和（ios.md §3.4）。
  final CNScrollEdgeStyle style;

  /// 顶部的效果是深色还是浅色，见 [CupertinoBandContent]。
  final ValueNotifier<Brightness?>? band;
  final Widget child;

  @override
  State<CupertinoScrollEdges> createState() => _CupertinoScrollEdgesState();
}

class _CupertinoScrollEdgesState extends State<CupertinoScrollEdges> {
  final _top = ValueNotifier<ScrollMetrics?>(_none);
  final _bottom = ValueNotifier<ScrollMetrics?>(_none);
  final _header = ValueNotifier<double>(0);
  Object? _headerOwner;

  /// 还没有滚动视图时不显示；传 null 的话会一直显示。
  static final _none = FixedScrollMetrics(
    minScrollExtent: 0,
    maxScrollExtent: 0,
    pixels: 0,
    viewportDimension: 0,
    axisDirection: AxisDirection.down,
    devicePixelRatio: 1,
  );

  @override
  void dispose() {
    _top.dispose();
    _bottom.dispose();
    _header.dispose();
    super.dispose();
  }

  bool _update(ScrollMetrics metrics, int depth) {
    if (depth == 0 && metrics.axis == Axis.vertical) {
      final start = widget.topStart?.call() ?? 0;
      _bottom.value = metrics.copyWith();
      _top.value = metrics.copyWith(
        minScrollExtent: metrics.minScrollExtent + start,
      );
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final theme = Theme.of(context);
    final color =
        theme.appBarTheme.backgroundColor ?? theme.scaffoldBackgroundColor;
    final top = widget.top ?? CupertinoBarInset.of(context);
    final bottom = media.padding.bottom;
    return Stack(
      fit: StackFit.expand,
      // iPad 横向滚动的内容可以从侧边栏下面经过。
      clipBehavior: Clip.none,
      children: [
        // 内容变短时没有滚动通知，只有尺寸变化的通知。
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _update(n.metrics, n.depth),
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (n) => _update(n.metrics, n.depth),
            child: widget.child,
          ),
        ),
        if (widget.enabled && top > 0)
          ValueListenableBuilder(
            valueListenable: _header,
            builder: (context, header, _) => CNScrollEdgeEffect(
              key: const ValueKey('scroll-edge-top'),
              height: top + header,
              style: widget.style,
              scrollMetrics: _top,
              backgroundColor: color,
              brightness: theme.brightness,
              onAppearanceChanged: (value) => widget.band?.value = value,
            ),
          ),
        if (widget.enabled && bottom > 0 && CupertinoScrollEdges.hasBottomEdge)
          CNScrollEdgeEffect(
            key: const ValueKey('scroll-edge-bottom'),
            edge: CNScrollEdge.bottom,
            height: bottom,
            // 「降低透明度」时是不透明的底，只盖主屏指示条，不挡标签栏两侧的内容。
            reduceTransparencyHeight: media.viewPadding.bottom,
            scrollMetrics: _bottom,
            backgroundColor: color,
            brightness: theme.brightness,
          ),
      ],
    );
  }
}

/// 深色内容经过时，iOS 26 会把效果变成深色，系统导航栏里的文字随之变成白色。
/// 用 Flutter 画的标题与状态栏在这里跟着变。
class CupertinoBandContent extends StatelessWidget {
  const CupertinoBandContent({
    super.key,
    required this.band,
    required this.child,
  });

  final ValueNotifier<Brightness?> band;
  final Widget child;

  static SystemUiOverlayStyle overlayStyle(
    BuildContext context,
    Brightness? band,
  ) => (band ?? Theme.of(context).brightness) == Brightness.dark
      ? SystemUiOverlayStyle.light
      : SystemUiOverlayStyle.dark;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: band,
    child: child,
    builder: (context, value, child) {
      final color = switch (value) {
        Brightness.dark => Colors.white,
        Brightness.light => Colors.black,
        null => null,
      };
      final own = value == null || value == Theme.of(context).brightness;
      return DefaultTextStyle.merge(
        style: own ? null : TextStyle(color: color),
        child: IconTheme.merge(
          data: own ? const IconThemeData() : IconThemeData(color: color),
          child: child!,
        ),
      );
    },
  );
}

/// 给一页保存顶部效果的深浅。
class CupertinoBandBuilder extends StatefulWidget {
  const CupertinoBandBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, ValueNotifier<Brightness?> band)
  builder;

  @override
  State<CupertinoBandBuilder> createState() => _CupertinoBandBuilderState();
}

class _CupertinoBandBuilderState extends State<CupertinoBandBuilder> {
  final _band = ValueNotifier<Brightness?>(null);

  @override
  void dispose() {
    _band.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _band);
}
