// iPad 的侧边栏与顶部标签栏（docs/design/ios.md §3.3）。
import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/cupertino_pad_frame.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/features/common/search_item_grid.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/search/search_routes.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/cupertino_pad.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';

const _a = 'com.example.a';
const _b = 'com.example.b';
const _landscape = Size(1180, 820);
const _portrait = Size(820, 1180);

final _sidebar = find.byKey(const ValueKey('pad-sidebar'));
final _tabs = find.byKey(const ValueKey('pad-tabs'));
final _hide = find.bySemanticsLabel('隐藏侧边栏');
final _show = find.bySemanticsLabel('显示侧边栏');

Finder _row(String name) => find.byKey(ValueKey('sidebar-$name'));
Finder _tab(int index) => find.byKey(ValueKey('pad-tab-$index'));

Future<AppHarness> _open(
  WidgetTester tester, {
  Size size = _landscape,
  bool native = false,
  String? location,
}) async {
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 20);
  final app = AppHarness(
    FakeFactory(FakeSource.new),
    style: AppPlatformStyle.cupertino,
    nativeControls: native,
    overrides: [repositoryUpdateSchedulerProvider.overrideWith((ref) {})],
  );
  await app.install(tester, [
    fakeManifestJson(_a, name: '示例漫画', explore: true),
    fakeManifestJson(_b, name: '另一个源', explore: true),
  ]);
  if (location != null) app.router.go(location);
  await app.pump(tester, size: size, app: const TsumugiApp());
  // 控件包在调试模式下等 500 ms 才创建原生视图。
  if (native) await tester.pump(const Duration(milliseconds: 500));
  return app;
}

String _path(AppHarness app) =>
    app.router.routerDelegate.currentConfiguration.last.matchedLocation;

bool _selected(WidgetTester tester, Finder finder) =>
    tester.getSemantics(finder).flagsCollection.isSelected == Tristate.isTrue;

