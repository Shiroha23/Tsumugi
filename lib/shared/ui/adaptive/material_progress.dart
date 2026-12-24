part of 'adaptive.dart';

// 安卓的进度条、加载指示器与下拉刷新，规格见 docs/design/android.md §4.5、§7。

/// 从开始显示起经过的时间；系统开启「移除动画」时停在 0。
mixin _ElapsedClock<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  final _elapsed = ValueNotifier(Duration.zero);
  late final _ticker = createTicker((value) => _elapsed.value = value);

  /// 是否需要逐帧更新。
  bool get _running;

  void _syncTicker() {
    final run = _running && !MediaQuery.disableAnimationsOf(context);
    if (run == _ticker.isActive) return;
    if (run) {
      _ticker.start();
    } else {
      _ticker.stop();
      _elapsed.value = Duration.zero;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _elapsed.dispose();
    super.dispose();
  }
}

/// 线性进度：高 4、两段间隙 4、末端停止点 4；[value] 为空时是波浪形的不确定进度。
class _MaterialProgressBar extends StatefulWidget {
  const _MaterialProgressBar({this.value});

  final double? value;

  @override
  State<_MaterialProgressBar> createState() => _MaterialProgressBarState();
}

class _MaterialProgressBarState extends State<_MaterialProgressBar>
    with SingleTickerProviderStateMixin, _ElapsedClock {
  @override
  bool get _running => widget.value == null;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = widget.value?.clamp(0.0, 1.0);
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      role: value == null
          ? SemanticsRole.loadingSpinner
          : SemanticsRole.progressBar,
      minValue: value == null ? null : '0',
      maxValue: value == null ? null : '100',
      value: value == null ? null : '${(value * 100).round()}',
      child: SizedBox(
        width: double.infinity,
        height: value == null ? 10 : 4,
        child: CustomPaint(
          painter: value == null
              ? _WavyProgressPainter(
                  elapsed: _elapsed,
                  still: still,
                  active: scheme.primary,
                  track: scheme.secondaryContainer,
                  rtl: Directionality.of(context) == TextDirection.rtl,
                )
              : _LinearProgressPainter(
                  value: value,
                  active: scheme.primary,
                  track: scheme.secondaryContainer,
                  rtl: Directionality.of(context) == TextDirection.rtl,
                ),
        ),
      ),
    );
  }
}

const _progressStroke = 4.0;
const _progressGap = 4.0;

void _mirror(Canvas canvas, Size size, bool rtl) {
  if (!rtl) return;
  canvas
    ..translate(size.width, 0)
    ..scale(-1, 1);
}

void _progressSegment(
  Canvas canvas,
  Size size,
  double from,
  double to,
  Color color,
) {
  final width = to - from;
  if (width <= 0) return;
  final height = math.min(_progressStroke, width);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(from, (size.height - height) / 2, width, height),
      Radius.circular(height / 2),
    ),
    Paint()..color = color,
  );
}

class _LinearProgressPainter extends CustomPainter {
  const _LinearProgressPainter({
    required this.value,
    required this.active,
    required this.track,
    required this.rtl,
  });

  final double value;
  final Color active;
  final Color track;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    _mirror(canvas, size, rtl);
    // 有进度时至少画出一个圆点。
    final done = value == 0
        ? 0.0
        : math.max(_progressStroke, size.width * value);
    final rest = done == 0 ? 0.0 : done + _progressGap;
    _progressSegment(canvas, size, rest, size.width, track);
    _progressSegment(
      canvas,
      size,
      math.max(rest, size.width - _progressStroke),
      size.width,
      active,
    );
    _progressSegment(canvas, size, 0, math.min(done, size.width), active);
  }

  @override
  bool shouldRepaint(_LinearProgressPainter old) =>
      old.value != value ||
      old.active != active ||
      old.track != track ||
      old.rtl != rtl;
}

/// 两段依次从左向右扫过（1750 ms 一轮），已完成段是振幅 3、波长 20 的波浪，
/// 每秒前进一个波长（Compose `ProgressIndicator.kt`、`WavyProgressIndicator.kt`）。
class _WavyProgressPainter extends CustomPainter {
  _WavyProgressPainter({
    required this.elapsed,
    required this.still,
    required this.active,
    required this.track,
    required this.rtl,
  }) : super(repaint: elapsed);

  final ValueNotifier<Duration> elapsed;
  final bool still;
  final Color active;
  final Color track;
  final bool rtl;

  static const _cycle = 1750.0;
  static const _amplitude = 3.0;
  static const _wavelength = 20.0;
  static const _easing = Cubic(0.3, 0, 0.8, 0.15);

