// 安卓的外壳导航（docs/design/android.md §3、§7、§8）。
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/sidebar.dart';
import 'package:tsumugi/features/downloads/download_routes.dart';
import 'package:tsumugi/features/search/search_page.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';
import 'android_test_host.dart';

const _phone = Size(390, 844);
const _medium = Size(720, 600);
const _wide = Size(1280, 800);
const _a = 'com.example.a';
const _b = 'com.example.b';

Future<AppHarness> _open(WidgetTester tester, Size size) async {
  final app = AppHarness(
    FakeFactory(),
    style: AppPlatformStyle.material,
    overrides: [repositoryUpdateSchedulerProvider.overrideWith((ref) {})],
  );
  for (final id in [_a, _b]) {
    await app.registry.importText(fakeManifestJson(id, explore: true));
  }
  await app.pump(tester, size: size);
  return app;
}

final _open48 = findTooltip('展开导航');
final _close48 = findTooltip('收起导航');
Finder _item(SidebarItem item) => find.byKey(ValueKey('sidebar-${item.name}'));
double _railWidth(WidgetTester tester) =>
    tester.getSize(find.byType(AppAdaptiveRail).first).width;

void main() {
  testWidgets('手机：底栏高 64，留白加在下方，二级页仍显示', (tester) async {
    final app = await _open(tester, _phone);
    tester.view.padding = FakeViewPadding(
      bottom: 24 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetPadding);
    await tester.pumpAndSettle();
    final bar = find.byType(AppNavigationBar);
    expect(tester.getSize(bar).height, 64 + 24);
    for (final location in [
      '/me/history',
      '/me/appearance',
      SourcesRoutes.manage,
      DownloadRoutes.item(_a, 'x', inShell: true),
    ]) {
      app.router.go(location);
      await tester.pumpAndSettle();
      expect(bar.hitTestable(), findsOneWidget, reason: location);
    }
    // 旧的下载章节地址重定向到新地址。
    app.router.go(DownloadRoutes.item(_a, 'x'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me/downloads/$_a/x');
    await app.dispose(tester);
  });

  testWidgets('底栏读屏：标签页、选中、第几个', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      androidHost(
        AppNavigationBar(
          selectedIndex: 1,
          onDestinationSelected: (_) {},
          destinations: const [
            AppNavigationDestination(icon: Icon(Icons.home), label: '甲'),
            AppNavigationDestination(icon: Icon(Icons.list), label: '乙'),
          ],
        ),
      ),
    );
    final node = tester.getSemantics(find.bySemanticsLabel(RegExp('^乙')));
    expect(node.role, SemanticsRole.tab);
    expect(node.flagsCollection.isSelected.toBoolOrNull(), isTrue);
    expect(node.label, contains('2'));
    handle.dispose();
  });

  testWidgets('底栏文字放大到 200% 时变高，不溢出', (tester) async {
    await tester.pumpWidget(
      androidHost(
        AppNavigationBar(
          selectedIndex: 0,
          onDestinationSelected: (_) {},
          destinations: const [
            AppNavigationDestination(icon: Icon(Icons.home), label: '收藏'),
            AppNavigationDestination(icon: Icon(Icons.list), label: '很长的标签名称'),
            AppNavigationDestination(icon: Icon(Icons.list), label: '丙'),
          ],
        ),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(AppNavigationBar)).height, 80);
  });

  testWidgets('手机顶层页：搜索栏固定，内容滚到下方时换底色', (tester) async {
    final app = await _open(tester, _phone);
    final entry = find.byKey(const ValueKey('search-entry')).hitTestable();
    final scheme = schemeOf(tester);
    Color area() => tester
        .widget<ColoredBox>(
          find
              .descendant(
                of: find.byType(AppSearchHeader).hitTestable(),
                matching: find.byType(ColoredBox),
              )
              .first,
        )
        .color;
    app.router.go('/sources');
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(area(), scheme.surface);
    final top = tester.getTopLeft(entry);
    // 内容不足一屏时无法滚动，所以缩小窗口高度。
    tester.view.physicalSize = Size(
      390 * tester.view.devicePixelRatio,
      260 * tester.view.devicePixelRatio,
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).hitTestable(),
      const Offset(0, -60),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(entry), top);
    expect(area(), scheme.surfaceContainer);
    await tester.tap(findTooltip('源管理'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, SourcesRoutes.manage);
    await app.dispose(tester);
  });

  testWidgets('600–839：收起的导航轨与临时展开', (tester) async {
    final app = await _open(tester, _medium);
    expect(_railWidth(tester), 96);
    expect(tester.getCenter(_open48), const Offset(48, 68));
    final search = find.byType(AppRailSearchButton);
    expect(tester.getRect(search), const Rect.fromLTWH(20, 100, 56, 56));
    final library = find.byKey(const ValueKey('sidebar-library'));
    // 搜索按钮下 20，项内上边距 6，指示器高 32。
    expect(tester.getCenter(library), const Offset(48, 176 + 6 + 16));
    expect(find.byKey(const ValueKey('search-entry')), findsNothing);

    // 在二级页上临时展开，返回键先收起导航轨。
    app.router.go('/me/history');
    await tester.pumpAndSettle();
    await tester.tap(_open48);
    await tester.pump();
    // 从收起的宽度加宽，不是从屏幕外滑入。
    double modalWidth() =>
        tester.getSize(find.byType(AppAdaptiveRail).last).width;
    expect(modalWidth(), 96);
    await tester.pump(const Duration(milliseconds: 48));
    expect(modalWidth(), inExclusiveRange(150, 280));
    expect(tester.getTopLeft(find.byType(AppAdaptiveRail).last), Offset.zero);
    await tester.pumpAndSettle();
    expect(find.text('常用源'), findsOneWidget);
    expect(
      tester.getSize(find.byType(AppAdaptiveRail).last).width,
      AppAdaptiveRail.expandedWidth,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('常用源'), findsNothing);
    expect(app.router.state.uri.path, '/me/history');

    // Esc 与点遮罩也能收起。
    await tester.tap(_open48);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('常用源'), findsNothing);
    await tester.tap(_open48);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(600, 300));
    await tester.pumpAndSettle();
    expect(find.text('常用源'), findsNothing);
    expect(app.router.state.uri.path, '/me/history');

    // 选中一项后收起并跳转。
    await tester.tap(_open48);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sidebar-source-$_a')));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/source/$_a');
    expect(find.text('常用源'), findsNothing);
    app.router.go('/library');
    await tester.pumpAndSettle();
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('收起的导航轨与底栏一样保留各分支打开的页面', (tester) async {
    final app = await _open(tester, _medium);
    app.router.go('/me/appearance');
    await tester.pumpAndSettle();
    await tester.tap(_item(SidebarItem.library));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/library');
    await tester.tap(_item(SidebarItem.settings));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me/appearance');
    // 再点一次回到「我的」。
    await tester.tap(_item(SidebarItem.settings));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me');
    await app.dispose(tester);
  });

  testWidgets('临时展开时改变窗口宽度，导航轨随之关闭', (tester) async {
    for (final size in [_phone, _wide]) {
      final app = await _open(tester, _medium);
      await tester.tap(_open48);
      await tester.pumpAndSettle();
      expect(find.byType(AppAdaptiveRail), findsNWidgets(2));
      tester.view.physicalSize = size * tester.view.devicePixelRatio;
      await tester.pumpAndSettle();
      expect(
        find.byType(AppAdaptiveRail),
        size == _phone ? findsNothing : findsOneWidget,
      );
      expect(app.router.state.uri.path, '/library');
      await app.dispose(tester);
    }
  });

  testWidgets('导航轨搜索栏里的方向键移动光标', (tester) async {
    final app = await _open(tester, _wide);
    final field = find.byKey(const ValueKey('sidebar-search'));
    await tester.enterText(field, '星之');
    final editable = tester.state<EditableTextState>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    expect(editable.textEditingValue.selection.baseOffset, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(editable.textEditingValue.selection.baseOffset, 1);
    expect(editable.widget.focusNode.hasFocus, isTrue);
    await app.dispose(tester);
  });

  testWidgets('≥ 840：展开的导航轨，尺寸、顺序与选中的源', (tester) async {
    final app = await _open(tester, _wide);
    expect(_railWidth(tester), 280);
    expect(tester.getCenter(_close48), const Offset(36, 72));
    final field = find.byKey(const ValueKey('sidebar-search'));
    expect(tester.getRect(field), const Rect.fromLTWH(12, 108, 256, 56));
    expect(
      tester
          .getTopLeft(
            find.descendant(of: field, matching: find.text('搜索收藏和所有源')),
          )
          .dx,
      64,
    );
    var y = 176.0 + 28;
    for (final item in [
      SidebarItem.library,
      SidebarItem.history,
      SidebarItem.downloads,
      SidebarItem.sources,
      SidebarItem.settings,
    ]) {
      expect(tester.getCenter(_item(item)), Offset(40, y), reason: item.name);
      y += 56;
    }
    expect(find.byKey(const ValueKey('sidebar-manage')), findsNothing);
    expect(find.byType(AppVerticalDivider), findsNothing);

    final handle = tester.ensureSemantics();
    bool selected(String name) => tester
        // 页面标题也会写源名，只看导航轨里的。
        .getSemantics(
          find
              .bySemanticsLabel(name)
              .hitTestable(at: Alignment.centerLeft)
              .first,
        )
        .flagsCollection
        .isSelected
        .toBoolOrNull()!;
    expect(selected('收藏'), isTrue);
    for (final location in ['/source/$_a', '/comic/$_a/1']) {
      app.router.go(location);
      await tester.pumpAndSettle();
      final name = tester
          .widget<Text>(
            find
                .descendant(
                  of: find
                      .ancestor(
                        of: find.byKey(const ValueKey('sidebar-source-$_a')),
                        matching: find.byType(InkWell),
                      )
                      .first,
                  matching: find.byType(Text),
                )
                .last,
          )
          .data!;
      expect(selected(name), isTrue, reason: location);
      expect(selected('收藏'), isFalse, reason: location);
    }
    handle.dispose();
    await app.dispose(tester);
  });

  testWidgets('≥ 840：收起后各页共用，搜索改为打开搜索页', (tester) async {
    final app = await _open(tester, _wide);
    await tester.tap(_close48);
    await tester.pump();
    final widths = <double>[];
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      widths.add(_railWidth(tester));
    }
    // 宽度逐帧变小，中途没有跳变。
    expect(widths.first, inExclusiveRange(200, 280));
    expect(widths, orderedEquals([...widths]..sort((a, b) => b.compareTo(a))));
    await tester.pumpAndSettle();
    expect(_railWidth(tester), 96);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    // 已在搜索页时不再叠一层，焦点回到搜索框。
    final pages = app.router.routerDelegate.currentConfiguration.matches.length;
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.tap(find.byType(AppRailSearchButton).hitTestable());
    await tester.pumpAndSettle();
    expect(
      app.router.routerDelegate.currentConfiguration.matches,
      hasLength(pages),
    );
    expect(
      tester
          .state<EditableTextState>(find.byType(EditableText).hitTestable())
          .widget
          .focusNode
          .hasFocus,
      isTrue,
    );
    app.router.go('/source/$_a');
    await tester.pumpAndSettle();
    expect(_railWidth(tester), 96);
    await tester.tap(_open48);
    await tester.pumpAndSettle();
    expect(_railWidth(tester), 280);
    await app.dispose(tester);
  });

  testWidgets('底栏指示器：选中项按 Default Spatial 弹簧横向展开，原选中项淡出', (tester) async {
    var selected = 0;
    late StateSetter update;
    await tester.pumpWidget(
      androidHost(
        SizedBox(
          width: 390,
          child: RepaintBoundary(
            key: const ValueKey('bar'),
            child: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return AppNavigationBar(
                  selectedIndex: selected,
                  onDestinationSelected: (_) {},
                  destinations: const [
                    AppNavigationDestination(
                      icon: Icon(Icons.bookmark),
                      label: '甲',
                    ),
                    AppNavigationDestination(
                      icon: Icon(Icons.extension),
                      label: '乙',
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final color = schemeOf(tester).secondaryContainer;
    final pills = find.byWidgetPredicate(
      (w) =>
          w is DecoratedBox &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color == color,
      skipOffstage: false,
    );
    ({Rect rect, double opacity}) pill(int i) => (
      rect: tester.getRect(pills.at(i)),
      opacity: tester
          .widget<Opacity>(
            find
                .ancestor(of: pills.at(i), matching: find.byType(Opacity))
                .first,
          )
          .opacity,
    );
    expect(pills, findsNWidgets(2));
    final full = pill(0).rect;
    expect(full.size, const Size(56, 32));
    expect(pill(0).opacity, 1);
    expect(pill(1).opacity, 0);

    update(() => selected = 1);
    await tester.pump();
    for (var ms = 0; ms <= 480; ms += 16) {
      if (ms > 0) await tester.pump(const Duration(milliseconds: 16));
      final scale = springAt(Springs.expressiveDefaultSpatial, 0.4, 1, ms);
      final entering = pill(1);
      expect(entering.rect.width, closeTo(56 * scale, 0.5), reason: '$ms ms');
      expect(entering.rect.height, 32, reason: '$ms ms');
      expect(entering.opacity, 1, reason: '$ms ms');
      expect(
        pill(0).opacity,
        closeTo(
          springAt(Springs.expressiveDefaultEffects, 1, 0, ms).clamp(0, 1),
          0.02,
        ),
        reason: '$ms ms',
      );
      await shot(
        tester,
        find.byKey(const ValueKey('bar')),
        'nav-${'$ms'.padLeft(3, '0')}',
      );
    }
    await tester.pumpAndSettle();
    expect(pill(1).rect.width, closeTo(56, 0.01));
    expect(pill(0).opacity, 0);
  });

  testWidgets('移除动画时导航轨与指示器直接到位', (tester) async {
    var expanded = false;
    late StateSetter update;
    AppRailContent content() => (
      search: const SizedBox(height: 56),
      sections: const [
        (
          title: null,
          destinations: [
            AppNavigationDestination(icon: Icon(Icons.home), label: '甲'),
          ],
        ),
      ],
      selectedIndex: 0,
      onDestinationSelected: (_) {},
    );
    await tester.pumpWidget(
      androidHost(
        reduceMotion: true,
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return AppAdaptiveRail(
              expanded: expanded,
              onToggle: () {},
              collapsedContent: content(),
              expandedContent: content(),
            );
          },
        ),
      ),
    );
    update(() => expanded = true);
    await tester.pump();
    await tester.pump();
    expect(_railWidth(tester), 280);
    expect(find.text('甲'), findsOneWidget);
  });
}
