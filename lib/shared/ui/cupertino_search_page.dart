import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:material_ui/material_ui.dart';

import 'adaptive/adaptive.dart';
import 'bold_text.dart';
import 'cupertino_layout.dart';
import 'cupertino_motion.dart';

/// iPhone 标签栏里的搜索页（docs/design/ios.md §4.5）：大标题随内容滚走，搜索框停在
/// 安全区顶部，内容从它下面经过。停住或正在搜索时搜索框是玻璃，其余时候是灰底。
class CupertinoSearchScaffold extends StatefulWidget {
  const CupertinoSearchScaffold({
    super.key,
    required this.title,
    required this.hintText,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
    required this.onCancel,
    required this.canLeave,
    required this.slivers,
  });

  final String title;
  final String hintText;
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSubmitted;

  /// 点 ✕（旧系统是「取消」）：关键词已清空，这里清掉结果。
  final VoidCallback onCancel;

  /// 没有关键词、也没有结果：点别处收起键盘时一并退出搜索。
  final bool Function() canLeave;

  final List<Widget> slivers;

  @override
  State<CupertinoSearchScaffold> createState() =>
      _CupertinoSearchScaffoldState();
}

class _CupertinoSearchScaffoldState extends State<CupertinoSearchScaffold>
    with TickerProviderStateMixin {
  static const _spring = CupertinoSpring(0.5);

  /// 0 为平时，1 为正在搜索。
  late final _search = AnimationController(vsync: this);

  /// 0 为灰底，1 为玻璃。
  late final _glass = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );

  /// 平时大标题占的高度；带着滚动位置开始搜索时，已滚走的部分不算在内。
  double? _shownTitle;
  double _title = 0;
  bool _active = false;
  bool _pinned = false;

  ScrollController get _scroll => PrimaryScrollController.of(context);

  double get _offset =>
      _scroll.positions.length == 1 ? _scroll.position.pixels : 0;

  double get _extent => (_shownTitle ?? _title) * (1 - _search.value);

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(CupertinoSearchScaffold old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_onFocus);
      widget.focusNode.addListener(_onFocus);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocus);
    _search.dispose();
    _glass.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (widget.focusNode.hasFocus) _setActive(true);
  }

  void _setActive(bool value) {
    if (_active == value) return;
    setState(() {
      _active = value;
      if (value) {
        // 已滚走的标题直接去掉，画面不动。
        final gone = _offset.clamp(0.0, _extent);
        _shownTitle = _title - gone;
        if (gone > 0) _scroll.position.correctBy(-gone);
      } else {
        _shownTitle = null;
        _pinned = false;
        if (_offset > 0) _scroll.jumpTo(0);
      }
    });
    final target = value ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _search.value = target;
    } else {
      _search.animateWith(
        _spring.simulation(
          from: _search.value,
          to: target,
          velocity: _search.velocity,
        ),
      );
    }
    _updateGlass();
  }

  void _cancel() {
    widget.controller.clear();
    widget.focusNode.unfocus();
    widget.onCancel();
    _setActive(false);
  }

  void _onTapOutside() {
    if (widget.focusNode.hasFocus) widget.focusNode.unfocus();
    if (_active && widget.canLeave()) _setActive(false);
  }

  void _updateGlass() {
    final glass = _active || _pinned;
    if (MediaQuery.disableAnimationsOf(context)) {
      _glass.value = glass ? 1 : 0;
    } else if (glass) {
      _glass.forward();
    } else {
      _glass.reverse();
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical || notification.depth != 0) {
      return false;
    }
    final pinned = _offset > 0 && _offset >= _extent;
    if (pinned != _pinned) {
      _pinned = pinned;
      _updateGlass();
    }
    if (notification is ScrollEndNotification) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _settle());
    }
    return false;
  }

  /// 松手时大标题停在半途，归到较近的一端（§3.2）。
  void _settle() {
    if (!mounted || _scroll.positions.length != 1) return;
    final position = _scroll.position;
    final extent = _extent;
    if (_search.isAnimating ||
        position.isScrollingNotifier.value ||
        position.pixels <= 0 ||
        position.pixels >= extent) {
      return;
    }
    final target =
        position.pixels < extent / 2 || position.maxScrollExtent < extent
        ? 0.0
        : extent;
    if (MediaQuery.disableAnimationsOf(context)) {
      position.jumpTo(target);
    } else {
      position.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final native = AppNativeControls.of(context);
    final safeTop = MediaQuery.paddingOf(context).top;
    final insets = cupertinoPageInsets(context);
    // 与 CupertinoLargeTitlePage 相同。
    final titleScaler = MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: 60 / 34);
    final titleHeight = titleScaler.scale(34) * 41 / 34;
    _title = titleHeight + 8;
    final fieldHeight = math.max(
      44.0,
      MediaQuery.textScalerOf(context).scale(17) * 22 / 17 + 22,
    );
    final background =
        theme.appBarTheme.backgroundColor ?? theme.scaffoldBackgroundColor;

    final title = Semantics(
      header: true,
      child: Text(
        widget.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textScaler: titleScaler,
        style: theme.textTheme.titleLarge?.copyWith(
          fontSize: 34,
          height: 41 / 34,
          letterSpacing: 0,
          fontWeight: systemWeight(context, FontWeight.w700),
          color: theme.colorScheme.onSurface,
        ),
      ),
    );

    final cancel = native
        ? Padding(
            padding: const EdgeInsets.only(left: 10),
            child: SizedBox.square(
              dimension: 44,
              child: CupertinoGlassSurface(
                radius: 22,
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: _cancel,
                  child: AppIcon(
                    Icons.close_rounded,
                    size: 20,
                    semanticLabel: '取消',
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          )
        : CupertinoButton(
            padding: const EdgeInsets.only(left: 10),
            onPressed: _cancel,
            child: const Text('取消', maxLines: 1),
          );

    return Scaffold(
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: CustomScrollView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(child: SizedBox(height: safeTop)),
                  SliverToBoxAdapter(
                    child: AnimatedBuilder(
                      animation: _search,
                      builder: (context, child) => ExcludeSemantics(
                        excluding: _active,
                        child: SizedBox(
                          height: _extent,
                          child: ClipRect(
                            child: OverflowBox(
                              alignment: Alignment.bottomLeft,
                              minHeight: _title,
                              maxHeight: _title,
                              child: Opacity(
                                opacity: (1 - _search.value).clamp(0, 1),
                                child: child,
                              ),
                            ),
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: insets,
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: title,
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(child: SizedBox(height: fieldHeight)),
                  ...widget.slivers,
                ],
              ),
            ),
          ),
          // 内容经过状态栏与搜索框时的底：iOS 26 起是渐隐，旧系统是实底。
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: safeTop + fieldHeight + (native ? 0 : 8),
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge([_scroll, _search]),
                builder: (context, child) => _offset > 0 && _offset >= _extent
                    ? child!
                    : const SizedBox.shrink(),
                child: DecoratedBox(
                  key: const ValueKey('search-edge'),
                  decoration: BoxDecoration(
                    color: native ? null : background,
                    gradient: native
                        ? LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              background.withValues(alpha: .9),
                              background.withValues(alpha: .7),
                              background.withValues(alpha: 0),
                            ],
                            stops: [0, safeTop / (safeTop + fieldHeight), 1],
                          )
                        : null,
                  ),
                ),
              ),
            ),
          ),
          AnimatedBuilder(
            animation: Listenable.merge([_scroll, _search, _glass]),
            builder: (context, _) {
              final extent = _extent;
              final t = _search.value.clamp(0.0, 1.0);
              return Positioned(
                top:
                    safeTop + (extent <= 0 ? 0 : math.max(0, extent - _offset)),
                left: insets.left,
                right: insets.right,
                height: fieldHeight,
                // iPhone 的键盘没有收起键，又盖住标签栏：点别处收起。
                child: TapRegion(
                  onTapOutside: (_) => _onTapOutside(),
                  child: Row(
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // 玻璃一直在最下面，灰底在它上面淡入淡出。
                            if (native && _glass.value > 0)
                              CupertinoGlassSurface(
                                key: const ValueKey('search-glass'),
                                radius: 22,
                                child: const SizedBox.expand(),
                              ),
                            CupertinoSearchField(
                              key: const ValueKey('search-field'),
                              controller: widget.controller,
                              focusNode: widget.focusNode,
                              onSubmitted: (_) => widget.onSubmitted(),
                              hintText: widget.hintText,
                              fill: native ? 1 - _glass.value : 1,
                            ),
                          ],
                        ),
                      ),
                      if (_active || t > 0)
                        Align(
                          alignment: Alignment.centerRight,
                          widthFactor: t,
                          child: IgnorePointer(
                            ignoring: !_active,
                            child: Opacity(
                              // 前一半输入框还没让开。
                              opacity: (t * 2 - 1).clamp(0, 1),
                              child: cancel,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
