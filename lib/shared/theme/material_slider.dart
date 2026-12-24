import 'package:material_ui/material_ui.dart';

/// Expressive 滑块的轨道（docs/design/android.md §4.3）。
///
/// 与 [GappedSliderTrackShape] 的差别只有末端停止点：颜色取
/// [SliderThemeData.inactiveTickMarkColor]（`onSecondaryContainer`），
/// 离散滑块同样显示停止点。
class ExpressiveSliderTrackShape extends GappedSliderTrackShape {
  const ExpressiveSliderTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      // 父类只在连续滑块上画停止点；这里一律不让它画。
      isDiscrete: true,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final inset = track.height / 2;
    final ltr = textDirection == TextDirection.ltr;
    final stop = Offset(
      ltr ? track.right - inset : track.left + inset,
      track.center.dy,
    );
    // 手柄或间隙碰到停止点时不画。
    final clearance = sliderTheme.trackGap! + 2;
    final visible = ltr
        ? thumbCenter.dx + clearance <= stop.dx
        : thumbCenter.dx - clearance >= stop.dx;
    if (!visible) return;
    context.canvas.drawCircle(
      stop,
      2,
      Paint()
        ..color = Color.lerp(
          sliderTheme.disabledInactiveTickMarkColor,
          sliderTheme.inactiveTickMarkColor,
          enableAnimation.value,
        )!,
    );
  }
}
