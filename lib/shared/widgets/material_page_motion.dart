import 'package:material_ui/material_ui.dart';

/// 安卓的页面转场（docs/design/android.md §7）：时长 450 ms、强调曲线，
/// 旧页在前 35% 淡出，新页在其后淡入（MDC `FadeThroughProvider`）。
abstract final class MaterialPageMotion {
  static const duration = Duration(milliseconds: 450);
  static const curve = Curves.easeInOutCubicEmphasized;

  /// 横向共享轴的位移（MDC `mtrl_transition_shared_axis_slide_distance`）。
  static const slideDistance = 30.0;

  /// 顶层页切换时新页的起始缩放（MDC `MaterialFadeThrough`）。
  static const incomingScale = 0.92;

  static final _curved = CurveTween(curve: curve);
  static final outgoingOpacity = Tween(
    begin: 1.0,
    end: 0.0,
  ).chain(CurveTween(curve: const Interval(0, 0.35))).chain(_curved);
  static final incomingOpacity = CurveTween(curve: const Interval(0.35, 1))
      .chain(_curved);
  static final scale = Tween(begin: incomingScale, end: 1.0).chain(_curved);

  static Animatable<double> slide({required double from, required double to}) =>
      Tween(begin: from, end: to).chain(_curved);
}

/// 进入下级页与返回：横向共享轴；系统的预测性返回手势进行时，改用框架自带的
/// 手势转场（页面缩小并跟随手指，松手后完成或回弹）。
class MaterialAxisPageTransitionsBuilder extends PageTransitionsBuilder {
  const MaterialAxisPageTransitionsBuilder();

  static const _gesture = PredictiveBackPageTransitionsBuilder(
    allowSnapshotting: false,
  );

  @override
  Duration get transitionDuration => MaterialPageMotion.duration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _gesture.buildTransitions(
    route,
    context,
    // 手势之外框架会套用它自己的转场，这里给它静止的动画，让它原样显示。
    _GestureAnimation(route, animation, during: true, idle: 1),
    _GestureAnimation(route, secondaryAnimation, during: true, idle: 0),
    _SharedAxis(
      animation: _GestureAnimation(route, animation, during: false, idle: 1),
      secondaryAnimation: _GestureAnimation(
        route,
        secondaryAnimation,
        during: false,
        idle: 0,
      ),
      child: child,
    ),
  );
}

/// 只在返回手势进行时（[during] 为真）或只在没有手势时跟随 [parent]，其余时候停在 [idle]。
class _GestureAnimation extends Animation<double>
    with AnimationWithParentMixin<double> {
  const _GestureAnimation(
    this.route,
    this.parent, {
    required this.during,
    required this.idle,
  });

  final PageRoute<dynamic> route;
  @override
  final Animation<double> parent;
  final bool during;
  final double idle;

  bool get _active => route.popGestureInProgress == during;

  @override
  double get value => _active ? parent.value : idle;

  @override
  AnimationStatus get status => _active
      ? parent.status
      : idle == 1
      ? AnimationStatus.completed
      : AnimationStatus.dismissed;

  // 每次重建都会新建；相等时动画组件不会重新开始。
  @override
  bool operator ==(Object other) =>
      other is _GestureAnimation &&
      other.route == route &&
      other.parent == parent &&
      other.during == during &&
      other.idle == idle;

  @override
  int get hashCode => Object.hash(route, parent, during, idle);
}

class _SharedAxis extends StatelessWidget {
  const _SharedAxis({
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  static const _distance = MaterialPageMotion.slideDistance;

  static Widget _move(
    Animation<double> animation,
    Animatable<double> opacity, {
    required double from,
    required double to,
    required Widget? child,
  }) {
    final slide = MaterialPageMotion.slide(from: from, to: to);
    return FadeTransition(
      opacity: animation.drive(opacity),
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, child) => Transform.translate(
          offset: Offset(slide.evaluate(animation), 0),
          child: child,
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // DualTransitionBuilder 在中途反向时沿原路退回，不会跳变。
    final page = DualTransitionBuilder(
      animation: animation,
      forwardBuilder: (_, animation, child) => _move(
        animation,
        MaterialPageMotion.incomingOpacity,
        from: _distance,
        to: 0,
        child: child,
      ),
      reverseBuilder: (_, animation, child) => _move(
        animation,
        MaterialPageMotion.outgoingOpacity,
        from: 0,
        to: _distance,
        child: child,
      ),
      child: DualTransitionBuilder(
        animation: ReverseAnimation(secondaryAnimation),
        forwardBuilder: (_, animation, child) => _move(
          animation,
          MaterialPageMotion.incomingOpacity,
          from: -_distance,
          to: 0,
          child: child,
        ),
        reverseBuilder: (_, animation, child) => _move(
          animation,
          MaterialPageMotion.outgoingOpacity,
          from: 0,
          to: -_distance,
          child: child,
        ),
        child: child,
      ),
    );
    // 两页都半透明时，由下面的旧页垫上底色，避免露出窗口背景。
    return AnimatedBuilder(
      animation: secondaryAnimation,
      builder: (context, child) => ColoredBox(
        color:
            secondaryAnimation.isAnimating &&
                (ModalRoute.opaqueOf(context) ?? true)
            ? Theme.of(context).colorScheme.surface
            : Colors.transparent,
        child: child,
      ),
      child: page,
    );
  }
}

/// 顶层页之间切换：淡出淡入，新页同时从 0.92 放大到 1。各分支始终保留状态。
class MaterialBranchTransition extends StatefulWidget {
  const MaterialBranchTransition({
    super.key,
    required this.index,
    required this.branches,
  });

  final int index;
  final List<Widget> branches;

  @override
  State<MaterialBranchTransition> createState() =>
      _MaterialBranchTransitionState();
}

class _MaterialBranchTransitionState extends State<MaterialBranchTransition>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: MaterialPageMotion.duration,
    value: 1,
  );
  int? _previous;

  /// 旧页开始淡出时的不透明度：连续切换时从当时的样子接着淡出。
  double _start = 1;

  double get _incoming =>
      MaterialPageMotion.incomingOpacity.transform(_motion.value);

  @override
  void didUpdateWidget(MaterialBranchTransition old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    _start = _incoming;
    _previous = old.index;
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else {
      _motion.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _motion,
    builder: (context, _) {
      final t = MediaQuery.disableAnimationsOf(context) ? 1.0 : _motion.value;
      final outgoing = _start * MaterialPageMotion.outgoingOpacity.transform(t);
      return Stack(
        fit: StackFit.expand,
        children: [
          for (final (i, branch) in widget.branches.indexed)
            Offstage(
              offstage: i != widget.index && (i != _previous || outgoing == 0),
              child: TickerMode(
                enabled: i == widget.index,
                child: ExcludeFocus(
                  excluding: i != widget.index,
                  child: IgnorePointer(
                    ignoring: i != widget.index,
                    child: Opacity(
                      opacity: i == widget.index
                          ? MaterialPageMotion.incomingOpacity.transform(t)
                          : outgoing,
                      child: Transform.scale(
                        scale: i == widget.index
                            ? MaterialPageMotion.scale.transform(t)
                            : 1,
                        child: branch,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
