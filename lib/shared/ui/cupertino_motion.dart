import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

/// iOS 上应用自己的动画（docs/design/ios.md §7）：弹簧，时长 0.5 s、bounce 0，
/// 即 UIKit `UIView.animate(springDuration:bounce:…)` 的默认值。
abstract final class CupertinoMotion {
  /// 感知时长为 0.5 s 的弹簧到 0.75 s 才完全停住（此时余量不到 0.1%）。
  static const settle = Duration(milliseconds: 750);
  static const Curve curve = _SpringCurve();

  /// 推入时旧页左移的比例与盖在旧页上的黑色的透明度（暂用值，待核实）。
  static const parallax = 0.3;
  static const dim = 0.1;

  /// 减弱动态效果时页面的淡入淡出（暂用值，待核实）。
  static const fade = Duration(milliseconds: 250);

  /// 推入、返回与全屏模态的弹簧（暂用值，待核实）。
  static Simulation page({
    required double from,
    required double to,
    required double velocity,
  }) => SpringSimulation(
    SpringDescription.withDurationAndBounce(
      duration: const Duration(milliseconds: 500),
    ),
    from,
    to,
    velocity,
    tolerance: const Tolerance(distance: .001, velocity: .01),
    snapToEnd: true,
  );
}

class _SpringCurve extends Curve {
  const _SpringCurve();

  static final _spring = SpringSimulation(
    SpringDescription.withDurationAndBounce(
      duration: const Duration(milliseconds: 500),
    ),
    0,
    1,
    0,
  );

  @override
  double transformInternal(double t) =>
      _spring.x(t * CupertinoMotion.settle.inMilliseconds / 1000);
}
