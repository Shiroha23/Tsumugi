import 'package:fluent_ui/fluent_ui.dart' as f;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/app_shortcuts.dart';
import 'package:tsumugi/app/back_navigation.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/comic/reader/reader_route.dart';
import 'package:tsumugi/features/common/cover_action.dart';
import 'package:tsumugi/features/library/library_page.dart';
import 'package:tsumugi/features/novel/novel_routes.dart';
import 'package:tsumugi/features/search/search_page.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/shared/widgets/app_route_page.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

Future<void> _control(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

void main() {
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  AppHarness makeApp() => AppHarness(
    FakeFactory(),
    overrides: [repositoryUpdateSchedulerProvider.overrideWith((ref) {})],
  );
  testWidgets('源行的右键浮动菜单与长按面板共用操作，位置跟随指针', variant: windows, (tester) async {
    final app = makeApp();
    const id = 'com.example.desktop';
    const title = '示例源';
    await app.install(tester, [fakeManifestJson(id, name: title)]);
    app.router.go('/sources/manage');
    await app.pump(
      tester,
      size: const Size(1200, 800),
      app: const TsumugiApp(),
    );
    final row = find.byKey(const ValueKey(id));
    await tester.longPress(row);
    await tester.pumpAndSettle();
    final sheet = find.byType(f.FlyoutContent);
    final sheetActions = tester
        .widgetList<Text>(
          find.descendant(of: sheet, matching: find.byType(Text)),
        )
        .map((widget) => widget.data)
        .where((label) => label != title && label != '取消')
        .toList();
    expect(sheetActions, containsAll(['打开', '删除']));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);

    final pointer = tester.getTopLeft(row) + const Offset(28, 20);
    final mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await mouse.down(pointer);
    await mouse.up();
    await tester.pumpAndSettle();
    final menu = find.byType(f.MenuFlyout);
    final menuActions = tester
        .widgetList<Text>(
          find.descendant(of: menu, matching: find.byType(Text)),
        )
        .map((widget) => widget.data)
        .toList();
    expect(menuActions, sheetActions);
    expect(find.byType(f.MenuFlyout), findsOneWidget);
    expect(
      tester.getRect(find.byType(f.MenuFlyout)).inflate(16).contains(pointer),
      isTrue,
    );
    await app.dispose(tester);
  });

  testWidgets('拖放源清单停在安装预览，返回并取消不会写入', variant: windows, (tester) async {
    final app = makeApp();
    await app.pump(
      tester,
      size: const Size(1200, 800),
      app: const TsumugiApp(),
    );
    const channel = MethodChannel('tsumugi/window');
    final drop = tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        const MethodCall('dropFiles', [
          'test/fixtures/sources/declarative_comic.json',
        ]),
      ),
      null,
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 20 && find.text('安装源').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('安装源'), findsOneWidget);
    expect(find.text('示例漫画'), findsOneWidget);
    expect(find.text('安装'), findsOneWidget);
    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await drop;
    expect(await app.registry.getAll(), isEmpty);
    await app.dispose(tester);
  });

  testWidgets('Alt 访问窗格与命令栏，松开或 Esc 隐藏提示', variant: windows, (tester) async {
    final app = makeApp();
    await app.pump(
      tester,
      size: const Size(1200, 800),
      app: const TsumugiApp(),
    );
    expect(find.byType(f.Scrollbar), findsWidgets);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(find.text('S'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, SourcesRoutes.manage);
    expect(find.text('S'), findsNothing);
    expect(find.byKey(const ValueKey('manage-source-filter')), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(find.text('C'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('C'), findsNothing);
    expect(app.router.state.uri.path, SourcesRoutes.manage);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(find.text('下一步'), findsOneWidget);
    await app.dispose(tester);
  });

  for (final width in [600.0, 900.0]) {
    testWidgets('宽度 $width 时 Alt+Z 切换窗格', variant: windows, (tester) async {
      final app = makeApp();
      await app.pump(tester, size: Size(width, 800), app: const TsumugiApp());
      final view = tester.state<f.NavigationViewState>(
        find.byType(f.NavigationView),
      );
      bool open() => view.isMinimalPaneOpen || view.compactOverlayOpen;
      expect(open(), isFalse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(find.text('Z'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(open(), isTrue);
      await app.dispose(tester);
    });
  }

  for (final width in [440.0, 740.0, 1200.0]) {
    testWidgets('Ctrl+K 在宽度 $width 聚焦窗格搜索', variant: windows, (tester) async {
      final app = makeApp();
      await app.pump(tester, size: Size(width, 800), app: const TsumugiApp());
      await _control(tester, LogicalKeyboardKey.keyK);
      expect(find.byType(SearchPage), findsNothing);
      final field = find.byKey(const ValueKey('sidebar-search'));
      expect(tester.widget<f.TextBox>(field).focusNode!.hasFocus, isTrue);
      await tester.enterText(field, '测试');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(SearchPage), findsOneWidget);
      expect(find.byKey(const ValueKey('search-field')), findsNothing);
      await _control(tester, LogicalKeyboardKey.keyK);
      expect(find.byType(SearchPage), findsOneWidget);
      expect(tester.widget<f.TextBox>(field).focusNode!.hasFocus, isTrue);
      expect(tester.widget<f.TextBox>(field).controller!.text, '测试');
      await app.dispose(tester);
    });
  }

  testWidgets('Ctrl+W 只关闭当前阅读器', variant: windows, (tester) async {
    final app = makeApp();
    await app.pump(tester, app: const TsumugiApp());
    const id = 'com.example.desktop';
    for (final path in [
      comicReaderLocation(id, 'book', 'unit'),
      NovelRoutes.reader(id, 'book', 'unit'),
    ]) {
      unawaited(app.router.push<void>(path));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, path);
      await _control(tester, LogicalKeyboardKey.keyW);
      expect(app.router.state.uri.path, Routes.library);
    }

    await _control(tester, LogicalKeyboardKey.keyK);
    await tester.enterText(find.byKey(const ValueKey('sidebar-search')), '测试');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await _control(tester, LogicalKeyboardKey.keyW);
    expect(find.byType(SearchPage), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('Ctrl+W 可关闭全屏播放器路由', variant: windows, (tester) async {
    const detailPath = '/video/:sourceId/:itemId';
    final player = VideoRoutes.player('com.example.desktop', 'video', 'unit');
    // 用真实路由路径和 PopScope 模拟全屏行为，避免加载原生 libmpv。
    final router = GoRouter(
      observers: [BackRouteObserver()],
      initialLocation: '/video/com.example.desktop/video',
      routes: [
        GoRoute(
          path: detailPath,
          builder: (_, _) => const Text('视频详情'),
          routes: [
            GoRoute(
              path: VideoRoutes.playerPattern,
              pageBuilder: (_, state) => AppRoutePage<void>(
                key: state.pageKey,
                child: const PopScope(canPop: false, child: Text('播放器')),
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: buildTheme(Brightness.light),
        routerConfig: router,
        builder: (_, child) => AppShortcuts(router: router, child: child!),
      ),
    );
    unawaited(router.push<void>(player));
    await tester.pumpAndSettle();
    expect(find.text('播放器'), findsOneWidget);
    await _control(tester, LogicalKeyboardKey.keyW);
    expect(find.text('视频详情'), findsOneWidget);
    expect(find.text('播放器'), findsNothing);
  });

  testWidgets('系统高对比度切换深浅主题，减弱动态效果只淡入淡出', variant: windows, (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(
          highContrast: true,
          disableAnimations: true,
        );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final app = makeApp();
    await app.pump(tester, app: const TsumugiApp());
    AppColors colors() =>
        AppColors.of(tester.element(find.byType(LibraryPage)));
    expect(colors().text, Colors.black);
    expect(colors().textSecondary, Colors.black);
    expect(colors().divider, Colors.black);
    expect(colors().coverHairline, colors().divider);
    expect(colors().focusWidth, 3);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(colors().text, Colors.white);
    expect(colors().textSecondary, Colors.white);
    expect(colors().divider, Colors.white);

    unawaited(app.router.push<void>(Routes.search));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final route = ModalRoute.of(tester.element(find.byType(SearchPage)))!;
    expect(route.transitionDuration, const Duration(milliseconds: 83));
    await tester.pumpAndSettle();
    expect(route.reverseTransitionDuration, const Duration(milliseconds: 83));
    expect(route.animation!.isCompleted, isTrue);
    await app.dispose(tester);
  });

  testWidgets('Tab、方向键和回车操作封面，键盘焦点显示加粗描边', variant: windows, (tester) async {
    var opened = '';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light, highContrast: true),
        home: Scaffold(
          body: Column(
            children: [
              for (final title in ['第一张', '第二张'])
                CoverAction(
                  label: title,
                  onTap: () => opened = title,
                  child: SizedBox(width: 120, height: 80, child: Text(title)),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, '第一张');
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.position == DecorationPosition.foreground &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).border ==
                Border.all(color: Colors.black, width: 3),
      ),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, '第二张');
  });
}