  static double _at(double ms, double delay, double duration) =>
      _easing.transform(((ms - delay) / duration).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    _mirror(canvas, size, rtl);
    final ms = elapsed.value.inMicroseconds / 1000;
    final t = ms % _cycle;
    // 靠前的一段在前。
    final lines = still
        ? const [(0.0, 0.6)]
        : [
            (_at(t, 250, 1000), _at(t, 0, 1000)),
            (_at(t, 900, 850), _at(t, 650, 850)),
          ];
    // 从右往左：每段之前先画它右侧的未完成段。
    var right = size.width;
    for (final (tail, head) in lines) {
      final from = tail * size.width;
      final to = head * size.width;
      if (to - from <= 0) continue;
      _progressSegment(canvas, size, to + _progressGap, right, track);
      _wave(canvas, size, from, to, ms / 1000);
      right = from - _progressGap;
    }
    _progressSegment(canvas, size, 0, right, track);
  }

  void _wave(Canvas canvas, Size size, double from, double to, double seconds) {
    if (to - from <= _progressStroke) {
      _progressSegment(canvas, size, from, to, active);
      return;
    }
    const cap = _progressStroke / 2;
    double y(double x) =>
        size.height / 2 +
        _amplitude * math.sin((x / _wavelength - seconds) * 2 * math.pi);
    final end = to - cap;
    final path = Path()..moveTo(from + cap, y(from + cap));
    for (var x = from + cap + 1; x < end; x++) {
      path.lineTo(x, y(x));
    }
    path.lineTo(end, y(end));
    canvas.drawPath(
      path,
      Paint()
        ..color = active
        ..style = PaintingStyle.stroke
        ..strokeWidth = _progressStroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_WavyProgressPainter old) =>
      old.elapsed != elapsed ||
      old.still != still ||
      old.active != active ||
      old.track != track ||
      old.rtl != rtl;
}

final _loadingShapes = [
  MaterialShapes.softBurst,
  MaterialShapes.cookie9Sided,
  MaterialShapes.pentagon,
  MaterialShapes.pill,
  MaterialShapes.sunny,
  MaterialShapes.cookie4Sided,
  MaterialShapes.oval,
];

/// 旋转时不超出容器的缩放，按 Compose `calculateScaleFactor` 由上面 7 个形状算出。
const _loadingScale = 0.8347;

/// 两个形状之间的中间形状；[t] 可以因回弹超出 0–1。变形由 material_ui 缓存。
Path _morph(RoundedPolygon from, RoundedPolygon to, double t) =>
    ShapeBorder.lerp(
      MaterialShapeBorder(shape: from),
      MaterialShapeBorder(shape: to),
      t,
    )!.getOuterPath(const Rect.fromLTWH(0, 0, 100, 100));

final _loadingSpring = SpringSimulation(
  SpringDescription.withDampingRatio(mass: 1, stiffness: 200, ratio: 0.6),
  0,
  1,
  0,
);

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

/// 加载指示器：7 个形状循环变形。默认 48×48，父级给定尺寸时等比缩放。
class _LoadingIndicator extends StatefulWidget {
  const _LoadingIndicator({required this.color});

  final Color color;

  @override
  State<_LoadingIndicator> createState() => _LoadingIndicatorState();
}

class _LoadingIndicatorState extends State<_LoadingIndicator>
    with SingleTickerProviderStateMixin, _ElapsedClock {
  @override
  bool get _running => true;

  @override
  Widget build(BuildContext context) => Semantics(
    role: SemanticsRole.loadingSpinner,
    child: CustomPaint(
      size: const Size.square(48),
      painter: _LoadingPainter(elapsed: _elapsed, color: widget.color),
    ),
  );
}

class _LoadingPainter extends CustomPainter {
  _LoadingPainter({required this.elapsed, required this.color})
    : super(repaint: elapsed);

  final ValueNotifier<Duration> elapsed;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ms = elapsed.value.inMicroseconds / 1000;
    final step = ms ~/ 650;
    final progress = _loadingSpring.x((ms - step * 650) / 1000);
    _paintLoadingShape(
      canvas,
      size,
      color,
      _morph(
        _loadingShapes[step % _loadingShapes.length],
        _loadingShapes[(step + 1) % _loadingShapes.length],
        progress,
      ),
      (step + progress) * 90 + ms / 4666 * 360,
    );
  }

  @override
  bool shouldRepaint(_LoadingPainter old) =>
      old.elapsed != elapsed || old.color != color;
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
