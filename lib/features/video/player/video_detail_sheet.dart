import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/cupertino_motion.dart';
import '../../../shared/ui/platform_style.dart';

/// 视频页的详情面板，没有遮罩。安卓铺满 [child] 所在的区域；iOS 是四周留 8 的浮动卡片。
/// 手机从底部升起，平板横屏的右栏从右边滑入。
///
/// 安卓的动画同底部面板（android.md §4.5），iOS 同应用自己升起的页面（ios.md §7）。
/// 「减弱动态效果」下安卓直接出现，iOS 淡入淡出。
///
/// iOS 可以朝来的方向滑动关闭（ios.md §5.20「详情面板」）；安卓只用按钮与系统返回。
class VideoDetailSheet extends StatefulWidget {
  const VideoDetailSheet({
    super.key,
    required this.open,
    this.fromRight = false,
    required this.onClose,
    required this.sheet,
    required this.child,
  });

  final bool open;
  final bool fromRight;

  /// 滑动关闭时调用，由外面把 [open] 改为 false。
  final VoidCallback onClose;
  final WidgetBuilder sheet;

  /// 面板盖住的内容；打开时不接收触摸与焦点，读屏也读不到。
  final Widget child;

  @override
  State<VideoDetailSheet> createState() => _VideoDetailSheetState();
}

