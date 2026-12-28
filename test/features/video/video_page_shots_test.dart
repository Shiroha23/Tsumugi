// 视频页三个平台、各种窗口的布局：没有溢出，且截图供人工对照画板（SHOT_DIR）。
import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../app/android_test_host.dart' show shot;
import '../../shot_fonts.dart';
import 'video_page_host.dart';

const _boundary = ValueKey('video-shot');

Widget _app(AppPlatformStyle style, Brightness brightness, double scale) =>
    Consumer(
      builder: (context, ref, _) {
        final theme = buildTheme(brightness, style: style).copyWith(
          platform: switch (style) {
            AppPlatformStyle.material => TargetPlatform.android,
            AppPlatformStyle.cupertino => TargetPlatform.iOS,
            AppPlatformStyle.fluent => TargetPlatform.windows,
          },
        );
        Widget frame(BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(key: _boundary, child: child!),
        );
        final router = ref.watch(routerProvider);
        return style == AppPlatformStyle.fluent
            ? f.FluentApp.router(
                debugShowCheckedModeBanner: false,
                theme: buildFluentTheme(brightness, null, false),
                routerConfig: router,
                builder: (context, child) => Theme(
                  data: theme,
                  child: ScaffoldMessenger(child: frame(context, child)),
                ),
              )
            : MaterialApp.router(
                debugShowCheckedModeBanner: false,
                theme: theme,
                routerConfig: router,
                builder: frame,
              );
      },
    );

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
  }) async {
    tester.view.padding = switch (style) {
      AppPlatformStyle.fluent => FakeViewPadding.zero,
      _ when size.height < 480 => const FakeViewPadding(left: 32, bottom: 16),
      _ => const FakeViewPadding(top: 32, bottom: 24),
    };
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
      app: _app(style, brightness, scale),
    );
    app.router.push(
      VideoRoutes.item(videoSource, videoItem),
      extra: const SearchItem(id: videoItem, title: videoTitle),
    );
    await pumpFrames(tester, 20);
    if (sheet) {
      await tester.tap(find.text('详情 ›'));
      await pumpFrames(tester, 20);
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
    await shot(tester, find.byKey(_boundary), name);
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
        'short': (
          const Size(1100, 560),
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
        'landscape-sheet': (
          const Size(844, 390),
          detail: null,
          loading: false,
          sheet: true,
        ),
        'tablet': (
          const Size(1280, 800),
          detail: null,
          loading: false,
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