/// 内容页（不含侧边栏与标签栏）最靠左的边界。
double _inset(WidgetTester tester) =>
    CupertinoPadScope.of(tester.element(find.byType(Scaffold).last))!.inset;

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  test('地址对应的导航项', () {
    PadItem? item(String path) => padEntryOf(path)?.item;
    expect(item('/library'), PadItem.library);
    expect(item(SearchRoutes.path), PadItem.search);
    expect(item(SourcesRoutes.launcher), PadItem.launcher);
    expect(item(SourcesRoutes.repositories), PadItem.manage);
    expect(item(MeRoutes.history), PadItem.history);
    expect(item(MeRoutes.downloads), PadItem.downloads);
    expect(item('/me/downloads/$_a/x'), PadItem.downloads);
    expect(item(MeRoutes.about), PadItem.me);
    expect(padEntryOf('/source/$_a/page/x'), (
      item: PadItem.source,
      source: _a,
    ));
    expect(padEntryOf('/comic/$_a/x'), isNull);
  });

  for (final native in [false, true]) {
    final path = native ? 'iOS 26' : '旧系统';
    testWidgets('$path：横屏默认显示侧边栏，尺寸照画板', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await _open(tester, native: native);
      expect(
        find.descendant(
          of: _sidebar,
          matching: find.byType(LiquidGlassContainer),
        ),
        native ? findsOneWidget : findsNothing,
      );
      expect(
        find.descendant(of: _sidebar, matching: find.byType(BackdropFilter)),
        native ? findsNothing : findsOneWidget,
      );
      expect(tester.getRect(_sidebar), const Rect.fromLTRB(10, 10, 330, 810));
      expect(_tabs, findsNothing);
      expect(find.byType(AppNavigationBar), findsNothing);
      expect(_inset(tester), 340);

      final names = ['search', 'library', 'source-$_a', 'source-$_b'];
      final rows = [
        for (final name in [...names, 'manage', 'history', 'downloads', 'me'])
          tester.getRect(_row(name)),
      ];
      for (final (i, row) in rows.indexed) {
        expect(row.left, 22);
        expect(row.size, const Size(296, 44));
        if (i > 0) expect(row.top, greaterThanOrEqualTo(rows[i - 1].bottom));
      }
      // 状态栏 24，按钮 44，隔 14。
      expect(rows.first.top, 24 + 44 + 14);
      // 分组标题：上 16、行高 18、下 6。
      expect(rows[2].top - rows[1].bottom, 40);
      expect(_selected(tester, _row('library')), isTrue);
      expect(_selected(tester, _row('search')), isFalse);

      // 大标题在 52 高的导航栏下，与内容左边对齐。
      final title = tester.getRect(
        find
            .descendant(
              of: find.byType(Scaffold).last,
              matching: find.text('收藏'),
            )
            .first,
      );
      expect(title.topLeft, const Offset(372, 76));
      semantics.dispose();
      await app.dispose(tester);
    }, variant: ios);

    testWidgets('$path：竖屏默认标签栏，切换后停在同一页', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await _open(tester, size: _portrait, native: native);
      expect(_sidebar, findsNothing);
      final bar = tester.getRect(_tabs);
      expect(bar.height, 44);
      expect(bar.top, 28);
      expect(bar.center.dx, 410);
      expect(tester.getRect(_show).topLeft, const Offset(24, 28));
      expect(tester.getSize(_show), const Size(44, 44));
      expect(_selected(tester, _tab(0)), isTrue);

      await tester.tap(_tab(1));
      await tester.pumpAndSettle();
      expect(_path(app), SourcesRoutes.launcher);
      expect(_selected(tester, _tab(1)), isTrue);
      await tester.tap(_tab(2));
      await tester.pumpAndSettle();
      expect(_path(app), MeRoutes.root);
      expect(find.text('历史'), findsOneWidget);
      await tester.tap(find.text('历史'));
      await tester.pumpAndSettle();
      expect(_path(app), MeRoutes.history);
      expect(_selected(tester, _tab(2)), isTrue);
      await tester.tap(_tab(3));
      await tester.pumpAndSettle();
      expect(_path(app), SearchRoutes.path);
      expect(_selected(tester, _tab(3)), isTrue);
      semantics.dispose();
      await app.dispose(tester);
    }, variant: ios);
  }

  testWidgets('侧边栏选中历史后收起：仍在历史，标签栏选中「我的」，出现返回', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await _open(tester);
    await tester.tap(_row('history'));
    await tester.pumpAndSettle();
    expect(_path(app), MeRoutes.history);
    expect(_selected(tester, _row('history')), isTrue);
    expect(findTooltip('返回'), findsNothing);

    await tester.tap(_hide);
    await tester.pumpAndSettle();
    expect(_sidebar, findsNothing);
    expect(_inset(tester), 0);
    expect(_path(app), MeRoutes.history);
    expect(_selected(tester, _tab(2)), isTrue);
    // 展开按钮右侧隔 12 是返回。
    final back = tester.getRect(findTooltip('返回'));
    expect(back.left, inInclusiveRange(32 + 56, 32 + 56 + 10));
    await tester.tap(findTooltip('返回'));
    await tester.pumpAndSettle();
    expect(_path(app), MeRoutes.root);
    expect(find.text('下载'), findsOneWidget);

    await tester.tap(_show);
    await tester.pumpAndSettle();
    // 历史与下载移到侧边栏，页面标题改为「设置」。
    expect(find.text('设置'), findsNWidgets(2));
    expect(find.text('下载'), findsOneWidget);
    semantics.dispose();
    await app.dispose(tester);
  }, variant: ios);

  testWidgets('从侧边栏进入源没有返回；进入详情后仍高亮来时的一项', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await _open(tester);
    await tester.tap(_row('source-$_b'));
    await tester.pumpAndSettle();
    expect(_path(app), SourceHomeRoutes.path(_b));
    expect(_selected(tester, _row('source-$_b')), isTrue);
    expect(findTooltip('返回'), findsNothing);

    unawaited(app.router.push(ComicRoutes.detail(_b, 'x')));
    await tester.pumpAndSettle();
    expect(_selected(tester, _row('source-$_b')), isTrue);
    expect(findTooltip('返回'), findsOneWidget);
    await tester.tap(findTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(_row('library'));
    await tester.pumpAndSettle();
    unawaited(app.router.push(ComicRoutes.detail(_b, 'x')));
    await tester.pumpAndSettle();
    expect(_selected(tester, _row('library')), isTrue);
    // 再点一次高亮的项回到它的首页。
    await tester.tap(_row('library'));
    await tester.pumpAndSettle();
    expect(_path(app), '/library');
    semantics.dispose();
    await app.dispose(tester);
  }, variant: ios);

  for (final native in [false, true]) {
    testWidgets('从「源」标签进入源：源菜单可点，返回源启动台（${native ? 'iOS 26' : '旧系统'}）', (
      tester,
    ) async {
      final app = await _open(tester, size: _portrait, native: native);
      await tester.tap(_tab(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('示例漫画'));
      await tester.pumpAndSettle();
      expect(_path(app), SourceHomeRoutes.path(_a));
      if (native) {
        // 测试的手势到不了系统工具栏，直接调用按钮的回调。
        final bar = tester.widget<NativeBarButtons>(
          find.byType(NativeBarButtons).last,
        );
        final menu = bar.items.singleWhere((item) => item.label == '源菜单').menu!;
        expect(menu.map((item) => item.label), contains('清除 Cookie 与登录状态'));
        expect(bar.leading!.label, '返回');
        bar.leading!.onPressed!();
      } else {
        await tester.tap(findTooltip('源菜单'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('清除 Cookie 与登录状态'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(_path(app), SourceHomeRoutes.path(_a));
        await tester.tap(findTooltip('返回'));
      }
      await tester.pumpAndSettle();
      expect(_path(app), SourcesRoutes.launcher);
      await app.dispose(tester);
    }, variant: ios);
  }

  testWidgets('底部表单盖住标签栏：点标签的位置只关掉表单', (tester) async {
    final app = await _open(tester, size: _portrait);
    unawaited(
      showAppSheet<void>(
        context: tester.element(find.byType(Scaffold).last),
        builder: (_) => const SizedBox(height: 200, child: Text('表单内容')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('表单内容'), findsOneWidget);
    await tester.tap(_tab(2), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('表单内容'), findsNothing);
    expect(_path(app), '/library');
    await app.dispose(tester);
  }, variant: ios);

  testWidgets('放不下并排时侧边栏浮在内容上，点外面或选中一项就收起', (tester) async {
    final app = await _open(tester, size: _portrait);
    await tester.tap(_show);
    await tester.pumpAndSettle();
    expect(tester.getRect(_sidebar).left, 10);
    expect(_inset(tester), 0);
    expect(_tabs, findsNothing);
    await tester.tapAt(const Offset(700, 600));
    await tester.pumpAndSettle();
    expect(_sidebar, findsNothing);
    expect(_path(app), '/library');

    await tester.tap(_show);
    await tester.pumpAndSettle();
    await tester.tap(_row('manage'));
    await tester.pumpAndSettle();
    expect(_sidebar, findsNothing);
    expect(_path(app), SourcesRoutes.manage);
    await app.dispose(tester);
  }, variant: ios);

  testWidgets('旋转：横竖屏各用自己的状态，页面不变', (tester) async {
    final app = await _open(tester, location: SourcesRoutes.manage);
    expect(_sidebar, findsOneWidget);
    tester.view.physicalSize = _portrait;
    await tester.pumpAndSettle();
    expect(_sidebar, findsNothing);
    expect(_path(app), SourcesRoutes.manage);
    tester.view.physicalSize = _landscape;
    await tester.pumpAndSettle();
    await tester.tap(_hide);
    await tester.pumpAndSettle();
    tester.view.physicalSize = _portrait;
    await tester.pumpAndSettle();
    tester.view.physicalSize = _landscape;
    await tester.pumpAndSettle();
    expect(_sidebar, findsNothing);
    await app.dispose(tester);
  }, variant: ios);

  testWidgets('切换动画：0.5 s 无回弹弹簧，侧边栏、内容与标签栏一起动', (tester) async {
    final app = await _open(tester);
    await tester.tap(_hide);
    await tester.pump();
    double opacity() => tester
        .widget<Opacity>(
          find.ancestor(of: _tabs, matching: find.byType(Opacity)).first,
        )
        .opacity;
    // 临界阻尼：1 - (1 + ωt)e^(-ωt)，ω = 2π / 0.5。
    for (final expected in [.466, .826, .950, .987]) {
      await tester.pump(const Duration(milliseconds: 125));
      expect(
        tester.getRect(_sidebar).left,
        closeTo(10 - 340 * expected, 340 * .02),
      );
      expect(_inset(tester), closeTo(340 * (1 - expected), 340 * .02));
      expect(opacity(), closeTo(expected, .02));
    }
    await tester.pumpAndSettle();

    // 中途反向，从当前位置返回。
    await tester.tap(_show);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 125));
    final half = tester.getRect(_sidebar).left;
    expect(half, closeTo(10 - 340 * (1 - .466), 7));
    app.container
        .read(padSidebarProvider.notifier)
        .show(false, landscape: true);
    await tester.pump();
    expect(tester.getRect(_sidebar).left, closeTo(half, .01));
    await tester.pumpAndSettle();
    expect(_sidebar, findsNothing);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    await tester.tap(_show);
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(_sidebar).left, 10);
    expect(_tabs, findsNothing);
    await app.dispose(tester);
  }, variant: ios);

  testWidgets('切换途中封面列数不来回变', (tester) async {
    tester.view.physicalSize = _landscape;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (inset, columns) in [
      (340.0, 6),
      (200.0, 6),
      (80.0, 6),
      (0.0, 6),
    ]) {
      late SliverGridDelegateWithFixedCrossAxisCount grid;
      await tester.pumpWidget(
        MaterialApp(
          home: CupertinoPadScope(
            sidebar: inset > 0,
            inset: inset,
            tabsWidth: 0,
            child: Builder(
              builder: (context) {
                grid = cupertinoCoverGrid(
                  context,
                  _landscape.width - inset - 64,
                );
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(grid.crossAxisCount, columns, reason: '$inset');
    }
  });

  testWidgets('几个标签都打开过，提示条显示时还能打开下一页与阅读器', (tester) async {
    final app = await _open(tester);
    for (final location in [
      SourcesRoutes.launcher,
      MeRoutes.root,
      '/library',
    ]) {
      app.router.go(location);
      await tester.pumpAndSettle();
    }
    ScaffoldMessenger.of(tester.element(_sidebar))
        .showSnackBar(const SnackBar(content: Text('已加入下载队列')));
    await tester.pump(const Duration(milliseconds: 500));
    unawaited(app.router.push(ComicRoutes.detail(_a, 'x')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    unawaited(app.router.push(ComicRoutes.reader(_a, 'x', '1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await app.dispose(tester);
  }, variant: ios);

  testWidgets('阅读器盖住整个窗口', (tester) async {
    final app = await _open(tester);
    unawaited(app.router.push(ComicRoutes.reader(_a, 'x', '1')));
    await tester.pumpAndSettle();
    expect(_sidebar.hitTestable(), findsNothing);
    await app.dispose(tester);
  }, variant: ios);

  testWidgets('⌘K 与 ⌘F 打开搜索，侧边栏选中「搜索」', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final key in [LogicalKeyboardKey.keyK, LogicalKeyboardKey.keyF]) {
      final app = await _open(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(_path(app), SearchRoutes.path);
      expect(_selected(tester, _row('search')), isTrue);
      await app.dispose(tester);
    }
    semantics.dispose();
  }, variant: ios);

  testWidgets('iPhone 横屏仍用底部标签栏', (tester) async {
    final app = await _open(tester, size: const Size(844, 390));
    expect(find.byType(AppNavigationBar), findsOneWidget);
    expect(_sidebar, findsNothing);
    expect(_tabs, findsNothing);
    await app.dispose(tester);
  }, variant: ios);

  for (final size in [_landscape, _portrait, const Size(600, 600)]) {
    testWidgets('最大辅助功能字号不溢出 $size', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 3.1;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _open(tester, size: size);
      for (final location in [
        '/library',
        SourcesRoutes.launcher,
        SourcesRoutes.manage,
        SourceHomeRoutes.path(_a),
        MeRoutes.root,
        MeRoutes.history,
        SearchRoutes.path,
      ]) {
        app.router.go(location);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: location);
      }
      await app.dispose(tester);
    }, variant: ios);
  }
}