class _VideoDetailSheetState extends State<VideoDetailSheet>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    value: widget.open ? 1 : 0,
    // 「减弱动态效果」下的淡入淡出由这里决定时长，不再让框架缩短。
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _scroll = _SheetScrollController(this);

  /// 「减弱动态效果」下跟手的位移（占面板的比例）；其他时候直接改 [_controller]。
  final _shift = ValueNotifier<double>(0);

  bool get _reduced => MediaQuery.disableAnimationsOf(context);

  /// 已被拉开的比例。
  double get _dragged => _reduced ? _shift.value : 1 - _controller.value;

  double get _extent =>
      widget.fromRight ? context.size!.width : context.size!.height;

  void _dragStart() {
    if (widget.open) _controller.stop();
  }

  /// 朝关闭方向移动 [delta]，返回越过打开位置、用不掉的部分。
  double _dragBy(double delta) {
    // 拖到一半时被别的操作关掉：交给关闭动画。
    if (!widget.open) return 0;
    final wanted = _dragged + delta / _extent;
    final value = wanted.clamp(0.0, 1.0);
    if (_reduced) {
      _shift.value = value;
    } else {
      _controller.value = 1 - value;
    }
    return math.min(0, wanted) * _extent;
  }

  /// [velocity] 朝关闭方向为正，单位为每秒的逻辑像素。规则同框架的底部表单。
  void _dragEnd(double velocity) {
    if (!widget.open) return;
    final close = velocity.abs() > 700 ? velocity > 0 : _dragged > 0.5;
    _release = -velocity / _extent;
    if (close) {
      widget.onClose();
    } else {
      _animate();
    }
  }

  /// 松手时 [_controller] 的速度，下一次动画从它接着走。
  double? _release;

  @override
  void didUpdateWidget(VideoDetailSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open != widget.open) _animate();
  }

  void _animate() {
    final target = widget.open ? 1.0 : 0.0;
    final velocity = _release ?? _controller.velocity;
    _release = null;
    if (widget.open) _shift.value = 0;
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    if (MediaQuery.disableAnimationsOf(context)) {
      if (material) {
        _controller.value = target;
      } else {
        _controller.animateTo(target, duration: CupertinoMotion.fade);
      }
      return;
    }
    _controller.animateWith(
      material
          ? SpringSimulation(
              widget.open
                  ? Springs.expressiveDefaultSpatial
                  : Springs.expressiveFastEffects,
              _controller.value,
              target,
              velocity,
              snapToEnd: true,
            )
          : CupertinoMotion.modal.simulation(
              from: _controller.value,
              to: target,
              velocity: velocity,
            ),
    );
  }

  void _dragUpdate(DragUpdateDetails details) => _dragBy(details.primaryDelta!);

  void _dragDone(DragEndDetails details) => _dragEnd(details.primaryVelocity!);

  /// 只是点了一下也会到这里，没有拉开就不用管。
  void _dragCancel() {
    if (_dragged > 0) _dragEnd(0);
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    _shift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    final fade = _reduced && cupertino;
    final right = widget.fromRight;
    _scroll.outer = PrimaryScrollController.maybeOf(context);
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: widget.open,
            child: ExcludeSemantics(
              excluding: widget.open,
              child: widget.child,
            ),
          ),
          AnimatedBuilder(
            animation: Listenable.merge([_controller, _shift]),
            builder: (context, child) {
              final t = _controller.value;
              if (t == 0 && !widget.open) return const SizedBox.shrink();
              final sheet = IgnorePointer(ignoring: !widget.open, child: child);
              final away = fade ? _shift.value : 1 - t;
              final moved = FractionalTranslation(
                translation: right ? Offset(away, 0) : Offset(0, away),
                child: sheet,
              );
              return fade ? Opacity(opacity: t, child: moved) : moved;
            },
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: context.l10n.details,
              child: cupertino
                  ? GestureDetector(
                      key: const ValueKey('video-detail-sheet'),
                      excludeFromSemantics: true,
                      onVerticalDragStart: right ? null : (_) => _dragStart(),
                      onVerticalDragUpdate: right ? null : _dragUpdate,
                      onVerticalDragEnd: right ? null : _dragDone,
                      onVerticalDragCancel: right ? null : _dragCancel,
                      onHorizontalDragStart: right ? (_) => _dragStart() : null,
                      onHorizontalDragUpdate: right ? _dragUpdate : null,
                      onHorizontalDragEnd: right ? _dragDone : null,
                      onHorizontalDragCancel: right ? _dragCancel : null,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: CupertinoFloatingCard(
                          color: Theme.of(context).scaffoldBackgroundColor,
                          child: right
                              ? Builder(builder: widget.sheet)
                              : PrimaryScrollController(
                                  controller: _scroll,
                                  child: Builder(builder: widget.sheet),
                                ),
                        ),
                      ),
                    )
                  : Material(
                      key: const ValueKey('video-detail-sheet'),
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: Builder(builder: widget.sheet),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 面板里的滚动视图用它：停在最上面时往下拉，拖动的是面板。
class _SheetScrollController extends ScrollController {
  _SheetScrollController(this.sheet);

  final _VideoDetailSheetState sheet;

  /// 页面自己的控制器：点状态栏回到顶部要靠它。
  ScrollController? outer;
  final _attached = <ScrollPosition, ScrollController>{};

  @override
  void attach(ScrollPosition position) {
    super.attach(position);
    if (outer case final outer?) {
      outer.attach(position);
      _attached[position] = outer;
    }
  }

  @override
  void detach(ScrollPosition position) {
    _attached.remove(position)?.detach(position);
    super.detach(position);
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _SheetScrollPosition(
    sheet: sheet,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

class _SheetScrollPosition extends ScrollPositionWithSingleContext {
  _SheetScrollPosition({
    required this.sheet,
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  final _VideoDetailSheetState sheet;

  /// 这一次拖动是从最上面开始的。
  bool _fromTop = false;

  /// 这一次拖动正在移动面板。
  bool _moving = false;

  @override
  Drag drag(DragStartDetails details, VoidCallback dragCancelCallback) {
    _fromTop = pixels <= minScrollExtent;
    _moving = false;
    return super.drag(details, dragCancelCallback);
  }

  @override
  void applyUserOffset(double delta) {
    if (!_moving && _fromTop && delta > 0 && pixels <= minScrollExtent) {
      _moving = true;
      sheet._dragStart();
    }
    if (_moving) {
      delta = sheet._dragBy(delta);
      // 推回原位后多出的部分接着滚动内容。
      if (delta == 0) return;
      _moving = false;
    }
    super.applyUserOffset(delta);
  }

  @override
  void goBallistic(double velocity) {
    if (_moving) {
      _moving = false;
      sheet._dragEnd(-velocity);
      velocity = 0;
    }
    super.goBallistic(velocity);
  }
}
