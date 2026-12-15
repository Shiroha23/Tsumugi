import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/features/search/search_page.dart';
import 'package:tsumugi/app/sidebar.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/settings/appearance_page.dart';

import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/app_route_page.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

Future<AppHarness> _pumpApp(
  WidgetTester tester, {
  Size size = const Size(400, 800),
  String location = Routes.library,
}) async {
  final app = AppHarness(
    FakeFactory(),
    style: defaultTargetPlatform == TargetPlatform.iOS
        ? AppPlatformStyle.cupertino
        : AppPlatformStyle.fluent,
    overrides: [repositoryUpdateSchedulerProvider.overrideWith((ref) {})],
  );
  app.router.go(location);
  await app.pump(tester, size: size, app: const TsumugiApp());
  return app;
}

bool _isFading(Widget widget) => switch (widget) {
  FadeTransition(:final opacity) => opacity.value < 1,
  Opacity(:final opacity) => opacity < 1,
  _ => false,
};

Finder _inFlightFade(Finder content) => find.ancestor(
  of: content,
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is FadeTransition &&
        widget.opacity.value > 0 &&
        widget.opacity.value < 1,
  ),
);

void main() {
  testWidgets('减弱动态效果时，只使用 83 ms 线性淡入淡出', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final app = await _pumpApp(tester, size: const Size(1280, 800));
    await tester.tap(find.byKey(const ValueKey('sidebar-settings')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 41));
    expect(find.text('外观'), findsOneWidget);
    expect(
      tester
          .widget<FadeTransition>(_inFlightFade(find.text('外观')))
          .opacity
          .value,
      closeTo(41 / 83, .01),
    );
    expect(find.byType(f.EntrancePageTransition), findsNothing);
    await tester.pumpAndSettle();

    await tester.tap(find.text('外观'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final page = find.byType(AppearancePage);
    expect(page, findsOneWidget);
    final route = ModalRoute.of(tester.element(page))!;
    expect(route.transitionDuration, const Duration(milliseconds: 83));
    await tester.pumpAndSettle();
    expect(route.animation!.isCompleted, isTrue);
    expect(find.byWidgetPredicate(_isFading), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('1280×800 下压栈与返回只移动内容，保留 Layer', (tester) async {
    final app = await _pumpApp(tester, size: const Size(1280, 800));
    unawaited(app.router.push<void>(Routes.search));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final search = find.byType(SearchPage);
    final fade = _inFlightFade(search);
    expect(fade, findsOneWidget);
    expect(
      find.ancestor(of: fade, matching: find.byType(WindowLayer)),
      findsOneWidget,
    );
    expect(
      find.ancestor(of: fade, matching: find.byType(f.EntrancePageTransition)),
      findsOneWidget,
    );
    final initialOpacity = tester.widget<FadeTransition>(fade).opacity.value;
    expect(initialOpacity, closeTo(.4, .001));

    void expectStationarySidebars() {
      final sidebars = find.byType(AppSidebar);
      expect(sidebars, findsWidgets);
      expect(
        find.ancestor(
          of: sidebars,
          matching: find.byWidgetPredicate(_isFading),
        ),
        findsNothing,
      );
      for (final sidebar in tester.elementList(sidebars)) {
        expect(
          sidebar.findAncestorWidgetOfExactType<SlideTransition>(),
          isNull,
        );
        expect(sidebar.findAncestorWidgetOfExactType<Transform>(), isNull);
      }
    }

    expectStationarySidebars();
    await tester.pumpAndSettle();
    app.router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      tester.widget<FadeTransition>(fade).opacity.value,
      closeTo(initialOpacity, 0.001),
    );
    expectStationarySidebars();
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    await app.dispose(tester);
  });

  testWidgets('同级分支使用进入转场，外观压栈使用钻取转场', (tester) async {
    final app = await _pumpApp(tester, size: const Size(1280, 800));
    final bar = find.byKey(const ValueKey('sidebar-settings'));
    final barPosition = tester.getTopLeft(bar);
    await tester.tap(bar);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    final branchFade = _inFlightFade(find.text('外观'));
    expect(tester.widget<FadeTransition>(branchFade).opacity.value, .3);
    expect(
      find.ancestor(
        of: branchFade,
        matching: find.byType(f.EntrancePageTransition),
      ),
      findsOneWidget,
    );
    expect(tester.getTopLeft(bar), barPosition);
    expect(_inFlightFade(bar), findsNothing);
    await tester.pumpAndSettle();

    await tester.tap(find.text('外观'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_inFlightFade(find.byType(AppearancePage)), findsOneWidget);
    expect(
      find.ancestor(
        of: _inFlightFade(find.byType(AppearancePage)),
        matching: find.byType(f.DrillInPageTransition),
      ),
      findsOneWidget,
    );
    expect(_inFlightFade(bar), findsNothing);
    expect(tester.getTopLeft(bar), barPosition);
    await tester.pumpAndSettle();
    await app.dispose(tester);
  });

  testWidgets('iOS 从导航轨外的屏幕左边缘拖动，短拖取消、过半返回', (tester) async {
    final app = await _pumpApp(
      tester,
      size: const Size(700, 800),
      location: MeRoutes.root,
    );
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    final page = find.byType(AppearancePage);

    final shortDrag = await tester.startGesture(const Offset(1, 400));
    await shortDrag.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(_inFlightFade(page), findsOneWidget);
    await shortDrag.cancel();
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, MeRoutes.appearance);

    final drag = await tester.startGesture(const Offset(1, 400));
    await drag.moveBy(const Offset(400, 0));
    await tester.pump();
    expect(app.router.state.uri.path, MeRoutes.appearance);
    expect(
      tester.widget<FadeTransition>(_inFlightFade(page)).opacity.value,
      lessThan(0.5),
    );
    await drag.up();
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, MeRoutes.root);

    final navigator = Navigator.of(tester.element(find.text('外观')));
    unawaited(
      navigator.push<void>(
        AppPageRoute<void>.imperative(
          builder: (_) => const Scaffold(body: Text('单独压栈的页面')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('单独压栈的页面'), findsOneWidget);
    await tester.dragFrom(const Offset(1, 400), const Offset(420, 0));
    await tester.pumpAndSettle();
    expect(find.text('单独压栈的页面'), findsNothing);
    await app.dispose(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  // go_router 的 StatefulShellBranch 默认 notifyRootObserver，根导航器的观察者
  // 也会收到分支导航器的顶层变化，边缘返回因此能找到分支内的页面。
  testWidgets('iOS 分支导航器内的页面也能从左边缘右滑返回', (tester) async {
    final app = await _pumpApp(tester, location: Routes.sources);
    app.router.go('/sources/manage');
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/sources/manage');
    await tester.dragFrom(const Offset(1, 400), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, Routes.sources);
    await app.dispose(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('Windows Esc、Alt+← 和鼠标侧键返回，搜索框内 Esc 留给输入框', (tester) async {
    final app = await _pumpApp(
      tester,
      location: MeRoutes.root,
      size: const Size(1200, 800),
    );
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, MeRoutes.root);

    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, MeRoutes.root);

    unawaited(app.router.push<void>(Routes.search));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('sidebar-search')),
        matching: find.byType(EditableText),
      ),
      '测试',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, Routes.search);

    final mouse = await tester.startGesture(
      const Offset(300, 400),
      kind: PointerDeviceKind.mouse,
      buttons: kBackMouseButton,
    );
    await mouse.up();
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, MeRoutes.root);
    await app.dispose(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
