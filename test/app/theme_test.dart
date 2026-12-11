import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';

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

  for (final brightness in Brightness.values) {
    test('$brightness provides the app color and typography extensions', () {
      final theme = buildTheme(brightness);
      expect(theme.extension<AppColors>(), isNotNull);
      expect(theme.extension<AppTypography>(), isNotNull);
    });

    test('$brightness uses the chosen accent as scheme primary', () {
      for (final accent in AccentColor.values) {
        final theme = buildTheme(brightness, accent: accent);
        expect(
          theme.colorScheme.primary,
          brightness == Brightness.light ? accent.light : accent.dark,
        );
      }
    });

    test('$brightness uses the custom accent pair in the theme', () {
      const custom = (light: Color(0xFF008574), dark: Color(0xFF8BE3D9));
      final dark = brightness == Brightness.dark;
      final expected = dark ? custom.dark : custom.light;
      final theme = buildTheme(brightness, customAccent: custom);
      final defaults = buildTheme(brightness).extension<AppColors>()!;
      expect(theme.colorScheme.primary, expected);
      expect(
        theme.colorScheme.inversePrimary,
        dark ? custom.light : custom.dark,
      );
      final colors = theme.extension<AppColors>()!;
      expect(colors.accent, expected);
      expect(colors.background, defaults.background);
      expect(colors.sidebar, defaults.sidebar);
      expect(colors.card, defaults.card);
      expect(colors.divider, defaults.divider);
      expect(theme.progressIndicatorTheme.color, expected);
    });

    test('$brightness inverts the chip label when selected', () {
      final theme = buildTheme(brightness);
      final colors = theme.extension<AppColors>()!;
      final labelColor = theme.chipTheme.labelStyle!.color!;
      expect(WidgetStateProperty.resolveAs(labelColor, {}), colors.text);
      expect(
        WidgetStateProperty.resolveAs(labelColor, {WidgetState.selected}),
        colors.background,
      );
    });
  }

  test('dark accents have at least 4.5:1 contrast on #111111', () {
    // Color.computeLuminance returns WCAG relative luminance for sRGB colors.
    final background = const Color(0xFF111111).computeLuminance();
    for (final accent in AccentColor.values) {
      final contrast =
          (accent.dark.computeLuminance() + 0.05) / (background + 0.05);
      expect(contrast, greaterThanOrEqualTo(4.5), reason: accent.name);
    }
  });

  test('page transitions follow the platform', () {
    final builders = buildTheme(Brightness.light).pageTransitionsTheme.builders;
    expect(
      builders[TargetPlatform.android],
      isA<PredictiveBackPageTransitionsBuilder>(),
    );
    for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
      expect(builders[platform], isA<CupertinoPageTransitionsBuilder>());
    }
    for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
      expect(builders[platform], isA<FadeForwardsPageTransitionsBuilder>());
    }
  });

  for (final brightness in Brightness.values) {
    test(
      '$brightness Material theme uses flat surfaces and Tsumugi states',
      () {
        final theme = buildTheme(brightness);
        final colors = theme.extension<AppColors>()!;
        expect(theme.splashFactory, NoSplash.splashFactory);
        expect(theme.highlightColor, colors.selected);
        expect(theme.hoverColor.a, lessThan(theme.highlightColor.a));
        expect(
          theme.filledButtonTheme.style!.backgroundColor!.resolve({}),
          colors.accent,
        );
        expect(
          theme.outlinedButtonTheme.style!.backgroundColor!.resolve({}),
          colors.selected,
        );
        expect(
          theme.outlinedButtonTheme.style!.side!.resolve({}),
          BorderSide.none,
        );
        expect(
          theme.textButtonTheme.style!.foregroundColor!.resolve({}),
          colors.accent,
        );
        expect(theme.inputDecorationTheme.fillColor, colors.field);
        expect(
          theme.inputDecorationTheme.focusedBorder!.borderSide,
          BorderSide(color: colors.accent, width: 1.5),
        );
        // 填充式输入框的浮动标签留在框内。
        expect(theme.inputDecorationTheme.border, isA<UnderlineInputBorder>());
        expect(theme.sliderTheme.trackHeight, 4);
        expect(theme.sliderTheme.showValueIndicator, ShowValueIndicator.never);
        expect(
          theme.switchTheme.trackColor!.resolve({WidgetState.selected}),
          colors.accent,
        );
        expect(
          theme.checkboxTheme.fillColor!.resolve({WidgetState.selected}),
          colors.accent,
        );
        expect(
          theme.radioTheme.fillColor!.resolve({WidgetState.selected}),
          colors.accent,
        );
        expect(theme.dialogTheme.elevation, 0);
        expect(theme.dialogTheme.shadowColor, Colors.transparent);
        expect(
          (theme.dialogTheme.shape! as RoundedRectangleBorder).side.color,
          colors.divider,
        );
        expect(theme.bottomSheetTheme.modalElevation, 0);
        expect(theme.bottomSheetTheme.shadowColor, Colors.transparent);
        expect(theme.bottomSheetTheme.dragHandleSize, const Size(36, 4));
        expect(theme.popupMenuTheme.elevation, 0);
        expect(theme.popupMenuTheme.shadowColor, Colors.transparent);
        expect(
          (theme.popupMenuTheme.shape! as RoundedRectangleBorder).side.color,
          colors.divider,
        );
        expect(theme.navigationBarTheme.backgroundColor, colors.background);
        expect(
          theme.navigationBarTheme.iconTheme!.resolve({
            WidgetState.selected,
          })!.color,
          colors.text,
        );
        expect(
          theme.navigationBarTheme.iconTheme!.resolve({})!.color,
          colors.textSecondary,
        );
        expect(
          theme.navigationBarTheme.labelTextStyle!.resolve({
            WidgetState.selected,
          })!.fontWeight,
          FontWeight.bold,
        );
        expect(theme.navigationRailTheme.backgroundColor, colors.sidebar);
        expect(theme.navigationRailTheme.selectedIconTheme!.color, colors.text);
        expect(theme.navigationRailTheme.indicatorColor, colors.selected);
      },
    );
  }
}
