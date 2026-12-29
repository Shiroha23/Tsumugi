import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kDoubleTapTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/video/player/cupertino_video_controls.dart';
import 'package:tsumugi/features/video/player/fluent_video_controls.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/l10n/l10n.dart';
import 'package:tsumugi/shared/appearance/app_locale.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../../tooltip_finder.dart';

const videoShotBoundary = ValueKey('video-shot');

/// 按 [style] 与 [brightness] 搭好主题的完整应用；整个画面在 [videoShotBoundary] 里，供截图。
Widget styledVideoApp(
  AppPlatformStyle style,
  Brightness brightness,
  double scale,
) => Consumer(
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
      child: RepaintBoundary(
        key: videoShotBoundary,
        // Windows 的页面是透明的，底色由窗口画（无 Mica 时）。
        child: style == AppPlatformStyle.fluent
            ? ColoredBox(
                color: f.FluentTheme.of(context)
                    .resources
                    .solidBackgroundFillColorBase,
                child: child,
              )
            : child!,
      ),
    );
    final router = ref.watch(routerProvider);
    final locale = ref.watch(appLocaleProvider);
    return style == AppPlatformStyle.fluent
        ? f.FluentApp.router(
            debugShowCheckedModeBanner: false,
            theme: buildFluentTheme(brightness, null, false, locale),
            localizationsDelegates: appLocalizations,
            supportedLocales: appLocales,
            locale: locale,
            routerConfig: router,
            builder: (context, child) => Theme(
              data: theme,
              child: ScaffoldMessenger(child: frame(context, child)),
            ),
          )
        : MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: theme,
            localizationsDelegates: appLocalizations,
            supportedLocales: appLocales,
            locale: locale,
            routerConfig: router,
            builder: frame,
          );
  },
);

/// 只放一页的应用：Windows 上带 Fluent 主题，与真实应用一样；其他平台为 [MaterialApp]。
Widget hostApp(Widget home, {GlobalKey<NavigatorState>? navigatorKey}) =>
    defaultTargetPlatform == TargetPlatform.windows
    ? f.FluentApp(
        navigatorKey: navigatorKey,
        theme: buildFluentTheme(Brightness.light, null, false),
        builder: (context, child) => Theme(
          data: buildTheme(Brightness.light, style: AppPlatformStyle.fluent),
          child: ScaffoldMessenger(child: child!),
        ),
        home: home,
      )
    : MaterialApp(navigatorKey: navigatorKey, home: home);

TestGesture? _mouse;

/// Windows 的控件播放中会自动隐藏：像用户一样在画面上移动鼠标，让它显示。其他平台什么也不做。
Future<void> showDesktopControls(WidgetTester tester) async {
  if (defaultTargetPlatform != TargetPlatform.windows) return;
  final area = tester.getRect(find.byType(FluentVideoControls));
  final mouse = _mouse ??= await _addMouse(tester);
  await mouse.moveTo(area.center);
  await mouse.moveTo(area.center + const Offset(20, 0));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<TestGesture> _addMouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(() async {
    _mouse = null;
    await mouse.removePointer();
  });
  return mouse;
}

/// 安卓与 iOS：字幕与「更多」随播放控件隐藏，点一下画面让它们显示；Windows 什么都不做。
Future<void> showInlineBar(WidgetTester tester) async {
  if (defaultTargetPlatform == TargetPlatform.windows) return;
  // 安卓按钮栏的正中是空的，点不中；要看按钮本身。
  if (find
          .byType(CupertinoVideoInlineBar)
          .hitTestable()
          .evaluate()
          .isNotEmpty ||
      findTooltip('更多').hitTestable().evaluate().isNotEmpty) {
    return;
  }
  final picture = tester.getRect(find.byType(VideoTouchControls));
  await tester.tapAt(picture.centerLeft + const Offset(24, 0));
  // 双击判定结束后才当作单击，再等淡入。
  await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 300));
}

/// 安卓与 iOS 画面上名为 [label] 的菜单里的选项；控件隐藏时也读得到，没有这个菜单时为空。
List<AppMenuItem<VoidCallback>> inlineVideoMenu(
  WidgetTester tester,
  String label,
) => [
  for (final controls in tester.widgetList<VideoTouchControls>(
    find.byType(VideoTouchControls),
  ))
    for (final menu in controls.inlineMenus)
      if (menu.label == label) ...menu.items,
];
