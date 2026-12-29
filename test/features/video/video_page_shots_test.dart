// 视频页三个平台、各种窗口的布局：没有溢出，且截图供人工对照画板（SHOT_DIR）。
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/l10n/l10n.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../app/android_test_host.dart' show shot;
import '../../shot_fonts.dart';
import 'video_page_app.dart';
import 'video_page_host.dart';

void main() {
  setUpAll(loadShotFonts);

  Future<void> run(
    WidgetTester tester,
    String name, {
    required AppPlatformStyle style,
    required Size size,
    Brightness brightness = Brightness.light,
    double scale = 1,
    Detail? detail,
    bool loading = false,
    bool sheet = false,
    String? menu,
    double scroll = 0,
    Locale? locale,
    bool detailPage = false,
  }) async {
    tester.view.padding = switch (style) {
      AppPlatformStyle.fluent => FakeViewPadding.zero,
      _ when size.height < 480 => const FakeViewPadding(left: 32, bottom: 16),
      _ => const FakeViewPadding(top: 32, bottom: 24),
    };
    // 手机的窗口占满屏幕：横着时会全屏。
    if (style != AppPlatformStyle.fluent) {
      tester.view.display.size = size;
      addTearDown(tester.view.display.reset);
    }
    if (locale != null) {
      tester.platformDispatcher.localesTestValue = [locale];
    }
    final (app, _) = await videoApp(
      tester,
      style: style,
      size: size,
      videoControls: true,
      onDetail: (_) => loading
          ? Completer<Detail>().future
          : Future.value(detail ?? videoDetail(episodes: 24)),
      progress: loading ? null : (unit: unitId(1, 3), position: 724000),
      downloaded: [
        downloadedUnit(unitId(1, 4), '第4集'),
        downloadedUnit(unitId(1, 5), '第5集'),
      ],
      app: styledVideoApp(style, brightness, scale),
    );
    app.router.push(
      detailPage
          ? VideoRoutes.detail(videoSource, videoItem)
          : VideoRoutes.play(videoSource, videoItem),
      extra: const SearchItem(id: videoItem, title: videoTitle),
    );
    await pumpFrames(tester, 20);
    if (sheet) {
      await tester.tap(find.textContaining(' ›'));
      await pumpFrames(tester, 20);
    }
    if (scroll > 0) {
      final wheel = TestPointer(9, PointerDeviceKind.mouse)
        ..hover(const Offset(200, 200));
      await tester.sendEventToBinding(wheel.scroll(Offset(0, scroll)));
      await pumpFrames(tester, 10);
    }
    if (style == AppPlatformStyle.fluent && !loading) {
      // 鼠标移到画面上，控件才显示。
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(200, 200));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(const Offset(220, 220));
      await pumpFrames(tester, 10);
      if (menu != null) {
        await tester.tap(find.text(menu).hitTestable());
        await pumpFrames(tester, 10);
      }
    }
    expect(tester.takeException(), isNull, reason: name);
    await shot(tester, find.byKey(videoShotBoundary), name);
    await closeVideoApp(tester, app);
  }

  testWidgets('fluent 菜单在浅色模式下也是深色', (tester) async {
    await run(
      tester,
      'fluent-menu',
      style: AppPlatformStyle.fluent,
      size: const Size(1280, 800),
      menu: '1.0×',
    );
  });
  for (final (name, size) in const [
    ('fluent-low-scrolled', Size(1301, 714)),
    ('fluent-narrow-scrolled', Size(860, 600)),
  ]) {
    testWidgets('$name 滚到底', (tester) async {
      await run(
        tester,
        name,
        style: AppPlatformStyle.fluent,
        size: size,
        scroll: 200,
      );
    });
  }
  testWidgets('fluent 画面窄于 640', (tester) async {
    await run(
      tester,
      'fluent-compact',
      style: AppPlatformStyle.fluent,
      size: const Size(560, 800),
    );
  });

  for (final style in AppPlatformStyle.values) {
    final windows = style == AppPlatformStyle.fluent;
    final cases = <String, (Size, {Detail? detail, bool loading, bool sheet})>{
      if (windows) ...{
        'wide': (
          const Size(1280, 800),
          detail: null,
          loading: false,
          sheet: false,
        ),
        'narrow': (
          const Size(720, 900),
          detail: null,
          loading: false,
          sheet: false,
        ),
        'low': (
          const Size(1301, 714),
          detail: null,
          loading: false,
          sheet: false,
        ),
        'low-narrow': (
          const Size(860, 600),
          detail: null,
          loading: false,
          sheet: false,
        ),
        'short': (
          const Size(1100, 480),
          detail: null,
          loading: false,
          sheet: false,
        ),
        'loading': (
          const Size(1280, 800),
          detail: null,
          loading: true,
          sheet: false,
        ),
      } else ...{
        'phone': (
          const Size(390, 844),
          detail: null,
          loading: false,
          sheet: false,
        ),
        'sheet': (
          const Size(390, 844),
          detail: null,
          loading: false,
          sheet: true,
        ),
        'single': (
          const Size(390, 844),
          detail: videoDetail(lines: 1, episodes: 1),
          loading: false,
          sheet: false,
        ),
        'loading': (
          const Size(390, 844),
          detail: null,
          loading: true,
          sheet: false,
        ),
        'landscape': (
          const Size(844, 390),
          detail: null,
          loading: false,
          sheet: false,
        ),
        'tablet': (
          const Size(1280, 800),
          detail: null,
          loading: false,
          sheet: false,
        ),
        'tablet-sheet': (
          const Size(1280, 800),
          detail: null,
          loading: false,
          sheet: true,
        ),
        'tablet-single': (
          const Size(1280, 800),
          detail: videoDetail(lines: 1, episodes: 1),
          loading: false,
          sheet: false,
        ),
        'tablet-loading': (
          const Size(1280, 800),
          detail: null,
          loading: true,
          sheet: false,
        ),
        'tablet-portrait': (
          const Size(800, 1280),
          detail: null,
          loading: false,
          sheet: false,
        ),
      },
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      testWidgets('${style.name} $key', (tester) async {
        await run(
          tester,
          '${style.name}-$key',
          style: style,
          size: value.$1,
          detail: value.detail,
          loading: value.loading,
          sheet: value.sheet,
        );
      });
    }
    for (final locale in const [localeZhHans, localeZhHant, localeEn]) {
      final tag = locale.scriptCode ?? locale.languageCode;
      for (final (key, size, scale, sheet, detailPage) in [
        if (windows) ...[
          ('wide', const Size(1280, 800), 1.0, false, false),
          ('compact', const Size(560, 800), 1.0, false, false),
          ('large', const Size(1280, 800), 2.0, false, false),
          ('detail', const Size(1280, 800), 1.0, false, true),
        ] else ...[
          ('phone', const Size(390, 844), 1.0, false, false),
          ('sheet', const Size(390, 844), 1.0, true, false),
          ('landscape', const Size(844, 390), 1.0, false, false),
          ('tablet', const Size(1280, 800), 1.0, false, false),
          ('tablet-large', const Size(1280, 800), 2.0, false, false),
          ('large', const Size(390, 844), 2.0, false, false),
          ('detail', const Size(390, 844), 1.0, false, true),
        ],
      ]) {
        testWidgets(
          '${style.name} $tag $key',
          (tester) async {
            await run(
              tester,
              '${style.name}-$tag-$key',
              style: style,
              size: size,
              scale: scale,
              sheet: sheet,
              detailPage: detailPage,
              locale: locale,
            );
          },
          // 测试字体每个字母都是方块，比真实字体宽一倍，英文是否放得下只能用真实字体看。
          skip: locale == localeEn && !shotFontsLoaded,
        );
      }
    }
    testWidgets('${style.name} 深色', (tester) async {
      await run(
        tester,
        '${style.name}-dark',
        style: style,
        size: windows ? const Size(1280, 800) : const Size(390, 844),
        brightness: Brightness.dark,
      );
    });
    testWidgets('${style.name} 字体 200%', (tester) async {
      await run(
        tester,
        '${style.name}-large',
        style: style,
        size: windows ? const Size(1280, 800) : const Size(390, 844),
        scale: 2,
      );
    });
  }
}
