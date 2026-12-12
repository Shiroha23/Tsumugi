import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/app_shortcuts.dart';
import 'package:tsumugi/app/back_navigation.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/sidebar.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/app/windows_chrome.dart';
import 'package:tsumugi/app/windows_window.dart';
import 'package:tsumugi/features/comic/reader/reader_route.dart';
import 'package:tsumugi/features/common/cover_action.dart';
import 'package:tsumugi/features/library/library_page.dart';
import 'package:tsumugi/features/novel/novel_routes.dart';
import 'package:tsumugi/features/search/search_page.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/shared/widgets/app_page.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

class _FakeWindow implements WindowsWindow {
  @override
  final ValueNotifier<bool> maximized = ValueNotifier(false);
  final calls = <String>[];

  @override
  void minimize() => calls.add('minimize');

  @override
  void toggleMaximized() {
    calls.add(maximized.value ? 'restore' : 'maximize');
    maximized.value = !maximized.value;
  }

  @override
  void close() => calls.add('close');

  @override
  void startDragging() => calls.add('drag');
}

Finder _captionButton(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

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

  testWidgets('宽屏标题栏与侧栏相连，窄屏和中屏跟随深色页面背景', variant: windows, (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final app = makeApp();
    final window = _FakeWindow();
    addTearDown(window.maximized.dispose);
    await app.pump(
      tester,
      size: const Size(1200, 800),
      app: TsumugiApp(window: window),
    );
    final caption = find.byKey(WindowsChrome.captionKey);
    final sidebar = find.byType(AppSidebar);
    final sidebarMaterial = find
        .descendant(of: sidebar, matching: find.byType(Material))
        .first;
    final colors = AppColors.of(tester.element(caption));
    Color captionColor() => tester.widget<ColoredBox>(caption).color;
    expect(captionColor(), colors.sidebar);
    expect(captionColor(), tester.widget<Material>(sidebarMaterial).color);
    expect(tester.getSize(caption).height, 32);
    expect(tester.getBottomLeft(caption).dy, tester.getTopLeft(sidebar).dy);
    for (final width in [700.0, 440.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      expect(captionColor(), colors.background);
    }
    await app.dispose(tester);
  });

  testWidgets('自绘窗口按钮和拖动区调用窗口服务，关闭按钮悬停变红', variant: windows, (tester) async {
    final app = makeApp();
    final window = _FakeWindow();
    addTearDown(window.maximized.dispose);
    await app.pump(tester, app: TsumugiApp(window: window));
    final close = _captionButton('关闭窗口');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(close));
    await tester.pumpAndSettle();
    final closeSurface = find.descendant(
      of: close,
      matching: find.byType(Material),
    );
    final closeIcon = find.descendant(
      of: close,
      matching: find.byIcon(Icons.close),
    );
    expect(
      tester.widget<Material>(closeSurface).color,
      const Color(0xFFC42B1C),
    );
    expect(IconTheme.of(tester.element(closeIcon)).color, Colors.white);
    await mouse.removePointer();

    for (final label in ['最小化', '最大化', '还原', '关闭窗口']) {
      final button = _captionButton(label);
      expect(tester.getSize(button), const Size(46, 32));
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    final dragArea = find.byKey(WindowsChrome.dragKey);
    await tester.drag(dragArea, const Offset(100, 0));
    await tester.pumpAndSettle();
    await tester.tap(dragArea);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(dragArea);
    await tester.pumpAndSettle();
    expect(window.calls, [
      'minimize',
      'maximize',
      'restore',
      'close',
      'drag',
      'maximize',
    ]);
    await app.dispose(tester);
  });

  testWidgets(
    'Android 和 iOS 不显示 Windows 窗口按钮',
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
    (tester) async {
      final app = makeApp();
      final window = _FakeWindow();
      addTearDown(window.maximized.dispose);
      await app.pump(tester, app: TsumugiApp(window: window));
      expect(find.byType(WindowsChrome), findsNothing);
      for (final label in ['最小化', '最大化', '关闭窗口']) {
        expect(_captionButton(label), findsNothing);
      }
      expect(window.calls, isEmpty);
      await app.dispose(tester);
    },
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
    final sheet = find.byType(BottomSheet);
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
    final menu = find.byWidgetPredicate((widget) => widget is PopupMenuItem);
    final menuActions = tester
        .widgetList<Text>(
          find.descendant(of: menu, matching: find.byType(Text)),
        )
        .map((widget) => widget.data)
        .toList();
    expect(menuActions, sheetActions);
    expect(tester.getTopLeft(menu.first).dx, closeTo(pointer.dx, 1));
    expect(tester.getTopLeft(menu.first).dy, greaterThan(pointer.dy));
    final material = tester.widget<Material>(
      find.ancestor(of: menu.first, matching: find.byType(Material)).first,
    );
    expect(material.elevation, 0);
    expect(
      material.shape,
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppColors.of(tester.element(row)).divider),
      ),
    );
    await app.dispose(tester);
  });

  for (final width in [440.0, 740.0, 1200.0]) {
    testWidgets('Ctrl+K 在宽度 $width 打开搜索', variant: windows, (tester) async {
      final app = makeApp();
      await app.pump(tester, size: Size(width, 800), app: const TsumugiApp());
      await _control(tester, LogicalKeyboardKey.keyK);
      expect(find.byType(SearchPage), findsOneWidget);
      final field = find.descendant(
        of: find.byKey(const ValueKey('search-field')),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
      await _control(tester, LogicalKeyboardKey.keyK);
      expect(find.byType(SearchPage), findsOneWidget);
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
              pageBuilder: (_, state) => AppPage<void>(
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

  testWidgets('系统高对比度切换深浅主题，减弱动态效果取消转场', variant: windows, (tester) async {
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
    expect(colors().divider, const Color(0xFF767676));
    expect(colors().coverHairline, colors().divider);
    expect(colors().focusWidth, 3);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(colors().text, Colors.white);
    expect(colors().textSecondary, Colors.white);
    expect(colors().divider, const Color(0xFFA6A6A6));

    unawaited(app.router.push<void>(Routes.search));
    await tester.pump();
    final route = ModalRoute.of(tester.element(find.byType(SearchPage)))!;
    expect(route.transitionDuration, Duration.zero);
    expect(route.reverseTransitionDuration, Duration.zero);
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
