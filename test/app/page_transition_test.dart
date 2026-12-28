import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/sidebar.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/search/search_page.dart';
import 'package:tsumugi/features/settings/appearance_page.dart';
import 'package:tsumugi/features/source_app/source_app_page.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/app_route_page.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

const _sourceA = 'com.example.a';
const _sourceB = 'com.example.b';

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

double _renderOpacity(WidgetTester tester, Finder finder) {
  RenderObject? node = tester.renderObject(finder);
  var opacity = 1.0;
  while (node != null) {
    if (node is RenderOpacity) opacity *= node.opacity;
    if (node is RenderAnimatedOpacity) opacity *= node.opacity.value;
    node = node.parent;
  }
  return opacity;
}

void main() {
  testWidgets('搜索推入使用页面刷新，返回使用钻出，窗格和 Layer 保持原位', (tester) async {
    final app = await _pumpApp(tester, size: const Size(1280, 800));
    final sidebar = find.byType(AppSidebar);
    final layer = find.byType(WindowLayer);
    final sidebarState = tester.state(sidebar);
    final layerBounds = tester.getRect(layer);
    unawaited(app.router.push<void>(Routes.search));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final search = find.byType(SearchPage);
    final route = ModalRoute.of(tester.element(search))!;
    expect(route.transitionDuration.inMilliseconds, 450);
    expect(route.reverseTransitionDuration.inMilliseconds, 333);
    expect(find.ancestor(of: search, matching: layer), findsOneWidget);
    void expectStationaryFrame() {
      expect(tester.state(sidebar), same(sidebarState));
      expect(tester.getRect(layer), layerBounds);
      for (final transform in tester.widgetList<Transform>(
        find.ancestor(of: layer, matching: find.byType(Transform)),
      )) {
        expect(transform.transform.isIdentity(), isTrue);
      }
      for (final opacity in tester.widgetList<Opacity>(
        find.ancestor(of: layer, matching: find.byType(Opacity)),
      )) {
        expect(opacity.opacity, 1);
      }
    }

    expectStationaryFrame();
    await tester.pumpAndSettle();
    app.router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expectStationaryFrame();
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    await app.dispose(tester);
  });

  testWidgets('侧栏里从一个源切到另一个源使用页面刷新转场', (tester) async {
    final app = AppHarness(
      FakeFactory(
        (manifest) => FakeSource(manifest, onExplore: () async => const []),
      ),
      style: AppPlatformStyle.fluent,
      overrides: [repositoryUpdateSchedulerProvider.overrideWith((ref) {})],
    );
    await app.install(tester, [
      fakeManifestJson(_sourceA, name: '源甲', explore: true),
      fakeManifestJson(_sourceB, name: '源乙', explore: true),
    ]);
    app.router.go(SourceHomeRoutes.path(_sourceA));
    await app.pump(
      tester,
      size: const Size(1280, 800),
      app: const TsumugiApp(),
    );
    await tester.pumpAndSettle();
    Finder entry(String id) =>
        find.byWidgetPredicate((w) => w is SourceEntryPage && w.sourceId == id);
    final pageA = entry(_sourceA);
    final pageB = entry(_sourceB);
    expect(pageA, findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sidebar-source-$_sourceB')));
    await tester.pump();
    // 75 ms：旧页面淡出中，新页面尚未显示（docs/design/windows.md §7）。
    await tester.pump(const Duration(milliseconds: 75));
    expect(_renderOpacity(tester, pageA), inExclusiveRange(0, 1));
    expect(_renderOpacity(tester, pageB), 0);
    expect(
      ModalRoute.of(tester.element(pageB))!.transitionDuration.inMilliseconds,
      450,
    );
    // 225 ms：旧页面已透明，新页面不透明、正从下方上移。
    await tester.pump(const Duration(milliseconds: 150));
    if (pageA.evaluate().isNotEmpty) {
      expect(_renderOpacity(tester, pageA), 0);
    }
    expect(_renderOpacity(tester, pageB), 1);
    final midTop = tester.getTopLeft(pageB).dy;
    await tester.pumpAndSettle();
    final settledTop = tester.getTopLeft(pageB).dy;
    expect(midTop - settledTop, inExclusiveRange(0, 140));
    expect(pageA, findsNothing);
    expect(app.router.state.uri.path, SourceHomeRoutes.path(_sourceB));
    await app.dispose(tester);
  });

  testWidgets('设置一级目标切换后，外观在同一 Layer 内钻取', (tester) async {
    final app = await _pumpApp(tester, size: const Size(1280, 800));
    final bar = find.byKey(const ValueKey('sidebar-settings'));
    final barPosition = tester.getTopLeft(bar);
    await tester.tap(bar);
    await tester.pump();
    expect(tester.getTopLeft(bar), barPosition);
    await tester.pumpAndSettle();

    await tester.tap(find.text('外观'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final appearance = find.byType(AppearancePage);
    final route = ModalRoute.of(tester.element(appearance))!;
    expect(route.transitionDuration.inMilliseconds, 783);
    expect(
      find.ancestor(of: appearance, matching: find.byType(WindowLayer)),
      findsOneWidget,
    );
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

    final left = tester.getTopLeft(page).dx;
    final shortDrag = await tester.startGesture(const Offset(1, 400));
    await shortDrag.moveBy(const Offset(100, 0));
    await tester.pump();
    // 跟手时位移与手指相同。
    expect(tester.getTopLeft(page).dx - left, closeTo(100, .5));
    await shortDrag.cancel();
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, MeRoutes.appearance);

    final drag = await tester.startGesture(const Offset(1, 400));
    await drag.moveBy(const Offset(400, 0));
    await tester.pump();
    expect(app.router.state.uri.path, MeRoutes.appearance);
    expect(tester.getTopLeft(page).dx - left, closeTo(400, .5));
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
