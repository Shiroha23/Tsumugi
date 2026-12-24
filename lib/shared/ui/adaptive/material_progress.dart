part of 'adaptive.dart';

// 安卓的进度条、加载指示器与下拉刷新，规格见 docs/design/android.md §4.5、§7。

/// 直线进度用官方控件（主题里已选 2024 版样式），不确定时是第三方包的波浪形进度。
class _MaterialProgressBar extends StatelessWidget {
  const _MaterialProgressBar({this.value});

  final double? value;

  @override
  Widget build(BuildContext context) {
    if (value != null) return LinearProgressIndicator(value: value);
    // 包不识别「移除动画」，而且把不确定进度读成「0%」，两者都在这里处理。
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      role: SemanticsRole.loadingSpinner,
      child: ExcludeSemantics(
        child: TickerMode(
          enabled: !still,
          child: CustomSingleChildLayout(
            delegate: const _WavyProgressLayout(),
            child: m3e.M3EProgressIndicator.linearWavy(
              // 静止时画出一段固定的波浪。
              value: still ? 0.6 : null,
              linearSize: m3e.M3EProgressIndicatorSize.s,
              // 包按线段中心计算间隙，2 对应看到的 4。
              gapSize: still ? null : 2,
              wavelength: 20,
              stopSize: 0,
            ),
          ),
        ),
      ),
    );
  }
}

/// 包在左右各留了 2 的空白，这里抵消，让进度条与直线进度一样占满宽度。
class _WavyProgressLayout extends SingleChildLayoutDelegate {
  const _WavyProgressLayout();

  static const _bleed = 2.0;

