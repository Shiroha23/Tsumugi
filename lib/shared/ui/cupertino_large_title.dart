import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive/adaptive.dart';
import '../theme/app_tokens.dart';
import 'bold_text.dart';
import 'cupertino_layout.dart';
import 'cupertino_scroll_edge.dart';

/// 大标题页面里，内容区顶部在屏幕上的位置（标题展开时），供空状态按屏幕位置摆放。
class CupertinoContentTop extends InheritedWidget {
  const CupertinoContentTop({
    super.key,
    required this.top,
    required super.child,
  });

  final double top;

  static double? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CupertinoContentTop>()?.top;

  @override
  bool updateShouldNotify(CupertinoContentTop oldWidget) =>
      top != oldWidget.top;
}

/// iPad 上导航栏的样子（docs/design/ios.md §3.3）：按钮由页面排好，行内标题可以不居中。
typedef CupertinoPadTitleBar = ({
  double height,
  double start,
  double inlineStart,
  double inlineEnd,
  Alignment inlineAlignment,
  Widget bar,
});

/// iPhone 的大标题页面（docs/design/ios.md §3.2）：大标题随内容滚走后由中间的
/// 小标题接替。右侧有按钮时与按钮同一行，没有按钮的根页不留导航栏那一行。
///
/// iOS 26 起内容从收起后的导航栏下面滚过（ios.md §3.4），[body] 按 [CupertinoBarInset]
/// 让出顶部。
///
/// [body] 里的竖向滚动视图要用 [PrimaryScrollController]（不自带控制器即可）。
class CupertinoLargeTitlePage extends StatefulWidget {
  const CupertinoLargeTitlePage({
    super.key,
    required this.title,
    this.leading,
    this.items = const [],
    this.pad,
    required this.band,
    this.floatingActionButton,
    required this.body,
  });

  final Widget title;
  final AppBarItem? leading;
  final List<AppBarItem> items;

  /// iPad 用；非空时不用 [leading] 与 [items]。
  final CupertinoPadTitleBar? pad;
  final ValueNotifier<Brightness?> band;
  final Widget? floatingActionButton;
  final Widget body;

  /// 大标题下方的留白；各页再补足到看得见的内容相距 26（ios.md §3.2）。
  static const titleGap = 18.0;

  /// 竖屏手机才有大标题：高度紧凑（横屏）时 UIKit 只显示小标题。
  static bool fits(BuildContext context) =>
      MediaQuery.sizeOf(context).height >= 480;

  @override
  State<CupertinoLargeTitlePage> createState() =>
      _CupertinoLargeTitlePageState();
}

class _CupertinoLargeTitlePageState extends State<CupertinoLargeTitlePage> {
  /// iOS 26 以前导航栏的高度；之后见 [NativeBarButtons.barHeight]。
  static const _barHeight = 52.0;

  /// 没有按钮的页收起后只剩一行小标题。
  static const _bareHeight = 44.0;

  /// iOS 26 以前，标题与按钮同一行时收起后比导航栏矮的部分。
  static const _inRowTravel = 4.0;

  final _nested = GlobalKey<NestedScrollViewState>();

  /// 内容下拉超出顶部的距离，大标题跟着往下走。
  final _pulled = ValueNotifier<double>(0);
  double _range = 0;

  @override
  void dispose() {
    _pulled.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollUpdateNotification notification) {
    final metrics = notification.metrics;
    // 嵌套滚动里回弹的是内容（深度 1），标题所在的外层不动。
    if (notification.depth == 1 && metrics.axis == Axis.vertical) {
      _pulled.value = math.max(0, metrics.minScrollExtent - metrics.pixels);
    }
    return false;
  }

  /// 内容在标题收起后的可视高度里放不下的长度，加上标题让出的高度；
  /// 不大于 0 表示标题展开时内容也全部看得见。
  double _overflow(ScrollController inner) {
    if (inner.positions.length != 1) return 0;
    RenderViewport? viewport;
    void find(RenderObject object) {
      if (viewport != null) return;
      if (object is RenderViewport) {
        viewport = object;
      } else {
        object.visitChildren(find);
      }
    }

    final position = inner.position;
    if (position.maxScrollExtent > 0) return position.maxScrollExtent + _range;
    position.context.storageContext.findRenderObject()?.visitChildren(find);
    final render = viewport;
    if (render == null) return 0;
    var extent = 0.0;
    for (
      var sliver = render.firstChild;
      sliver != null;
      sliver = render.childAfter(sliver)
    ) {
      extent += sliver is RenderSliverFillRemaining
          ? sliver.child?.getMaxIntrinsicHeight(render.size.width) ?? 0
          : sliver.geometry?.scrollExtent ?? 0;
    }
    return extent - (position.viewportDimension - _range);
  }

