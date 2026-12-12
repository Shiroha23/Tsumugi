import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/theme.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('Windows 亮暗主题均使用统一的中文回退字体', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    expect(platformCjkFontFallback, windowsCjkFontFallback);
    for (final brightness in Brightness.values) {
      final textTheme = buildTheme(brightness).textTheme;
      expect(textTheme.bodyMedium!.fontFamilyFallback, windowsCjkFontFallback);
      expect(textTheme.labelMedium!.fontFamilyFallback, windowsCjkFontFallback);
      expect(textTheme.titleMedium!.fontFamilyFallback, windowsCjkFontFallback);
    }
  });

  test('Android 亮暗主题均沿用默认字体回退', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    expect(platformCjkFontFallback, isNull);
    for (final brightness in Brightness.values) {
      final textTheme = buildTheme(brightness).textTheme;
      expect(textTheme.bodyMedium!.fontFamilyFallback, isNull);
      expect(textTheme.labelMedium!.fontFamilyFallback, isNull);
      expect(textTheme.titleMedium!.fontFamilyFallback, isNull);
    }
  });
}
