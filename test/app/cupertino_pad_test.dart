// iPad 的侧边栏与顶部标签栏（docs/design/ios.md §3.3）。
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:ui' show Tristate;

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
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
import 'package:tsumugi/shared/theme/cupertino_tokens.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/cupertino_pad.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';

const _a = 'com.example.a';
const _b = 'com.example.b';

/// 非空时写成 PNG，供人工查看；字体参数同 cupertino_verification_test。
const _shotDir = String.fromEnvironment('SHOT_DIR');
const _shotFont = String.fromEnvironment('SHOT_FONT');
const _shotIcons = String.fromEnvironment('SHOT_ICONS');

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
  List<Override> overrides = const [],
}) async {
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 20);
  final app = AppHarness(
    FakeFactory(FakeSource.new),
    style: AppPlatformStyle.cupertino,
    nativeControls: native,
    overrides: [
      repositoryUpdateSchedulerProvider.overrideWith((ref) {}),
      ...overrides,
    ],
  );
  await app.install(tester, [
    fakeManifestJson(_a, name: '示例漫画', explore: true),
    fakeManifestJson(_b, name: '另一个源', explore: true),
  ]);
  if (location != null) app.router.go(location);
  await app.pump(
    tester,
    size: size,
    app: const RepaintBoundary(key: ValueKey('shot'), child: TsumugiApp()),
  );
  // 控件包在调试模式下等 500 ms 才创建原生视图。
  if (native) await tester.pump(const Duration(milliseconds: 500));
  return app;
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (_shotDir.isEmpty) return;
  await tester.runAsync(() async {
    final image = await tester
        .renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')))
        .toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_shotDir/$name.png');
    await file.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
  });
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

  setUpAll(() async {
    if (_shotFont.isEmpty) return;
    for (final (family, path) in [
      ('Roboto', _shotFont),
      (appleSystemFont, _shotFont),
      (Icons.close.fontFamily!, _shotIcons),
    ]) {
      final bytes = File(path).readAsBytesSync();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
  });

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
        findsNothing,
      );
      expect(
        find.descendant(of: _sidebar, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      expect(tester.getRect(_sidebar), const Rect.fromLTRB(0, 0, 320, 820));
      expect(_tabs, findsNothing);
      expect(find.byType(AppNavigationBar), findsNothing);
      expect(_inset(tester), 320);

      final names = ['search', 'library', 'source-$_a', 'source-$_b'];
      final rows = [
        for (final name in [...names, 'manage', 'history', 'downloads', 'me'])
          tester.getRect(_row(name)),
      ];
      for (final (i, row) in rows.indexed) {
        expect(row.left, 10);
        expect(row.size, const Size(300, 44));
        if (i > 0) expect(row.top, greaterThanOrEqualTo(rows[i - 1].bottom));
      }
      // 状态栏 24，按钮 44，隔 10。
      expect(rows.first.top, 24 + 44 + 10);
      // 分组标题：上 21、行高 22、下 11。
      expect(rows[2].top - rows[1].bottom, 54);
      expect(_selected(tester, _row('library')), isTrue);
      expect(_selected(tester, _row('search')), isFalse);

      // 大标题在 54 高的导航栏下，与内容左边对齐。
      final title = tester.getRect(
        find
            .descendant(
              of: find.byType(Scaffold).last,
              matching: find.text('收藏'),
            )
            .first,
      );
      expect(title.topLeft, const Offset(340, 78));
      semantics.dispose();
      await app.dispose(tester);
    }, variant: ios);

    testWidgets('$path：竖屏默认标签栏，切换后停在同一页', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await _open(tester, size: _portrait, native: native);
      expect(_sidebar, findsNothing);
      final bar = tester.getRect(_tabs);
      expect(bar.height, 44);
      expect(bar.top, 24);
      expect(bar.center.dx, 410);
      expect(tester.getRect(_show).topLeft, const Offset(10, 24));
      expect(tester.getSize(_show), const Size(44, 44));
      expect(_selected(tester, _tab(0)), isTrue);

      await tester.tap(_tab(1));
      await tester.pumpAndSettle();
      expect(_path(app), SourcesRoutes.launcher);
      expect(_selected(tester, _tab(1)), isTrue);
      await tester.tap(_tab(2));
      await tester.pumpAndSettle();
      expect(_path(app), MeRoutes.root);
      // 系统列表里的文字不在 Flutter 里，直接触发「历史」这一行。
      final list = find.byType(CupertinoSettingsList);
      final history = tester
          .widget<CupertinoSettingsList>(list)
          .groups
          .first
          .first;
      expect(history.title, '历史');
      history.onTap();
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
    expect(back.left, inInclusiveRange(10 + 56, 10 + 56 + 10));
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

  for (final native in [false, true]) {
    for (final size in [_landscape, _portrait]) {
      final sidebar = size == _landscape;
      testWidgets('${native ? 'iOS 26' : '旧系统'}：大标题随内容收起成行内标题，'
          '${sidebar ? '有侧边栏时居中' : '有标签栏时靠左'}', (tester) async {
        // 放大字号，让这一页一屏放不下。
        tester.platformDispatcher.textScaleFactorTestValue = 3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final app = await _open(
          tester,
          size: Size(size.width, 830),
          native: native,
          location: MeRoutes.root,
        );
        final inline = find.byKey(const ValueKey('inline-title'));
        expect(inline, findsNothing);
        final list = find.byType(CustomScrollView).last;
        final title = find.text(sidebar ? '设置' : '我的').hitTestable();
        await _shot(tester, 'pad-title-$native-$sidebar-0');
        final gesture = await tester.startGesture(tester.getCenter(list));
        await gesture.moveBy(const Offset(0, -30));
        await gesture.moveBy(const Offset(0, -30));
        await tester.pump();
        expect(inline, findsNothing);
        await gesture.moveBy(const Offset(0, -110));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await _shot(tester, 'pad-title-$native-$sidebar-1');
        await tester.pump(const Duration(milliseconds: 200));
        final text = find.descendant(of: inline, matching: find.byType(Text));
        final rect = tester.getRect(text.first);
        expect(rect.center.dy, 24 + 22);
        if (sidebar) {
          expect(
            rect.center.dx,
            moreOrLessEquals((320 + 1180) / 2, epsilon: 1),
          );
        } else {
          expect(rect.left, 66);
          expect(rect.right, lessThan(tester.getRect(_tabs).left));
        }
        await _shot(tester, 'pad-title-$native-$sidebar-2');
        await gesture.moveBy(const Offset(0, 400));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(inline, findsNothing);
        expect(title, findsWidgets);
        await app.dispose(tester);
      }, variant: ios);
    }
  }

  testWidgets('有可更新的源时，侧边栏「源管理」右侧显示数量', (tester) async {
    final semantics = tester.ensureSemantics();
    final entry = RepositoryEntry(
      id: _a,
      name: '示例漫画',
      type: MediaType.comic,
      version: '1.1.0',
      apiVersion: 1,
      url: Uri.https('example.com', '/a.json'),
      sha256: '0' * 64,
    );
    final repository = SubscribedRepository(
      url: 'https://example.com/index.json',
      name: '示例仓库',
      addedAt: DateTime.utc(2026),
      index: RepositoryIndex(
        url: Uri.https('example.com', '/index.json'),
        repoVersion: 1,
        name: '示例仓库',
        entries: [entry],
        rawJson: '',
        sha256: '0' * 64,
      ),
    );
    final app = await _open(
      tester,
      overrides: [
        sourceRepositoryStatusProvider.overrideWithValue({
          _a: SourceUpdateAvailable(repository, entry),
        }),
      ],
    );
    final row = _row('manage');
    expect(find.descendant(of: row, matching: find.text('1')), findsOne);
    expect(find.bySemanticsLabel('源管理，1 个可更新'), findsOne);
    await _shot(tester, 'pad_updates');
    semantics.dispose();
    await app.dispose(tester);
  }, variant: ios);

  testWidgets('去过源再回来，停在原来的滚动位置；手指按下后不再恢复', (tester) async {
    // 放大字号，让「设置」一屏放不下。
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _open(tester, size: const Size(1180, 620));
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(Scaffold).last,
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Scrollable && w.axisDirection == AxisDirection.down,
                ),
              )
              .last,
        )
        .position;
    Future<void> reveal(String row) => tester.dragUntilVisible(
      _row(row),
      _sidebar,
      Offset(0, row == 'me' ? -150 : 150),
    );
    Future<void> open(String row) async {
      await reveal(row);
      await tester.pumpAndSettle();
      await tester.tap(_row(row));
      await tester.pumpAndSettle();
    }

    await open('me');
    expect(position().maxScrollExtent, greaterThan(40));
    position().jumpTo(40);
    await tester.pump();

    // 源不在标签的外壳里，进去后「设置」整页被移除。
    await open('source-$_b');
    expect(_path(app), SourceHomeRoutes.path(_b));
    expect(find.text('外观', skipOffstage: false), findsNothing);
    await open('me');
    expect(_path(app), MeRoutes.root);
    expect(position().pixels, 40);

    // 从下级页离开，不改这一项记下的位置。
    app.router.push(MeRoutes.about).ignore();
    await tester.pumpAndSettle();
    await open('source-$_b');
    await open('me');
    expect(position().pixels, 40);

    await open('source-$_b');
    await reveal('me');
    await tester.pumpAndSettle();
    await tester.tap(_row('me'));
    final touch = await tester.startGesture(const Offset(800, 450));
    await tester.pumpAndSettle();
    expect(position().pixels, 0);
    await touch.up();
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
        expect(menu.every((item) => item.icon != null), isTrue);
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
    expect(tester.getRect(_sidebar).left, 0);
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
        closeTo(-320 * expected, 320 * .02),
      );
      expect(_inset(tester), closeTo(320 * (1 - expected), 320 * .02));
      expect(opacity(), closeTo(expected, .02));
    }
    await tester.pumpAndSettle();

    // 中途反向，从当前位置返回。
    await tester.tap(_show);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 125));
    final half = tester.getRect(_sidebar).left;
    expect(half, closeTo(-320 * (1 - .466), 7));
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
    expect(tester.getRect(_sidebar).left, 0);
    expect(_tabs, findsNothing);
    await app.dispose(tester);
  }, variant: ios);

  testWidgets('切换途中封面列数不来回变', (tester) async {
    tester.view.physicalSize = _landscape;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (inset, columns) in [
      (320.0, 6),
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
                  _landscape.width - inset - 40,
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
