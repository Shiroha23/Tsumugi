import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoColors;
import 'package:material_ui/material_ui.dart';

import 'adaptive/adaptive.dart';
import 'cupertino_motion.dart';
import 'cupertino_layout.dart';
import 'cupertino_pad.dart';
import '../../l10n/l10n.dart';

/// 搜索框的高度：44，浮在屏幕底部的 48；字号放大时跟着变高。
double cupertinoSearchHeight(BuildContext context, {bool bottom = false}) =>
    math.max(
      bottom ? 48.0 : 44.0,
      MediaQuery.textScalerOf(context).scale(17) * 22 / 17 + 22,
    );

/// 搜索框右侧的 ✕（docs/design/ios.md §4.5）；iOS 26 以前是文字「取消」。
class CupertinoSearchCancel extends StatelessWidget {
  const CupertinoSearchCancel({
    super.key,
    required this.onPressed,
    this.size = 44,
  });

  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) => AppNativeControls.of(context)
      ? Padding(
          padding: const EdgeInsets.only(left: 10),
          child: SizedBox.square(
            dimension: size,
            child: CupertinoGlassSurface(
              radius: size / 2,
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
    this.bottom = false,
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

  /// 浮在屏幕底部（[CupertinoBottomSearch]）。
  final bool bottom;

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
          height: cupertinoSearchHeight(context, bottom: widget.bottom),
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
                        radius: widget.bottom ? 24 : 22,
                        child: const SizedBox.expand(),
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
                      child: CupertinoSearchCancel(
                        onPressed: _onCancel,
                        size: widget.bottom ? 48 : 44,
                      ),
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

/// 筛选本页列表的搜索框（docs/design/ios.md §4.5），交给 [AppPage.listSearch] 放置。
/// 一直是玻璃；iPhone 上正在搜索时右侧有 ✕，iPad 的导航栏里没有。
class CupertinoListSearch extends StatelessWidget {
  const CupertinoListSearch({
    super.key,
    required this.hintText,
    required this.controller,
    this.onChanged,
    this.onSubmitted,
  });

  final String hintText;

  /// 由页面保存：窗口变宽变窄时搜索框换位置，文字要留着。
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => CupertinoSearchBar(
    hintText: hintText,
    controller: controller,
    floating: true,
    bottom: CupertinoPadScope.of(context) == null,
    cancellable: CupertinoPadScope.of(context) == null,
    onChanged: onChanged,
    onSubmitted: onSubmitted,
  );
}

/// iPhone 底部的搜索框：浮在标签栏（没有时为主屏指示条）上方，键盘弹出时在键盘上方。
/// [child] 的底部安全区加高，列表末尾不会被挡住。
///
/// iOS 26 以前没有玻璃：搜索框下面是页面底色，上缘有分隔线。
class CupertinoBottomSearch extends StatefulWidget {
  const CupertinoBottomSearch({
    super.key,
    required this.field,
    this.height,
    this.grouped = false,
    required this.child,
  });

  /// 为 null 时只显示 [child]。
  final Widget? field;

  /// 缺省为搜索框的高度；放工具栏时给出。
  final double? height;

  /// 内容是分组列表：左右与卡片对齐（ios.md §4.2），缺省为页面边距。
  final bool grouped;
  final Widget child;

  /// 与键盘、主屏指示条的距离。标签栏自己上方已有留白，不再另加。
  static const _gap = 8.0;

  /// 没有标签栏时，搜索框离屏幕左、右、下边的距离（iOS 27「设置」）。
  static const _screenGap = 28.0;

  @override
  State<CupertinoBottomSearch> createState() => _CupertinoBottomSearchState();
}

class _CupertinoBottomSearchState extends State<CupertinoBottomSearch>
    with WidgetsBindingObserver {
  double _keyboard = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboard = _keyboardHeight;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // 外层 Scaffold 已经让出键盘，并从 MediaQuery 里去掉了它的高度。
  double get _keyboardHeight {
    final view = View.of(context);
    return view.viewInsets.bottom / view.devicePixelRatio;
  }

  @override
  void didChangeMetrics() {
    final value = _keyboardHeight;
    if (value != _keyboard) setState(() => _keyboard = value);
  }

  @override
  Widget build(BuildContext context) {
    const gap = CupertinoBottomSearch._gap;
    final media = MediaQuery.of(context);
    final native = AppNativeControls.of(context);
    final view = View.of(context);
    final tabBar =
        media.padding.bottom > view.viewPadding.bottom / view.devicePixelRatio;
    // 键盘升起的前 60，从停在底部的位置过渡到键盘上方。
    final raised = (_keyboard / 60).clamp(0.0, 1.0);
    final home = view.viewPadding.bottom / view.devicePixelRatio;
    final screen = native && !tabBar && widget.height == null && home > 0;
    final below = screen
        ? lerpDouble(CupertinoBottomSearch._screenGap - home, gap, raised)!
        : native && tabBar
        ? gap * raised
        : gap;
    final height =
        widget.height ?? cupertinoSearchHeight(context, bottom: true);
    final bottom = media.padding.bottom + below;
    final page = widget.grouped
        ? EdgeInsets.symmetric(
            horizontal: cupertinoGroupInset(media.size.width),
          )
        : cupertinoPageInsets(context);
    final insets = screen
        ? EdgeInsets.lerp(
            const EdgeInsets.symmetric(
              horizontal: CupertinoBottomSearch._screenGap,
            ),
            page,
            raised,
          )!
        : page;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        MediaQuery(
          data: widget.field == null
              ? media
              : media.copyWith(
                  padding: media.padding.copyWith(
                    bottom: bottom + height + (native ? 0 : gap),
                  ),
                ),
          child: widget.child,
        ),
        if (widget.field == null)
          const SizedBox.shrink()
        else if (native)
          Positioned(
            left: insets.left,
            right: insets.right,
            bottom: bottom,
            height: height,
            child: widget.field!,
          )
        else
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                border: Border(
                  top: BorderSide(
                    width: 0,
                    color: CupertinoColors.separator.resolveFrom(context),
                  ),
                ),
              ),
              child: Padding(
                padding: insets.copyWith(top: gap, bottom: bottom),
                child: SizedBox(height: height, child: widget.field),
              ),
            ),
          ),
      ],
    );
  }
}
