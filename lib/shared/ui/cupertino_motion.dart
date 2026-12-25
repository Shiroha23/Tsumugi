import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

/// iOS 的动画（docs/design/ios.md §7）。弹簧都没有回弹，时长指感知时长。
abstract final class CupertinoMotion {
  /// 应用自己的动画，即 UIKit `UIView.animate(springDuration:bounce:…)` 的默认值。
  static const Curve curve = CupertinoSpring(0.5);
  static const settle = Duration(milliseconds: 750);

  /// 全屏模态，以及 iOS 26 之前的推入与返回。
  static const modal = CupertinoSpring(0.344);

  /// iOS 26 起的推入与返回。
  static const push = CupertinoSpring(0.284);

  /// 删除一行后其余各行补位。
  static const delete = CupertinoSpring(0.3);

  /// 推入时旧页左移的比例与盖在旧页上的黑色的透明度。
  static const parallax = 0.3;
  static const dim = 0.1;

  /// 减弱动态效果时页面的淡入淡出。
  static const fade = Duration(milliseconds: 250);

  /// 松开后行高亮的淡出。
  static const highlight = Duration(milliseconds: 500);
}

/// 临界阻尼的弹簧。[seconds] 为感知时长，到它的 1.5 倍（[settle]）才停稳，
/// 此时余量约 0.1%。
class CupertinoSpring extends Curve {
  const CupertinoSpring(this.seconds);

  final double seconds;

  Duration get settle => Duration(microseconds: (seconds * 1.5e6).round());

  Simulation simulation({
    double from = 0,
    double to = 1,
    double velocity = 0,
  }) => SpringSimulation(
    SpringDescription.withDurationAndBounce(
      duration: Duration(microseconds: (seconds * 1e6).round()),
    ),
    from,
    to,
    velocity,
    tolerance: const Tolerance(distance: .001, velocity: .01),
    snapToEnd: true,
  );

  @override
  double transformInternal(double t) => simulation().x(t * seconds * 1.5);
}
