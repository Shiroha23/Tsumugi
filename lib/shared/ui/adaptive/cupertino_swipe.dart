part of 'adaptive.dart';

/// 可以向左轻扫删除的分组行（docs/design/ios.md §6）：露出一个红色胶囊按钮，点它执行；
/// 划过半行直接执行。同一操作还要出现在长按菜单里；读屏时是这一行的自定义操作。
/// [key] 要能区分列表里的各行。
class CupertinoSwipeAction extends StatefulWidget {
  const CupertinoSwipeAction({
    required Key super.key,
    this.label,
    this.enabled = true,
    this.confirm,
    required this.onAction,
    required this.child,
  });

  /// 缺省为「删除」。
  final String? label;

  /// 多选时为 false：不能左滑，读屏也没有这个操作。
  final bool enabled;

  /// 非空时先询问，返回 false 则行滑回原处。
  final Future<bool> Function()? confirm;
  final VoidCallback onAction;
  final Widget child;

  @override
  State<CupertinoSwipeAction> createState() => _CupertinoSwipeActionState();
}

class _CupertinoSwipeActionState extends State<CupertinoSwipeAction>
    with SingleTickerProviderStateMixin {
  /// 按钮 60 × 38，距右边 16、与行相距 10（iOS 27）。
  static const _button = Size(60, 38);

  /// 放不下文字的矮行只有图标，按钮高 44。
  static const _iconOnly = 44.0;
  static const _labelled = 62.0;
  static const _margin = 16.0;
  static const _gap = 10.0;
  static const _reveal = 60 + _margin + _gap;

  /// 行向左移开的距离。
  late final _shift = AnimationController.unbounded(vsync: this, value: 0);

  ScrollPosition? _scroll;

  final _outside = _OutsideTapRecognizer();

  /// 正在询问或正在滑出。
  bool _busy = false;

  /// 滑走时的行高。此后各行补位，补完才执行操作；数据源更新前不占位置。
  double? _gone;

  String get _label => widget.label ?? context.l10n.delete;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scroll?.isScrollingNotifier.removeListener(_close);
    _scroll = Scrollable.maybeOf(context)?.position;
    _scroll?.isScrollingNotifier.addListener(_close);
  }

  @override
  void dispose() {
    _scroll?.isScrollingNotifier.removeListener(_close);
    _shift.dispose();
    _outside.dispose();
    super.dispose();
  }

  Future<void> _slide(double to) async {
    if (MediaQuery.disableAnimationsOf(context)) {
      _shift.value = to;
    } else {
      await _shift.animateTo(
        to,
        duration: CupertinoMotion.delete.settle,
        curve: CupertinoMotion.delete,
      );
    }
  }

  void _close() {
    if (!_busy && _shift.value > 0) _slide(0);
  }

  /// 露出按钮时点别处只收起按钮，不点到下面的内容；滚动照常。
  void _tapOutside(PointerDownEvent event) {
    if (_busy) return;
    _outside.addPointer(event);
    _close();
  }

  void _dragEnd(DragEndDetails details, double sign) {
    if (_busy) return;
    final speed = details.velocity.pixelsPerSecond.dx * sign;
    if (_shift.value > context.size!.width / 2) {
      _delete();
    } else {
      _slide(
        speed > 300 || speed > -300 && _shift.value > _reveal / 2 ? _reveal : 0,
      );
    }
  }

  /// 点按钮或划到底：询问时按钮留在原处，确认后整行滑出。
  Future<void> _delete() async {
    if (_busy) return;
    _busy = true;
    if (widget.confirm case final confirm?) {
      _slide(_reveal);
      final confirmed = await confirm();
      if (!mounted) return;
      if (!confirmed) {
        _busy = false;
        _close();
        return;
      }
    }
    final size = context.size!;
    final still = MediaQuery.disableAnimationsOf(context);
    if (!still) await _slide(size.width);
    if (!mounted) return;
    setState(() => _gone = still ? 0 : size.height);
    if (still) widget.onAction();
  }

  Future<void> _run() async {
    if (await widget.confirm?.call() ?? true) widget.onAction();
  }

  @override
  Widget build(BuildContext context) {
    if (_gone == 0) return const SizedBox.shrink();
    if (_gone case final height?) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: height, end: 0),
        duration: CupertinoMotion.delete.settle,
        curve: CupertinoMotion.delete,
        onEnd: widget.onAction,
        builder: (_, height, _) => SizedBox(height: height),
      );
    }
    final outer = _CupertinoRowActions.maybeOf(context);
    // 从右往左读的语言里整个左右相反。
    final sign = Directionality.of(context) == TextDirection.ltr ? -1.0 : 1.0;
    return _CupertinoRowActions(
      actions: outer != null && outer.actions == null
          ? null
          : {if (widget.enabled) CustomSemanticsAction(label: _label): _run},
      child: AnimatedBuilder(
        animation: _shift,
        child: widget.child,
        builder: (context, child) {
          final shift = _shift.value;
          final open = shift > 0;
          return TapRegion(
            onTapOutside: open ? _tapOutside : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: open ? _close : null,
              onHorizontalDragStart: !widget.enabled
                  ? null
                  : (_) {
                      if (!_busy) _shift.stop();
                    },
              onHorizontalDragUpdate: !widget.enabled
                  ? null
                  : (details) {
                      if (_busy) return;
                      _shift.value = math.max(
                        0,
                        _shift.value + details.primaryDelta! * sign,
                      );
                    },
              onHorizontalDragEnd: !widget.enabled
                  ? null
                  : (details) => _dragEnd(details, sign),
              child: ClipRect(
                child: Stack(
                  children: [
                    if (open) Positioned.fill(child: _action(context, shift)),
                    Transform.translate(
                      offset: Offset(shift * sign, 0),
                      child: _row(context, shift, child!),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// 行滑开时四角变圆，露出按钮时 68 高的行成为胶囊。
  Widget _row(BuildContext context, double shift, Widget child) {
    final open = shift > 0;
    return ClipPath(
      clipBehavior: open ? Clip.antiAlias : Clip.none,
      clipper: ShapeBorderClipper(
        shape: ShapeBorder.lerp(
          const RoundedRectangleBorder(),
          const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(36)),
          ),
          (shift / _reveal).clamp(0, 1),
        )!,
      ),
      child: ColoredBox(
        color: open
            ? c.CupertinoColors.secondarySystemGroupedBackground.resolveFrom(
                context,
              )
            : Colors.transparent,
        child: IgnorePointer(ignoring: open, child: child),
      ),
    );
  }

  Widget _action(BuildContext context, double shift) => ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: _margin),
        child: ExcludeSemantics(
          child: Opacity(
            opacity: (shift / _reveal).clamp(0, 1),
            child: GestureDetector(
              key: const ValueKey('swipe-action'),
              behavior: HitTestBehavior.opaque,
              onTap: _delete,
              child: SizedBox(
                // 继续往左划时按钮跟着变宽。
                width: math.max(_button.width, shift - _margin - _gap),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final labelled = constraints.maxHeight >= _labelled;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 5,
                      children: [
                        Container(
                          height: labelled ? _button.height : _iconOnly,
                          width: double.infinity,
                          alignment: Alignment.center,
                          decoration: ShapeDecoration(
                            color: AppleColors.red.resolveFrom(context),
                            shape: const StadiumBorder(),
                          ),
                          child: AppIcon(
                            Icons.delete_outline,
                            size: 22,
                            color: AppColors.of(context).onAccent,
                          ),
                        ),
                        if (labelled)
                          MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.3,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _label,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 15 / 13,
                                  letterSpacing: appleTracking(context, 13),
                                  fontWeight: systemWeight(
                                    context,
                                    FontWeight.w500,
                                  ),
                                  color: AppColors.of(context).textSecondary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 抬起时抢下这次点击，别的控件就收不到；手指移开超过点击的范围时放弃。
class _OutsideTapRecognizer extends PrimaryPointerGestureRecognizer {
  @override
  void handlePrimaryPointer(PointerEvent event) {
    if (event is PointerUpEvent) {
      resolve(GestureDisposition.accepted);
    } else if (event is PointerCancelEvent) {
      resolve(GestureDisposition.rejected);
    }
  }

  @override
  String get debugDescription => 'swipe outside tap';
}
