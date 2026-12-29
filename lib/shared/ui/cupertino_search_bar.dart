import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive/adaptive.dart';
import 'cupertino_motion.dart';
import '../../l10n/l10n.dart';

/// 搜索框的高度：44，字号放大时跟着变高。
double cupertinoSearchHeight(BuildContext context) =>
    math.max(44.0, MediaQuery.textScalerOf(context).scale(17) * 22 / 17 + 22);

/// 搜索框右侧的 ✕（docs/design/ios.md §4.5）；iOS 26 以前是文字「取消」。
class CupertinoSearchCancel extends StatelessWidget {
  const CupertinoSearchCancel({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AppNativeControls.of(context)
      ? Padding(
          padding: const EdgeInsets.only(left: 10),
          child: SizedBox.square(
            dimension: 44,
            child: CupertinoGlassSurface(
              radius: 22,
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: onPressed,
                child: AppIcon(
                  Icons.close_rounded,
                  size: 20,
                  semanticLabel: context.l10n.cancel,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ),
        )
      : CupertinoButton(
          padding: const EdgeInsets.only(left: 10),
          onPressed: onPressed,
          // 放大字号时英文比「取消」长得多，超过这个宽度就缩小，给输入框留出位置。
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 104),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(context.l10n.cancel, maxLines: 1),
            ),
          ),
        );
}

/// 页面里的搜索框（docs/design/ios.md §4.5）：平时灰底；[floating] 或正在搜索时是
/// 玻璃，正在搜索时右侧有 ✕。iOS 26 以前一直是灰底。
class CupertinoSearchBar extends StatefulWidget {
  const CupertinoSearchBar({
    super.key,
    required this.hintText,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.floating = false,
    this.cancellable = true,
    this.onChanged,
    this.onSubmitted,
    this.onCancel,
  });

  final String hintText;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool autofocus;

  /// 浮在内容上，或位于导航栏里。
  final bool floating;

  /// 导航栏里的搜索框用返回按钮退出，不要 ✕。
  final bool cancellable;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// 点 ✕：文字已清空，[onChanged] 已用空字符串调用。
  final VoidCallback? onCancel;

  @override
  State<CupertinoSearchBar> createState() => _CupertinoSearchBarState();
}

class _CupertinoSearchBarState extends State<CupertinoSearchBar>
    with TickerProviderStateMixin {
  static const _spring = CupertinoSpring(0.5);

  TextEditingController? _ownText;
  FocusNode? _ownFocus;

  TextEditingController get _text =>
      widget.controller ?? (_ownText ??= TextEditingController());
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  /// 有焦点或有文字；收起键盘后有文字时仍在搜索。
  late bool _active = _searching;
  late final _cancel = AnimationController(vsync: this, value: _active ? 1 : 0);
  late final _glass = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: _active || widget.floating ? 1 : 0,
  );

  bool get _searching =>
      widget.cancellable && (_focus.hasFocus || _text.text.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _text.addListener(_update);
    _focus.addListener(_update);
  }

  @override
  void didUpdateWidget(CupertinoSearchBar old) {
    super.didUpdateWidget(old);
    assert(
      old.controller == widget.controller && old.focusNode == widget.focusNode,
    );
    if (old.floating != widget.floating) _updateGlass();
  }

  @override
  void dispose() {
    _text.removeListener(_update);
    _focus.removeListener(_update);
    _cancel.dispose();
    _glass.dispose();
    _ownText?.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  void _update() {
    if (_active == _searching) return;
    setState(() => _active = _searching);
    final target = _active ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _cancel.value = target;
    } else {
      _cancel.animateWith(
        _spring.simulation(
          from: _cancel.value,
          to: target,
          velocity: _cancel.velocity,
        ),
      );
    }
    _updateGlass();
  }

  void _updateGlass() {
    final glass = _active || widget.floating;
    if (MediaQuery.disableAnimationsOf(context)) {
      _glass.value = glass ? 1 : 0;
    } else if (glass) {
      _glass.forward();
    } else {
      _glass.reverse();
    }
  }

  void _onCancel() {
    _text.clear();
    _focus.unfocus();
    widget.onChanged?.call('');
    widget.onCancel?.call();
  }

  @override
  Widget build(BuildContext context) {
    final native = AppNativeControls.of(context);
    final bar = AnimatedBuilder(
      animation: Listenable.merge([_cancel, _glass]),
      builder: (context, _) {
        final t = _cancel.value.clamp(0.0, 1.0);
        return SizedBox(
          height: cupertinoSearchHeight(context),
          child: Row(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 玻璃一直在最下面，灰底在它上面淡入淡出。
                    if (native && _glass.value > 0)
                      const CupertinoGlassSurface(
                        key: ValueKey('search-glass'),
                        radius: 22,
                        child: SizedBox.expand(),
                      ),
                    CupertinoSearchField(
                      key: const ValueKey('search-input'),
                      controller: _text,
                      focusNode: _focus,
                      autofocus: widget.autofocus,
                      hintText: widget.hintText,
                      onChanged: widget.onChanged,
                      onSubmitted: widget.onSubmitted,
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
                      child: CupertinoSearchCancel(onPressed: _onCancel),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
    // iPhone 的键盘没有收起键：点别处收起。
    return widget.cancellable
        ? TapRegion(onTapOutside: (_) => _focus.unfocus(), child: bar)
        : bar;
  }
}

/// 列表里的 [CupertinoSearchBar]：滚动到顶部后停住，内容从下面经过。
class CupertinoPinnedSearch extends StatelessWidget {
  const CupertinoPinnedSearch({
    super.key,
    required this.hintText,
    required this.onChanged,
  });

  final String hintText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => SliverPersistentHeader(
    pinned: true,
    delegate: _PinnedSearchDelegate(
      height: cupertinoSearchHeight(context),
      hintText: hintText,
      onChanged: onChanged,
    ),
  );
}

class _PinnedSearchDelegate extends SliverPersistentHeaderDelegate {
  const _PinnedSearchDelegate({
    required this.height,
    required this.hintText,
    required this.onChanged,
  });

  final double height;
  final String hintText;
  final ValueChanged<String> onChanged;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    final pinned = shrinkOffset > 0;
    final background = Theme.of(context).scaffoldBackgroundColor;
    return DecoratedBox(
      // 内容经过时的底：iOS 26 起是渐隐，旧系统是实底。
      decoration: !pinned
          ? const BoxDecoration()
          : AppNativeControls.of(context)
          ? BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  background.withValues(alpha: .7),
                  background.withValues(alpha: 0),
                ],
              ),
            )
          : BoxDecoration(color: background),
      child: _StayPut(
        enabled: pinned,
        child: CupertinoSearchBar(
          hintText: hintText,
          floating: pinned,
          onChanged: onChanged,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_PinnedSearchDelegate old) => true;
}

/// 停住的搜索框本来就看得见；不拦住的话，输入框获得焦点时会让列表滚回
/// 它原来的位置。
class _StayPut extends SingleChildRenderObjectWidget {
  const _StayPut({required this.enabled, required super.child});

  final bool enabled;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderStayPut(enabled);

  @override
  void updateRenderObject(BuildContext context, _RenderStayPut renderObject) =>
      renderObject.enabled = enabled;
}

class _RenderStayPut extends RenderProxyBox {
  _RenderStayPut(this.enabled);

  bool enabled;

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    if (enabled) return;
    super.showOnScreen(
      descendant: descendant,
      rect: rect,
      duration: duration,
      curve: curve,
    );
  }
}
