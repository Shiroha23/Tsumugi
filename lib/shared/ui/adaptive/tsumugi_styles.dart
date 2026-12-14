import 'package:material_ui/material_ui.dart';

import '../../theme/app_tokens.dart';

const tsumugiDestructive = Color(0xFFE5484D);
const tsumugiSheetShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
);

Color tsumugiSwitchOff(Brightness brightness) => brightness == Brightness.dark
    ? const Color(0xFF3A3A3A)
    : const Color(0xFFD9D9D9);

Color tsumugiSurface(AppColors colors, Brightness brightness) =>
    brightness == Brightness.dark ? colors.card : colors.background;

RoundedRectangleBorder tsumugiDialogShape(AppColors colors) =>
    RoundedRectangleBorder(
      borderRadius: const BorderRadius.all(Radius.circular(16)),
      side: BorderSide(color: colors.divider),
    );

ButtonStyle tsumugiButtonStyle(
  AppColors colors, {
  required Color foreground,
  Color background = Colors.transparent,
  double radius = 10,
}) => ButtonStyle(
  backgroundColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.disabled)
        ? background.withValues(alpha: background.a * 0.4)
        : background,
  ),
  foregroundColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.disabled)
        ? foreground.withValues(alpha: 0.4)
        : foreground,
  ),
  shape: WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
  ),
  side: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(color: colors.focusColor, width: colors.focusWidth)
        : BorderSide.none,
  ),
  elevation: const WidgetStatePropertyAll(0),
  shadowColor: const WidgetStatePropertyAll(Colors.transparent),
  surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
  overlayColor: WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.pressed)) {
      return foreground.withValues(alpha: 0.15);
    }
    if (states.contains(WidgetState.hovered)) {
      return background == Colors.transparent
          ? colors.card
          : foreground.withValues(alpha: 0.08);
    }
    return Colors.transparent;
  }),
  animationDuration: Duration.zero,
  splashFactory: NoSplash.splashFactory,
);

SliderThemeData tsumugiSliderTheme(AppColors colors, Brightness brightness) =>
    SliderThemeData(
      trackHeight: 4,
      activeTrackColor: colors.accent,
      inactiveTrackColor: colors.divider,
      disabledActiveTrackColor: colors.accent.withValues(alpha: 0.4),
      disabledInactiveTrackColor: colors.divider.withValues(alpha: 0.4),
      thumbColor: Colors.white,
      disabledThumbColor: Colors.white.withValues(alpha: 0.4),
      overlayColor: Colors.transparent,
      overlayShape: SliderComponentShape.noOverlay,
      trackShape: const RectangularSliderTrackShape(),
      thumbShape: _TsumugiSliderThumb(
        brightness == Brightness.dark
            ? const Color(0xFF555555)
            : const Color(0xFFD0D0D0),
      ),
      tickMarkShape: SliderTickMarkShape.noTickMark,
      showValueIndicator: ShowValueIndicator.never,
    );

class _TsumugiSliderThumb extends SliderComponentShape {
  const _TsumugiSliderThumb(this.border);

  final Color border;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(20);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final outline = border.withValues(alpha: 0.4 + 0.6 * enableAnimation.value);
    final fill = Color.lerp(
      sliderTheme.disabledThumbColor,
      sliderTheme.thumbColor,
      enableAnimation.value,
    )!;
    final shade = Color.lerp(
      fill,
      const Color(0xFFE0E0E0),
      activationAnimation.value,
    )!;
    context.canvas
      ..drawCircle(center, 10, Paint()..color = shade)
      ..drawCircle(
        center,
        9.5,
        Paint()
          ..color = outline
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
  }
}