  /// 松手后停在两端之一；内容不满一屏时回到展开。
  void _settle() {
    final state = _nested.currentState;
    if (!mounted || state == null || !state.outerController.hasClients) return;
    final outer = state.outerController.position;
    if (outer.isScrollingNotifier.value || outer.pixels <= 0) return;
    final fits = _overflow(state.innerController) <= 0;
    if (!fits && outer.pixels >= _range) return;
    final target = fits || outer.pixels < _range / 2 ? 0.0 : _range;
    if (MediaQuery.disableAnimationsOf(context)) {
      state.outerController.jumpTo(target);
    } else {
      state.outerController.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  bool _onScrollEnd(ScrollEndNotification notification) {
    if (notification.metrics.axis == Axis.vertical) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _settle());
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final native = AppNativeControls.of(context);
    final safeTop = MediaQuery.paddingOf(context).top;
    final pad = widget.pad;
    final bare = pad == null && widget.leading == null && widget.items.isEmpty;
    // 大标题最大 60（HIG「Typography」AX5 的 Large Title）。
    final scaler = MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: 60 / 34);
    final textHeight = scaler.scale(34) * 41 / 34;
    final inRow = pad == null && widget.leading == null && !bare;
    // 按钮与小标题所在的一行，和整个导航栏的高度。
    final row = native || pad != null ? NativeBarButtons.rowHeight : _barHeight;
    final bar =
        pad?.height ?? (native ? NativeBarButtons.barHeight : _barHeight);
    final titleTop =
        safeTop +
        (inRow
            ? math.max(0, (row - textHeight) / 2)
            : bare
            ? 0
            : bar);
    final collapsed =
        safeTop +
        (inRow
            ? (native ? bar : bar - _inRowTravel)
            : bare
            ? _bareHeight
            : bar);
    final expanded = titleTop + textHeight + CupertinoLargeTitlePage.titleGap;
    _range = expanded - collapsed;
    return Scaffold(
      floatingActionButton: widget.floatingActionButton,
      body: Stack(
        children: [
          NotificationListener<ScrollEndNotification>(
            onNotification: _onScrollEnd,
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: _onScroll,
              child: NestedScrollView(
                key: _nested,
                // 点状态栏时 Scaffold 用这个控制器回到顶部。
                controller: PrimaryScrollController.maybeOf(context),
                headerSliverBuilder: (context, _) {
                  final header = SliverPersistentHeader(
                    pinned: true,
                    delegate: _TitleDelegate(
                      title: widget.title,
                      // 与按钮同一行时属于导航栏，和按钮一样不动。
                      pulled: inRow ? null : _pulled,
                      collapsed: collapsed,
                      expanded: expanded,
                      titleTop: titleTop,
                      safeTop: safeTop,
                      scaler: scaler,
                      barHeight: bare ? _bareHeight : row,
                      start: pad?.start ?? 0,
                      inline: pad == null
                          ? null
                          : (
                              start: pad.inlineStart,
                              end: pad.inlineEnd,
                              alignment: pad.inlineAlignment,
                            ),
                      side: _side(context, native),
                      titleEnd: inRow ? _side(context, native) : null,
                      color: native
                          ? Colors.transparent
                          : Theme.of(context).appBarTheme.backgroundColor,
                    ),
                  );
                  // 收起后的导航栏不占内容的位置，内容排在它下面。
                  return [
                    native
                        ? SliverOverlapAbsorber(
                            handle:
                                NestedScrollView.sliverOverlapAbsorberHandleFor(
                                  context,
                                ),
                            sliver: header,
                          )
                        : header,
                  ];
                },
                body: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: CupertinoContentTop(
                    top: expanded,
                    child: Padding(
                      padding: EdgeInsets.only(left: pad?.start ?? 0),
                      child: native
                          ? CupertinoBarInset(
                              top: collapsed,
                              child: CupertinoBandScope(
                                band: widget.band,
                                child: CupertinoScrollEdges(child: widget.body),
                              ),
                            )
                          : widget.body,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // 按钮不随内容滚动，放在滚动区之外：系统控件移动时要重新合成。
          if (pad != null)
            Positioned(top: 0, left: 0, right: 0, child: pad.bar)
          else if (!bare)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: native
                  ? NativeBarButtons(
                      leading: widget.leading,
                      items: widget.items,
                      toolbarHeight: row,
                    )
                  : Padding(
                      padding: EdgeInsets.fromLTRB(4, safeTop, 4, 0),
                      child: SizedBox(
                        height: _barHeight,
                        child: Row(
                          children: [
                            if (widget.leading case final leading?)
                              CupertinoBarButton(leading),
                            const Spacer(),
                            for (final item in widget.items)
                              CupertinoBarButton(item),
                          ],
                        ),
                      ),
                    ),
            ),
        ],
      ),
    );
  }

  /// 小标题居中，两侧各让出较宽一侧按钮的宽度。
  double _side(BuildContext context, bool native) => math.max(
    widget.leading == null ? 16 : NativeBarButtons.leadingWidth,
    native
        ? NativeBarButtons.trailingWidth(context, widget.items)
        : CupertinoBarButton.rowWidth(context, widget.items) + 12,
  );
}

class _TitleDelegate extends SliverPersistentHeaderDelegate {
  const _TitleDelegate({
    required this.title,
    required this.pulled,
    required this.collapsed,
    required this.expanded,
    required this.titleTop,
    required this.safeTop,
    required this.scaler,
    required this.barHeight,
    required this.start,
    required this.inline,
    required this.side,
    required this.titleEnd,
    required this.color,
  });

  final Widget title;
  final ValueListenable<double>? pulled;
  final double collapsed;
  final double expanded;
  final double titleTop;
  final double safeTop;
  final TextScaler scaler;
  final double barHeight;

  /// 内容左边让给 iPad 侧边栏的宽度。
  final double start;

  /// iPad 行内标题的位置；为 null 时居中，两侧各让出 [side]。
  final ({double start, double end, Alignment alignment})? inline;
  final double side;

  /// 大标题右侧给同一行的按钮留出的宽度。
  final double? titleEnd;
  final Color? color;

  @override
  double get minExtent => collapsed;

  @override
  double get maxExtent => expanded;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    final theme = Theme.of(context);
    final range = expanded - collapsed;
    // 标题下方是留白：字被遮住就换成小标题。
    final pad = this.inline;
    final inline =
        shrinkOffset >=
        math.max(range - CupertinoLargeTitlePage.titleGap, range / 2);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    Widget text(double size, double height, FontWeight weight, Widget child) =>
        Semantics(
          header: true,
          child: DefaultTextStyle.merge(
            style: theme.textTheme.titleLarge?.copyWith(
              fontSize: size,
              height: height / size,
              letterSpacing: appleTracking(context, size),
              fontWeight: systemWeight(context, weight),
              color: theme.colorScheme.onSurface,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            child: child,
          ),
        );
    return ColoredBox(
      color: color ?? theme.scaffoldBackgroundColor,
      child: Stack(
        children: [
          Positioned(
            top: titleTop,
            left: 0,
            right: 0,
            bottom: 0,
            child: _PulledTitle(
              pulled: pulled,
              height: expanded - titleTop,
              start: start + cupertinoPageInsets(context).left,
              child: OverflowBox(
                alignment: Alignment.bottomLeft,
                minHeight: expanded - titleTop,
                maxHeight: expanded - titleTop,
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    excluding: inline,
                    child: AnimatedOpacity(
                      opacity: inline ? 0 : 1,
                      duration: duration,
                      child: Padding(
                        padding:
                            cupertinoPageInsets(context)
                                .copyWith(right: titleEnd) +
                            EdgeInsets.only(left: start),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: MediaQuery(
                            data: MediaQuery.of(context)
                                .copyWith(textScaler: scaler),
                            child: text(34, 41, FontWeight.w700, title),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: safeTop,
            left: pad?.start ?? side,
            right: pad?.end ?? side,
            height: barHeight,
            child: IgnorePointer(
              child: AnimatedSwitcher(
                duration: duration,
                child: inline
                    ? Align(
                        key: const ValueKey('inline-title'),
                        alignment: pad?.alignment ?? Alignment.center,
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.3,
                          child: pad == null
                              ? text(17, 22, FontWeight.w600, title)
                              : text(15, 20, FontWeight.w600, title),
                        ),
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_TitleDelegate old) => true;
}

/// 下拉 [pulled] 时大标题的放大倍数，[height] 为展开时标题一行的高度（ios.md §3.2）。
double cupertinoPulledTitleScale(double pulled, double height) =>
    (1 + 0.03 * pulled / height).clamp(1, 1.1);

/// 下拉时大标题跟着内容往下走并略微放大；向上滚走时裁在导航栏下。
class _PulledTitle extends StatelessWidget {
  const _PulledTitle({
    required this.pulled,
    required this.height,
    required this.start,
    required this.child,
  });

  /// 为 null 时标题不动。
  final ValueListenable<double>? pulled;

  /// 展开时标题一行的高度。
  final double height;

  /// 放大时不动的左边。
  final double start;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: pulled ?? const AlwaysStoppedAnimation(0.0),
    child: child,
    builder: (context, pulled, child) {
      final scale = cupertinoPulledTitleScale(pulled, height);
      return ClipRect(
        clipBehavior: pulled > 0 ? Clip.none : Clip.hardEdge,
        child: Transform.translate(
          offset: Offset(0, pulled),
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.bottomLeft,
            // 以字的左下角为准，不含下方的留白。
            origin: Offset(start, -CupertinoLargeTitlePage.titleGap),
            child: child,
          ),
        ),
      );
    },
  );
}
