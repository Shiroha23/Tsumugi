import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/sidebar.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/features/search/search_page.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/window_class.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';

const _compact = Size(400, 800);
const _medium = Size(700, 800);
const _expanded = Size(1200, 800);

Future<AppHarness> _pump(WidgetTester tester, Size size) async {
  final app = AppHarness(
    FakeFactory(FakeSource.new),
    style: AppPlatformStyle.fluent,
  );
  await app.pump(tester, size: size);
  return app;
}

Finder _sidebar(SidebarItem item) =>
    find.byKey(ValueKey('sidebar-${item.name}'));

bool _selected(WidgetTester tester, SidebarItem item) => tester
    .widgetList<Semantics>(
      find.descendant(of: _sidebar(item), matching: find.byType(Semantics)),
    )
    .singleWhere((s) => s.properties.selected != null)
    .properties
    .selected!;

void main() {
  test('按宽度分三档', () {
    expect(WindowClass.fromWidth(360), WindowClass.compact);
    expect(WindowClass.fromWidth(599.9), WindowClass.compact);
    expect(WindowClass.fromWidth(600), WindowClass.medium);
    expect(WindowClass.fromWidth(839.9), WindowClass.medium);
    expect(WindowClass.fromWidth(840), WindowClass.expanded);
  });

  test('旧地址重定向到新地址，其他地址不变', () {
    String? r(String s) => legacyRedirect(Uri.parse(s));
    expect(r('/explore'), '/sources');
    expect(r('/settings'), '/me');
    expect(r('/settings/about'), '/me/about');
    expect(r('/settings/sync?x=1'), '/me/sync?x=1');
    expect(r('/settingsx'), isNull);
    expect(r('/library'), isNull);
    expect(r('/search?q=星'), isNull);
    expect(r('/sources/manage'), isNull);
  });

  test('侧栏按地址选中', () {
    expect(sidebarSelection('/library'), SidebarItem.library);
    expect(sidebarSelection('/me/history'), SidebarItem.history);
    expect(sidebarSelection('/me/downloads'), SidebarItem.downloads);
    expect(sidebarSelection('/sources'), SidebarItem.sources);
    expect(sidebarSelection('/sources/manage'), SidebarItem.sources);
    expect(sidebarSelection('/me'), SidebarItem.settings);
    expect(sidebarSelection('/me/about'), SidebarItem.settings);
    expect(sidebarSelection('/source/a'), isNull);
  });

  testWidgets('窄屏：底部导航三项，切换收藏 / 源 / 我的', (tester) async {
    final app = await _pump(tester, _compact);
    expect(find.byType(AppNavigationBar), findsOneWidget);
    expect(
      tester
          .widget<AppNavigationBar>(find.byType(AppNavigationBar))
          .destinations,
      hasLength(3),
    );
    expect(find.byType(AppNavigationRail), findsNothing);
    expect(_sidebar(SidebarItem.library), findsNothing);
    expect(find.text('还没有收藏'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-entry')), findsOneWidget);

    await tester.tap(find.text('源'));
    await tester.pumpAndSettle();
    expect(find.textContaining('还没有启用的源'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '管理'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/sources/manage');
    expect(find.text('还没有安装任何源'), findsOneWidget);

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, '历史'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '下载'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'WebDAV 同步'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, '下载'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me/downloads');
    expect(find.text('已下载内容'), findsOneWidget);
    expect(find.text('还没有下载的内容'), findsOneWidget);

    // 搜索入口打开搜索页，返回回到原处。
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-entry')));
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    expect(find.byType(AppNavigationBar), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('中等宽度：侧边导航栏三项', (tester) async {
    final app = await _pump(tester, _medium);
    expect(find.byType(AppNavigationRail), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.byType(AppNavigationBar), findsNothing);
    expect(_sidebar(SidebarItem.library), findsNothing);
    expect(find.byKey(const ValueKey('search-entry')), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('侧栏已选中项悬停时保留选中灰底与正常文字颜色', (tester) async {
    final app = await _pump(tester, _expanded);
    final tile = _sidebar(SidebarItem.library);
    final colors = AppColors.of(tester.element(tile));
    final material = find.descendant(of: tile, matching: find.byType(Material));
    final label = find.descendant(of: tile, matching: find.text('收藏'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);

    expect(tester.widget<Material>(material).color, colors.selected);
    await mouse.addPointer(location: tester.getCenter(tile));
    await tester.pumpAndSettle();
    expect(tester.widget<Material>(material).color, colors.selected);
    expect(DefaultTextStyle.of(tester.element(label)).style.color, colors.text);

    await mouse.removePointer();
    await app.dispose(tester);
  });

  testWidgets('宽屏：侧栏含搜索框、历史与下载，按地址选中', (tester) async {
    final app = await _pump(tester, _expanded);
    expect(find.byType(AppNavigationRail), findsNothing);
    expect(find.byType(AppNavigationBar), findsNothing);
    expect(find.byKey(const ValueKey('sidebar-search')), findsOneWidget);
    // 宽屏时搜索框在侧栏，页面内不再显示搜索入口。
    expect(find.byKey(const ValueKey('search-entry')), findsNothing);
    expect(_selected(tester, SidebarItem.library), isTrue);

    await tester.tap(_sidebar(SidebarItem.history));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me/history');
    expect(find.text('还没有阅读记录'), findsOneWidget);
    expect(_selected(tester, SidebarItem.history), isTrue);
    expect(_selected(tester, SidebarItem.library), isFalse);

    await tester.tap(_sidebar(SidebarItem.downloads));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me/downloads');
    expect(_selected(tester, SidebarItem.downloads), isTrue);

    await tester.tap(_sidebar(SidebarItem.settings));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me');
    expect(_selected(tester, SidebarItem.settings), isTrue);

    await tester.tap(_sidebar(SidebarItem.sources));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/sources');
    expect(_selected(tester, SidebarItem.sources), isTrue);

    await tester.tap(_sidebar(SidebarItem.library));
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('宽屏：侧栏「源」分组列出最近打开的前 8 个源，管理与全部源可达', (tester) async {
    final ids = [for (var i = 0; i < 10; i++) 'com.example.s$i'];
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.fluent,
      explorePreferences: MemoryExplorePreferencesStore(
        ExplorePreferences().opened(ids[9], 100).opened(ids[8], 200),
      ),
    );
    await app.install(tester, [
      for (final (i, id) in ids.indexed)
        fakeManifestJson(id, name: '源$i', explore: true),
      fakeManifestJson('com.example.plain', name: '只搜'),
    ]);
    await app.pump(tester, size: _expanded);
    Finder source(String id) => find.byKey(ValueKey('sidebar-source-$id'));

    // 最近打开的在前，其余按注册表顺序；只支持搜索的源不列出。
    final listed = [
      for (final id in ids)
        if (source(id).evaluate().isNotEmpty) id,
    ];
    expect(listed.length, sidebarSourceLimit);
    expect(listed, containsAll([ids[8], ids[9]]));
    expect(source('com.example.plain'), findsNothing);
    expect(
      tester.getTopLeft(source(ids[8])).dy,
      lessThan(tester.getTopLeft(source(ids[9])).dy),
    );
    expect(
      tester.getTopLeft(source(ids[9])).dy,
      lessThan(tester.getTopLeft(source(ids[0])).dy),
    );
    expect(find.text('全部源（10）'), findsOneWidget);

    await tester.tap(source(ids[0]));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/source/${ids[0]}');

    app.router.go('/sources');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sidebar-manage')));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/sources/manage');
    expect(find.text('源管理'), findsOneWidget);
    expect(_selected(tester, SidebarItem.sources), isTrue);
    await app.dispose(tester);
  });

  test('侧栏按地址选中源', () {
    expect(sidebarSourceOf('/source/com.example.a'), 'com.example.a');
    expect(sidebarSourceOf('/source/com.example.a/page/x'), 'com.example.a');
    expect(sidebarSourceOf('/sources'), isNull);
    expect(sidebarSourceOf('/library'), isNull);
  });

  testWidgets('宽屏：侧栏搜索占位文字、图标与快捷键垂直居中', (tester) async {
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.fluent,
    );
    for (final brightness in Brightness.values) {
      await app.pump(
        tester,
        size: _expanded,
        app: MaterialApp(
          theme: buildTheme(brightness),
          home: const Scaffold(body: AppSidebar(location: '/library')),
        ),
      );
      final field = find.byKey(const ValueKey('sidebar-search'));
      double centerY(Finder matching) =>
          tester.getCenter(find.descendant(of: field, matching: matching)).dy;

      final iconCenter = centerY(find.byIcon(Icons.search));
      expect(centerY(find.text('搜索')), closeTo(iconCenter, 1));
      expect(centerY(find.text('Ctrl K')), closeTo(iconCenter, 1));
    }
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('宽屏：侧栏搜索框回车进入搜索页并带入关键词', (tester) async {
    final app = await _pump(tester, _expanded);
    final field = find.byKey(const ValueKey('sidebar-search'));
    await tester.enterText(field, '  ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsNothing);

    await tester.enterText(field, '星');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    expect(app.router.state.uri.toString(), '/search?q=%E6%98%9F');
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byType(SearchPage),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '星',
    );
    await app.dispose(tester);
  });

  testWidgets('Command+K：宽屏聚焦侧栏搜索框，窄屏打开搜索页', (tester) async {
    var app = await _pump(tester, _expanded);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    final field = tester.widget<AppTextField>(
      find.byKey(const ValueKey('sidebar-search')),
    );
    expect(field.focusNode!.hasFocus, isTrue);
    // Esc 清空并失焦。
    await tester.enterText(find.byKey(const ValueKey('sidebar-search')), '星');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field.controller!.text, isEmpty);
    expect(field.focusNode!.hasFocus, isFalse);
    await app.dispose(tester);

    app = await _pump(tester, _compact);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('旧地址经路由重定向', (tester) async {
    final app = await _pump(tester, _compact);
    app.router.go('/settings');
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me');
    expect(find.widgetWithText(ListTile, 'WebDAV 同步'), findsOneWidget);

    app.router.go('/explore');
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/sources');

    // 直接打开（没有可返回的页面）的搜索页显示「关闭」，回到书架。
    app.router.go('/search');
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/library');
    await app.dispose(tester);
  });

  group('外壳之外的页面（§4.7 第 3 步）', () {
    const comic = 'com.example.comic';

    Future<AppHarness> open(WidgetTester tester, Size size) async {
      final app = AppHarness(
        FakeFactory(
          (manifest) => FakeSource(
            manifest,
            onDetail: (id) async => Detail(
              id: id,
              title: '星之书',
              units: [
                for (var i = 0; i < 6; i++) Unit(id: 'u$i', title: '第 $i 话'),
              ],
            ),
          ),
        ),
        style: AppPlatformStyle.fluent,
      );
      await app.install(tester, [
        fakeManifestJson(comic, name: '漫画源', explore: true),
      ]);
      await app.pump(tester, size: size);
      return app;
    }

    testWidgets('宽屏：搜索、源应用、详情带侧栏，侧栏跳转离开当前页面栈', (tester) async {
      final app = await open(tester, _expanded);
      for (final location in [
        '/search',
        '/source/$comic',
        ComicRoutes.detail(comic, 'item-1'),
      ]) {
        unawaited(app.router.push(location));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('sidebar-search')), findsOneWidget);
        expect(_sidebar(SidebarItem.library), findsOneWidget);
      }
      // 在源应用里，侧栏选中当前源。
      app.router.go('/source/$comic');
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<Semantics>(
              find.descendant(
                of: find.byKey(const ValueKey('sidebar-source-$comic')),
                matching: find.byType(Semantics),
              ),
            )
            .singleWhere((s) => s.properties.selected != null)
            .properties
            .selected,
        isTrue,
      );
      await tester.tap(_sidebar(SidebarItem.library));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/library');
      expect(find.text('还没有收藏'), findsOneWidget);
      await app.dispose(tester);
    });

    testWidgets('宽屏 Command+K 在外壳之外的页面聚焦侧栏搜索框', (tester) async {
      final app = await open(tester, _expanded);
      unawaited(app.router.push('/source/$comic'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      final field = tester.widget<AppTextField>(
        find.byKey(const ValueKey('sidebar-search')),
      );
      expect(field.focusNode!.hasFocus, isTrue);
      await app.dispose(tester);
    });

    for (final size in [_medium, _compact]) {
      testWidgets('宽度 ${size.width.toInt()}：这些页面全屏，不带侧栏', (tester) async {
        final app = await open(tester, size);
        for (final location in [
          '/search',
          '/source/$comic',
          ComicRoutes.detail(comic, 'item-1'),
        ]) {
          unawaited(app.router.push(location));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('sidebar-search')), findsNothing);
          expect(find.byType(AppNavigationRail), findsNothing);
          expect(find.byType(AppNavigationBar), findsNothing);
        }
        await app.dispose(tester);
      });
    }

    testWidgets('详情：内容区够宽时左右两栏，章节多列', (tester) async {
      final app = await open(tester, const Size(1400, 900));
      unawaited(app.router.push(ComicRoutes.detail(comic, 'item-1')));
      await tester.pumpAndSettle();
      final info = find.byKey(const ValueKey('detail-info-column'));
      final units = find.byKey(const ValueKey('detail-units-column'));
      expect(info, findsOneWidget);
      expect(units, findsOneWidget);
      expect(
        find.descendant(of: info, matching: find.text('开始阅读')),
        findsOneWidget,
      );
      // 章节多列：前两话在同一行。
      expect(
        tester.getTopLeft(find.text('第 0 话')).dy,
        tester.getTopLeft(find.text('第 1 话')).dy,
      );
      tester.view.physicalSize = const Size(900, 900);
      await tester.pumpAndSettle();
      expect(info, findsNothing, reason: '内容区不足 720 时单栏');
      expect(find.text('第 0 话'), findsOneWidget);
      await app.dispose(tester);
    });
  });
}
