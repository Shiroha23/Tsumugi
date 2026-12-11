import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/shell.dart';
import 'package:tsumugi/features/search/search_page.dart';
import 'package:tsumugi/shared/widgets/window_class.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

const _compact = Size(400, 800);
const _medium = Size(700, 800);
const _expanded = Size(1200, 800);

Future<AppHarness> _pump(WidgetTester tester, Size size) async {
  final app = AppHarness(FakeFactory(FakeSource.new));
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
    expect(AppShell.sidebarSelection('/library'), SidebarItem.library);
    expect(AppShell.sidebarSelection('/me/history'), SidebarItem.history);
    expect(AppShell.sidebarSelection('/me/downloads'), SidebarItem.downloads);
    expect(AppShell.sidebarSelection('/sources'), SidebarItem.sources);
    expect(AppShell.sidebarSelection('/sources/manage'), SidebarItem.sources);
    expect(AppShell.sidebarSelection('/me'), SidebarItem.settings);
    expect(AppShell.sidebarSelection('/me/about'), SidebarItem.settings);
    expect(AppShell.sidebarSelection('/source/a'), isNull);
  });

  testWidgets('窄屏：底部导航三项，切换书架 / 源 / 我的', (tester) async {
    final app = await _pump(tester, _compact);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.byType(NavigationRail), findsNothing);
    expect(_sidebar(SidebarItem.library), findsNothing);
    expect(find.text('书架是空的'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-entry')), findsOneWidget);

    await tester.tap(find.text('源'));
    await tester.pumpAndSettle();
    expect(find.textContaining('没有提供分类或源应用的已启用源'), findsOneWidget);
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
    await tester.tap(find.text('书架'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-entry')));
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('书架是空的'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('中等宽度：侧边导航栏三项', (tester) async {
    final app = await _pump(tester, _medium);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(_sidebar(SidebarItem.library), findsNothing);
    expect(find.byKey(const ValueKey('search-entry')), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('宽屏：侧栏含搜索框、历史与下载，按地址选中', (tester) async {
    final app = await _pump(tester, _expanded);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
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
    expect(find.text('书架是空的'), findsOneWidget);
    await app.dispose(tester);
  });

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

  testWidgets('Ctrl+K：宽屏聚焦侧栏搜索框，窄屏打开搜索页', (tester) async {
    var app = await _pump(tester, _expanded);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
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
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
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
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/library');
    await app.dispose(tester);
  });
}
