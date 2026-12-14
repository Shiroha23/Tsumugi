import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/theme/accent_contrast.dart';

void main() {
  test('contrast ratio is symmetric and ranges from 1 to 21', () {
    expect(contrastRatio(Colors.black, Colors.black), 1);
    expect(contrastRatio(Colors.black, Colors.white), 21);
    expect(contrastRatio(Colors.white, Colors.black), 21);
  });

  test('dark mode lightens an accent below 4.5:1 on #111111', () {
    const original = Color(0xFF102080);
    const background = Color(0xFF111111);
    expect(contrastRatio(original, background), lessThan(4.5));
    final adjusted = adjustAccentContrast(original, Brightness.dark);
    expect(contrastRatio(adjusted, background), greaterThanOrEqualTo(4.5));
    expect(
      HSLColor.fromColor(adjusted).hue,
      closeTo(HSLColor.fromColor(original).hue, 1),
    );
  });

  test('light mode darkens an accent below 3:1 on white', () {
    const original = Color(0xFFFFEE00);
    expect(contrastRatio(original, Colors.white), lessThan(3));
    final adjusted = adjustAccentContrast(original, Brightness.light);
    expect(contrastRatio(adjusted, Colors.white), greaterThanOrEqualTo(3));
    expect(
      HSLColor.fromColor(adjusted).hue,
      closeTo(HSLColor.fromColor(original).hue, 1),
    );
  });

  test('an accent that already meets the threshold stays unchanged', () {
    const original = Color(0xFF808080);
    for (final brightness in Brightness.values) {
      expect(adjustAccentContrast(original, brightness), original);
    }
  });
}