  @override
  Size getSize(BoxConstraints constraints) =>
      constraints.constrain(Size(constraints.maxWidth, 10));

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tightFor(
        width: constraints.constrainWidth() + _bleed * 2,
        height: 10,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset(-_bleed, (size.height - childSize.height) / 2);

  @override
  bool shouldRelayout(_WavyProgressLayout oldDelegate) => false;
}

/// 旋转时不超出容器的缩放，按 Compose `calculateScaleFactor` 由 7 个加载形状算出。
const _loadingScale = 0.8347;

/// 两个形状之间的中间形状；[t] 可以因回弹超出 0–1。变形由 material_ui 缓存。
Path _morph(RoundedPolygon from, RoundedPolygon to, double t) =>
    ShapeBorder.lerp(
      MaterialShapeBorder(shape: from),
      MaterialShapeBorder(shape: to),
      t,
    )!.getOuterPath(const Rect.fromLTWH(0, 0, 100, 100));

void _paintLoadingShape(
  Canvas canvas,
  Size size,
  Color color,
  Path shape,
  double degrees,
) {
  // 形状 38，容器 48。
  final side = size.shortestSide;
  final factor = side * _loadingScale * 38 / 48 / 100;
  final center = shape.getBounds().center;
  canvas
    ..save()
    ..translate(size.width / 2, size.height / 2)
    ..rotate(degrees * math.pi / 180)
    ..scale(factor)
    ..translate(-center.dx, -center.dy)
    ..drawPath(shape, Paint()..color = color)
    ..restore();
}

final _loadingShapes = [
  m3e.M3EMaterialNewShapes.softBurst,
  m3e.M3EMaterialNewShapes.cookie9Sided,
  m3e.M3EMaterialNewShapes.pentagon,
  m3e.M3EMaterialNewShapes.pill,
  m3e.M3EMaterialNewShapes.sunny,
  m3e.M3EMaterialNewShapes.cookie4Sided,
  m3e.M3EMaterialNewShapes.oval,
];

/// 加载指示器：7 个形状循环变形。默认 48×48，父级给定尺寸时等比缩放。
///
/// 时长、弹簧与转角按 Compose `LoadingIndicator.kt`，与包的默认值不同；包另加的
/// 缩放脉动关掉。包把变形进度限制在 0–1，所以没有规范里的轻微回弹。
class _LoadingIndicator extends StatelessWidget {
  const _LoadingIndicator({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    // 包不识别「移除动画」，而且读成「0%」，两者都在这里处理。
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      role: SemanticsRole.loadingSpinner,
      child: ExcludeSemantics(
        child: FittedBox(
          child: m3e.M3ELoadingIndicator(
            // 包只在创建时读取形状，所以切换「移除动画」时重建。
            key: ValueKey(still),
            color: color,
            // 播放时包从列表的第二个形状开始，静止时停在第一个；都要从 SoftBurst 开始。
            polygons: still
                ? _loadingShapes
                : [_loadingShapes.last, ..._loadingShapes.take(6)],
            globalRotationDuration: const Duration(milliseconds: 4666),
            morphInterval: const Duration(milliseconds: 650),
            morphRotationDegrees: 90,
            morphSpring: const m3e.M3ESpring(stiffness: 200, damping: 0.6),
            morphSpringVelocity: 0,
            pulseStartScale: 1,
            pulseSpringVelocity: 0,
            rotationTurns: still ? 0 : null,
          ),
        ),
      ),
    );
  }
}

/// 下拉过程中的形状：由圆形变成 SoftBurst 并逆时针转半圈，超过触发距离后继续转。
class _PullPainter extends CustomPainter {
  const _PullPainter({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => _paintLoadingShape(
    canvas,
    size,
    color,
    _morph(
      MaterialShapes.circle,
      MaterialShapes.softBurst,
      fraction.clamp(0.0, 1.0),
    ),
    -180 * fraction,
  );

  @override
  bool shouldRepaint(_PullPainter old) =>
      old.fraction != fraction || old.color != color;
}

/// 下拉刷新。手势与触发沿用 [RefreshIndicator]，指示器自己画。
class _MaterialRefresh extends StatefulWidget {
  const _MaterialRefresh({
    required this.indicatorKey,
    required this.enabled,
    required this.onRefresh,
    required this.child,
  });

  final GlobalKey<RefreshIndicatorState>? indicatorKey;
  final bool enabled;
  final RefreshCallback onRefresh;
  final Widget child;

  @override
  State<_MaterialRefresh> createState() => _MaterialRefreshState();
}

class _MaterialRefreshState extends State<_MaterialRefresh>
    with SingleTickerProviderStateMixin {
  static const _size = 48.0;

  /// 停留时距内容区顶部 12（画板 A2-5），即从顶边外移动 60。
  static const _travel = _size + 12;

  /// Compose `Animatable.animateTo` 的默认弹簧。
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 1500,
    ratio: 1,
  );

  /// 下拉距离与触发距离之比。
  late final _fraction = AnimationController.unbounded(vsync: this);
  RefreshIndicatorStatus? _status;
  double _pulled = 0;

  bool get _dragging =>
      _status == RefreshIndicatorStatus.drag ||
      _status == RefreshIndicatorStatus.armed;

  bool _accepts(ScrollNotification notification) =>
      widget.enabled && defaultScrollNotificationPredicate(notification);

  void _statusChanged(RefreshIndicatorStatus? status) {
    if (!mounted) return;
    switch (status) {
      case RefreshIndicatorStatus.drag when !_dragging:
        _pulled = 0;
        _fraction.value = 0;
      case RefreshIndicatorStatus.snap:
        _springTo(context, _fraction, 1, _spring);
      case RefreshIndicatorStatus.done || RefreshIndicatorStatus.canceled:
        _springTo(context, _fraction, 0, _spring);
      default:
    }
    setState(() => _status = status);
  }

  bool _scrolled(ScrollNotification notification) {
    if (!_dragging || !_accepts(notification)) return false;
    final delta = switch (notification) {
      ScrollUpdateNotification(:final scrollDelta?) => scrollDelta,
      OverscrollNotification(:final overscroll) => overscroll,
      _ => 0.0,
    };
    if (delta == 0) return false;
    _pulled += notification.metrics.axisDirection == AxisDirection.up
        ? delta
        : -delta;
    // RefreshIndicator 的触发距离是可视高度的 1/4 除以 1.5。
    final threshold = notification.metrics.viewportDimension / 6;
    _fraction.value = math.max(0, _pulled / threshold);
    return false;
  }

  /// 超过触发距离后阻力渐增，最多再走一倍（Compose `calculateVerticalOffset`）。
  static double _resisted(double fraction) {
    if (fraction <= 1) return fraction;
    final over = math.min(fraction - 1, 2.0);
    return 1 + over - over * over / 4;
  }

  @override
  void dispose() {
    _fraction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return NotificationListener<ScrollNotification>(
      onNotification: _scrolled,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          RefreshIndicator.noSpinner(
            key: widget.indicatorKey,
            notificationPredicate: _accepts,
            onRefresh: widget.onRefresh,
            onStatusChange: _statusChanged,
            child: widget.child,
          ),
          Positioned(
            top: -_size,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _fraction,
                builder: (context, _) {
                  final fraction = _fraction.value;
                  final loading =
                      _status == RefreshIndicatorStatus.snap ||
                      _status == RefreshIndicatorStatus.refresh;
                  if (fraction <= 0 && !loading) return const SizedBox.shrink();
                  return Transform.translate(
                    offset: Offset(0, _travel * _resisted(fraction)),
                    child: Center(
                      child: Material(
                        color: scheme.primaryContainer,
                        shape: const CircleBorder(),
                        elevation: 3,
                        child: SizedBox.square(
                          dimension: _size,
                          child: loading
                              ? _LoadingIndicator(
                                  color: scheme.onPrimaryContainer,
                                )
                              : CustomPaint(
                                  painter: _PullPainter(
                                    fraction: fraction,
                                    color: scheme.onPrimaryContainer,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
