import 'package:material_ui/material_ui.dart';

enum FluentPageMotion {
  entrance(450),
  drillIn(783),
  drillOut(333);

  const FluentPageMotion(this.milliseconds);
  final int milliseconds;
  static const reducedMilliseconds = 83;

  Duration duration({required bool reduced}) =>
      Duration(milliseconds: reduced ? reducedMilliseconds : milliseconds);

  FluentPagePose at(
    double elapsed, {
    required bool entering,
    bool reduced = false,
  }) {
    if (reduced) {
      final fraction = (elapsed / reducedMilliseconds).clamp(0.0, 1.0);
      return FluentPagePose(opacity: entering ? fraction : 1 - fraction);
    }
    const fade = Cubic(.17, .17, 0, 1);
    const move = Cubic(.1, .9, .2, 1);
    double progress(int end, Curve curve, {int start = 0}) =>
        curve.transform(((elapsed - start) / (end - start)).clamp(0.0, 1.0));

    return switch ((this, entering)) {
      (entrance, false) => FluentPagePose(
        opacity: 1 - progress(150, const Cubic(.7, 0, 1, .5)),
      ),
      (entrance, true) => FluentPagePose(
        opacity: elapsed < 150 ? 0 : 1,
        translateY: 140 * (1 - progress(450, move, start: 150)),
      ),
      (drillIn, false) => FluentPagePose(
        opacity: 1 - progress(100, fade),
        scale: 1 + .04 * progress(100, move),
      ),
      (drillIn, true) => FluentPagePose(
        opacity: progress(333, fade),
        scale: .94 + .06 * progress(783, move),
      ),
      (drillOut, false) => FluentPagePose(
        opacity: 1 - progress(100, fade),
        scale: 1 - .04 * progress(100, move),
      ),
      (drillOut, true) => FluentPagePose(
        opacity: progress(333, fade),
        scale: 1 + .06 * (1 - progress(333, const Cubic(.12, 0, 0, 1))),
      ),
    };
  }
}

class FluentPagePose {
  const FluentPagePose({this.opacity = 1, this.translateY = 0, this.scale = 1});

  final double opacity;
  final double translateY;
  final double scale;

  // Start the next exit from the page's on-screen position.
  FluentPagePose exitFrom(FluentPagePose start) => FluentPagePose(
    opacity: start.opacity * opacity,
    translateY: start.translateY,
    scale: start.scale * scale,
  );

  FluentPagePose returnFrom(FluentPagePose start) => FluentPagePose(
    opacity: start.opacity + (1 - start.opacity) * opacity,
    translateY: start.translateY * (1 - opacity),
    scale: 1 + (start.scale - 1) * ((scale - 1) / .06).clamp(0.0, 1.0),
  );

  Widget apply(Widget child) => Opacity(
    opacity: opacity,
    child: Transform.translate(
      offset: Offset(0, translateY),
      child: Transform.scale(scale: scale, child: child),
    ),
  );
}
