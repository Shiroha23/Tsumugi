import 'dart:math';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/page_transition.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/appearance/system_accent.dart';
import 'package:tsumugi/shared/theme/cupertino_tokens.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Material 保留 Android 壁纸的完整亮暗配色', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // Android 返回五组各 13 个色调，使用不同色相以识别仅从主色生成的方案。
    final tones = Int32List.fromList([
      for (final color in [
        0xff336699,
        0xff994433,
        0xff448844,
        0xffeeeeee,
        0xffcccccc,
      ])
        ...List.filled(13, color),
    ]);
    messenger.setMockMethodCallHandler(
      DynamicColorPlugin.channel,
      (_) async => tones,
    );
    addTearDown(
      () =>
          messenger.setMockMethodCallHandler(DynamicColorPlugin.channel, null),
    );
    final palette = (await DynamicColorPlugin.getCorePalette())!;
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final wallpaper = await container.read(wallpaperSchemesProvider.future);
    for (final brightness in Brightness.values) {
      final expected = palette
          .toColorScheme(brightness: brightness)
          .harmonized();
      expect(
        buildTheme(brightness, wallpaper: wallpaper).colorScheme,
        expected,
      );
      final contrast = buildTheme(
        brightness,
        wallpaper: wallpaper,
        highContrast: true,
      ).colorScheme;
      expect(contrast.secondary, expected.secondary);
      expect(
        contrast.onSurface,
        brightness == Brightness.dark ? Colors.white : Colors.black,
      );
    }
  });

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.windows);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('Windows 亮暗主题均使用统一的中文回退字体', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    expect(platformCjkFontFallback(), windowsCjkFontFallback());
    for (final brightness in Brightness.values) {
      final textTheme = buildTheme(brightness).textTheme;
      expect(
        textTheme.bodyMedium!.fontFamilyFallback,
        windowsCjkFontFallback(),
      );
      expect(
        textTheme.labelMedium!.fontFamilyFallback,
        windowsCjkFontFallback(),
      );
      expect(
        textTheme.titleMedium!.fontFamilyFallback,
        windowsCjkFontFallback(),
      );
    }
  });

  test('Android 亮暗主题均沿用默认字体回退', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    expect(platformCjkFontFallback(), isNull);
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

    test('$brightness iOS 固定用系统蓝，不受强调色与系统强调色影响', () {
      final colors = AppColors.cupertino(brightness);
      expect(
        colors.accent,
        brightness == Brightness.light
            ? const Color(0xFF0088FF)
            : const Color(0xFF0091FF),
      );
      for (final accent in AccentColor.values) {
        final theme = buildTheme(
          brightness,
          style: AppPlatformStyle.cupertino,
          accent: accent,
          customAccent: (light: Colors.teal, dark: Colors.teal, shades: null),
        );
        expect(theme.colorScheme.primary, colors.accent);
        expect(theme.extension<AppColors>()!.accent, colors.accent);
      }
    });

    test('$brightness iOS 增强对比度时的文字对比度', () {
      final colors = AppColors.cupertino(brightness, highContrast: true);
      final red = AppleColors.resolve(
        AppleColors.red,
        brightness,
        highContrast: true,
      );
      final grouped = AppleColors.resolve(
        CupertinoColors.systemGroupedBackground,
        brightness,
        highContrast: true,
      );
      double contrast(Color a, Color b) {
        final la = a.computeLuminance(), lb = b.computeLuminance();
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
      }

      for (final background in [colors.background, colors.card, grouped]) {
        expect(contrast(colors.text, background), greaterThanOrEqualTo(4.5));
        // HIG 给的 systemGray 在它自己的浅色 systemGray6 上是 4.40（ios.md §8）。
        expect(
          contrast(colors.textSecondary, background),
          greaterThanOrEqualTo(background == colors.background ? 4.5 : 4.4),
        );
      }
      // 强调色与红字按 §8 的表只核对内容页背景。
      for (final text in [colors.accent, red]) {
        expect(contrast(text, colors.background), greaterThanOrEqualTo(4.5));
      }
    });

    test('$brightness iOS 字阶为 Dynamic Type 的 Large 档', () {
      final type = buildTheme(
        brightness,
        style: AppPlatformStyle.cupertino,
      ).extension<AppTypography>()!;
      expect(
        [
          for (final style in [
            type.pageTitle,
            type.sectionTitle,
            type.groupTitle,
            type.body,
            type.supporting,
            type.coverTitle,
            type.caption,
          ])
            (style.fontSize, (style.fontSize! * style.height!).round()),
        ],
        [(22, 28), (22, 28), (20, 25), (15, 20), (13, 18), (13, 18), (12, 16)],
      );
    });

    test('$brightness uses gray selection and keeps the chip label color', () {
      final theme = buildTheme(brightness, style: AppPlatformStyle.cupertino);
      final colors = theme.extension<AppColors>()!;
      expect(theme.chipTheme.labelStyle!.color, colors.text);
      expect(
        theme.chipTheme.color!.resolve({WidgetState.selected}),
        colors.selected,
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

  test('Fluent tokens follow Windows instead of the saved accent', () {
    for (final brightness in Brightness.values) {
      final theme = buildTheme(brightness, accent: AccentColor.red);
      final accent = buildFluentTheme(brightness, null, false).accentColor;
      expect(theme.colorScheme.primary, accent.defaultBrushFor(brightness));
      final type = theme.extension<AppTypography>()!;
      expect(
        [
          type.caption,
          type.body,
          type.coverTitle,
          type.groupTitle,
          type.pageTitle,
          type.display!,
        ].map((t) => t.fontSize),
        [12, 14, 13, 20, 28, 68],
      );
      expect(type.coverTitle.fontWeight, FontWeight.w400);
      expect(type.body.fontFamily, 'Segoe UI Variable');
    }
  });

  test('Fluent 风格在所有平台使用同一种页面转场', () {
    final builders = buildTheme(
      Brightness.light,
      style: AppPlatformStyle.fluent,
    ).pageTransitionsTheme.builders;
    expect(builders.keys, unorderedEquals(TargetPlatform.values));
    expect(builders.values, everyElement(isA<AppPageTransitionsBuilder>()));
    expect(
      builders.values.map((builder) => builder.runtimeType).toSet(),
      hasLength(1),
    );
  });

  for (final brightness in Brightness.values) {
    test(
      '$brightness Cupertino fallback uses flat surfaces and Tsumugi states',
      () {
        final theme = buildTheme(brightness, style: AppPlatformStyle.cupertino);
        final colors = theme.extension<AppColors>()!;
        expect(theme.splashFactory, NoSplash.splashFactory);
        expect(theme.highlightColor, Colors.transparent);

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
        expect(theme.navigationBarTheme.backgroundColor, colors.sidebar);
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
  for (final brightness in Brightness.values) {
    test(
      'ContentDialog 照画板：标题 20，上半叠 LayerFillColorAlt，按钮区底色加分隔线（${brightness.name}）',
      () {
        final theme = buildFluentTheme(brightness, null, false);
        final r = theme.resources;
        final dialog = theme.dialogTheme;
        expect(dialog.titleStyle?.fontSize, 20);
        expect(dialog.padding, const EdgeInsets.all(24));
        expect(dialog.titlePadding, const EdgeInsets.only(bottom: 12));
        expect(
          (dialog.decoration! as BoxDecoration).color,
          Color.alphaBlend(r.layerFillColorAlt, r.solidBackgroundFillColorBase),
        );
        final actions = dialog.actionsDecoration! as BoxDecoration;
        expect(actions.color, r.solidBackgroundFillColorBase);
        expect((actions.border! as Border).top.color, r.cardStrokeColorDefault);
      },
    );
  }
}
