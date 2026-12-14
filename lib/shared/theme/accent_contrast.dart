import 'dart:math' as math;
import 'dart:ui' show ColorSpace;

import 'package:material_ui/material_ui.dart';

typedef AccentColorPair = ({Color light, Color dark});

double contrastRatio(Color first, Color second) {
  final firstLuminance = first.computeLuminance();
  final secondLuminance = second.computeLuminance();
  return (math.max(firstLuminance, secondLuminance) + 0.05) /
      (math.min(firstLuminance, secondLuminance) + 0.05);
}

/// 调整系统强调色的 HSL 明度，保留色相和饱和度。
Color adjustAccentContrast(Color color, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final background = dark ? const Color(0xFF111111) : Colors.white;
  final minimumRatio = dark ? 4.5 : 3.0;
  var candidate = color.withValues(alpha: 1, colorSpace: ColorSpace.sRGB);
  if (contrastRatio(candidate, background) >= minimumRatio) return candidate;

  final hsl = HSLColor.fromColor(candidate);
  for (var step = 1; step <= 100; step++) {
    final delta = step * (dark ? 0.01 : -0.01);
    final lightness = (hsl.lightness + delta).clamp(0.0, 1.0);
    candidate = hsl.withLightness(lightness).toColor();
    if (contrastRatio(candidate, background) >= minimumRatio) break;
  }
  return candidate;
}
