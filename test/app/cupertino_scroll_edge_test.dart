import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_native_better/cupertino_native_better.dart'
    show CNButton, CNScrollEdgeEffect, CNScrollEdgeStyle;
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoActivityIndicator;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/app_page.dart';
import 'package:tsumugi/shared/ui/cupertino_grouped_page.dart';
import 'package:tsumugi/shared/ui/cupertino_scroll_edge.dart';
import 'package:tsumugi/shared/ui/cupertino_search_bar.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

/// 非空时写成 PNG，供人工查看。
const _shotDir = String.fromEnvironment('SHOT_DIR');

const _safeTop = 59.0;
const _safeBottom = 34.0;
const _bar = _safeTop + 54;

/// iOS 26 以前的导航栏。
const _oldBar = _safeTop + kToolbarHeight;

/// 滚动边缘效果（docs/design/ios.md §3.4）。效果本身由系统画，这里核对内容是否从
/// 导航栏下面滚过，以及交给系统的高度与滚动位置。
void main() {
  final top = find.byKey(const ValueKey('scroll-edge-top'));
  final bottom = find.byKey(const ValueKey('scroll-edge-bottom'));
  final first = find.byKey(const ValueKey('row-0'));

  CNScrollEdgeEffect effect(WidgetTester tester, Finder finder) =>
      tester.widget<CNScrollEdgeEffect>(finder);
  double under(WidgetTester tester) =>
      effect(tester, top).scrollMetrics!.value!.extentBefore;
  double below(WidgetTester tester) =>
      effect(tester, bottom).scrollMetrics!.value!.extentAfter;

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    bool native = true,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          theme: buildTheme(
            Brightness.light,
            style: AppPlatformStyle.cupertino,
          ).copyWith(platform: TargetPlatform.iOS),
          builder: (context, child) => AppPlatformStyleScope(
            style: AppPlatformStyle.cupertino,
            child: AppNativeControlsScope(
              enabled: native,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  padding: const EdgeInsets.only(
                    top: _safeTop,
                    bottom: _safeBottom,
                  ),
                  viewPadding: const EdgeInsets.only(
                    top: _safeTop,
                    bottom: _safeBottom,
                  ),
                ),
                child: child!,
              ),
            ),
          ),
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final searchText = TextEditingController();
  tearDownAll(searchText.dispose);

  /// [finder] 画在效果上面，否则会被它模糊掉。
  void expectAboveEffect(WidgetTester tester, Finder finder, Finder edge) {
    final order = <RenderObject>[];
    void visit(RenderObject object) {
      order.add(object);
      object.visitChildren(visit);
    }

    visit(
      tester.binding.rootPipelineOwner.rootNode ??
          tester.binding.renderViews.first,
    );
    expect(
      order.indexOf(tester.renderObject(finder)),
      greaterThan(order.indexOf(tester.renderObject(edge))),
    );
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (_shotDir.isEmpty) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('shot')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$_shotDir/$name.png');
      await file.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
    });
  }

  Widget page({
    int rows = 30,
    bool root = false,
    bool search = false,
    RefreshCallback? onRefresh,
  }) => CupertinoGroupedPage.slivers(
    title: '历史',
    root: root,
    onRefresh: onRefresh,
    listSearch: search
        ? CupertinoListSearch(hintText: '搜索', controller: searchText)
        : null,
    slivers: [
      CupertinoSliverGroup(
        itemCount: rows,
        itemBuilder: (_, i) =>
            CupertinoGroupRow(key: ValueKey('row-$i'), title: Text('第 $i 行')),
      ),
    ],
  );

  testWidgets('静止时内容在导航栏下面，与它的距离同旧系统；滚动后从它下面经过', (tester) async {
    await pump(tester, page(), native: false);
    final old = tester.getRect(first);
    expect(tester.getRect(find.byType(CustomScrollView)).top, _oldBar);
    expect(top, findsNothing);
    expect(bottom, findsNothing);

    await pump(tester, page());
    expect(tester.getRect(first), old.translate(0, _bar - _oldBar));
    // 标题在紧贴状态栏的 44 里居中，分隔线在它下面 10（iOS 27「设置」）。
    expect(tester.getCenter(find.text('历史')).dy, _safeTop + 22);
    expect(tester.getRect(find.byType(CustomScrollView)).top, 0);
    expect(effect(tester, top).height, _bar);
    expect(effect(tester, bottom).height, _safeBottom);
    expect(under(tester), 0, reason: '静止时没有效果');
    expect(below(tester), greaterThan(0));
    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.backgroundColor, Colors.transparent);
    expect(bar.systemOverlayStyle!.statusBarIconBrightness, Brightness.dark);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(under(tester), greaterThan(0));
    expect(tester.getRect(first).top, lessThan(_bar));
    await shot(tester, 'under');

    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -4000),
      9000,
    );
    await tester.pumpAndSettle();
    expect(below(tester), 0, reason: '滚到底后底部的效果消失');
  });

  testWidgets('iOS 27：导航栏用系统默认样式，底部没有效果', (tester) async {
    CupertinoScrollEdges.debugIOSVersion = 27;
    addTearDown(() => CupertinoScrollEdges.debugIOSVersion = null);
    await pump(tester, page());
    expect(effect(tester, top).style, CNScrollEdgeStyle.automatic);
    expect(bottom, findsNothing);
  });

  testWidgets('内容不满一屏时两边都没有效果', (tester) async {
    await pump(tester, page(rows: 2));
    expect(under(tester), 0);
    expect(below(tester), 0);
  });

  testWidgets('内容变短后，不等滚动就去掉底部的效果', (tester) async {
    await pump(tester, page());
    expect(below(tester), greaterThan(0));
    await pump(tester, page(rows: 2));
    expect(below(tester), 0);
  });

  testWidgets('下拉刷新：指示器在导航栏下面，照常触发', (tester) async {
    var refreshed = 0;
    await pump(tester, page(onRefresh: () async => refreshed++));
    final gesture = await tester.startGesture(const Offset(195, 400));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final indicator = tester.getRect(find.byType(CupertinoActivityIndicator));
    expect(indicator.top, greaterThanOrEqualTo(_bar));
    expect(indicator.bottom, lessThan(tester.getRect(first).top));
    expect(under(tester), 0);
    await shot(tester, 'refresh');
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(refreshed, 1);
  });

  testWidgets('底部的搜索框：iOS 26 的底部效果盖到它的上缘，它在效果上面', (tester) async {
    await pump(tester, page(search: true));
    final field = tester.getRect(find.byType(CupertinoSearchBar));
    expect(effect(tester, top).height, _bar);
    expect(effect(tester, top).style, CNScrollEdgeStyle.automatic);
    final view = tester.view;
    expect(
      effect(tester, bottom).height,
      view.physicalSize.height / view.devicePixelRatio - field.top,
    );
    expectAboveEffect(tester, find.byType(CupertinoSearchBar), bottom);
    await shot(tester, 'bottom-search');
    // 玻璃控件创建后有 0.5 s 的定时检查。
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('大标题：收起之后内容才从下面经过，行程与旧系统相同', (tester) async {
    await pump(tester, page(root: true), native: false);
    final old = tester.getRect(first);
    await pump(tester, page(root: true));
    expect(tester.getRect(first), old);
    expect(under(tester), 0);

    final gesture = await tester.startGesture(const Offset(195, 600));
    await gesture.moveBy(const Offset(0, -20));
    // 没有按钮的根页收起的行程只有 5。
    await gesture.moveBy(const Offset(0, 17));
    await tester.pump();
    expect(under(tester), 0, reason: '大标题还没收起');
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump();
    expect(under(tester), greaterThan(0));
    // 没有按钮的根页收起后导航栏高 44。
    expect(tester.getRect(top).top, 0);
    expect(effect(tester, top).height, _safeTop + 44);
    expect(tester.getRect(first).top, lessThan(_safeTop + 44));
    await gesture.up();
    await tester.pumpAndSettle();
    await shot(tester, 'large');

    await tester.drag(first, const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(tester.getRect(first), old);
    expect(under(tester), 0);
  });

  testWidgets('深色内容经过时，标题与状态栏随系统的效果变成白色', (tester) async {
    await pump(tester, page());
    Color? color() =>
        DefaultTextStyle.of(tester.element(find.text('历史'))).style.color;
    final before = color();
    effect(tester, top).onAppearanceChanged!(Brightness.dark);
    await tester.pump();
    expect(color(), Colors.white);
    expect(
      tester
          .widget<AppBar>(find.byType(AppBar))
          .systemOverlayStyle!
          .statusBarIconBrightness,
      Brightness.light,
    );
    effect(tester, top).onAppearanceChanged!(Brightness.light);
    await tester.pump();
    expect(color(), before);
  });

  testWidgets('固定的标题在导航栏下面，内容从两者下面滚过', (tester) async {
    await pump(
      tester,
      AppPage(
        title: '搜索',
        underBar: true,
        ownEdges: true,
        body: CupertinoBarHeader(
          header: const SizedBox(key: ValueKey('header'), height: 50),
          body: CustomScrollView(
            slivers: [
              const SliverBarInset(),
              SliverList.builder(
                itemCount: 40,
                itemBuilder: (_, i) =>
                    SizedBox(key: ValueKey('row-$i'), height: 60),
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.getRect(find.byKey(const ValueKey('header'))).top, _bar);
    expect(tester.getRect(first).top, _bar + 50);
    expect(effect(tester, top).height, _bar + 50);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(const ValueKey('header'))).top, _bar);
    expect(under(tester), greaterThan(0));
    expect(effect(tester, top).style, CNScrollEdgeStyle.automatic);
    expectAboveEffect(tester, find.byKey(const ValueKey('header')), top);
  });

  testWidgets('标题与按钮同一行的根页：按钮紧贴状态栏，收起后下面仍留 10', (tester) async {
    await pump(
      tester,
      AppPage(
        title: '源',
        largeTitle: true,
        actions: [
          AppPageAction(label: '管理', icon: Icons.settings, onPressed: () {}),
        ],
        body: ListView.builder(
          primary: true,
          itemCount: 60,
          itemBuilder: (_, i) => SizedBox(height: 44, child: Text('第 $i 行')),
        ),
      ),
    );
    final button = tester.getRect(find.byType(CNButton));
    expect(button.top, _safeTop);
    expect(button.height, 44);
    expect(tester.getCenter(find.text('源')).dy, closeTo(_safeTop + 22, 1));
    expect(effect(tester, top).height, _bar);
  });

  testWidgets('分组列表的尺寸与苹果 UI Kit 相同', (tester) async {
    await pump(
      tester,
      CupertinoGroupedPage(
        title: '设置',
        children: [
          for (var g = 0; g < 2; g++)
            CupertinoGroup(
              children: [
                for (var i = 0; i < 2; i++)
                  CupertinoGroupRow(
                    leading: const CupertinoIconTile(
                      icon: Icons.settings,
                      color: Colors.blue,
                    ),
                    title: Text('$g-$i'),
                    trailing: SizedBox.square(
                      key: ValueKey('end-$g-$i'),
                      dimension: 10,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
    final groups = find.byType(CupertinoGroup);
    final group = tester.getRect(groups.first);
    expect(group.left, 20);
    expect(group.height, 52 * 2);
    expect(tester.getRect(groups.last).top - group.bottom, 35);
    final tile = find.byType(CupertinoIconTile).first;
    final icon = tester.getRect(
      find.descendant(of: tile, matching: find.byType(Container)),
    );
    expect(icon.size, const Size(30, 30));
    expect(icon.left - group.left, 16);
    expect(tester.getRect(find.text('0-0')).left - group.left, 54);
    expect(
      group.right - tester.getRect(find.byKey(const ValueKey('end-0-0'))).right,
      16,
    );
    // 每组只有第一行有分隔线，从文字开始，右端留 16。
    final dividers = find.byKey(const ValueKey('group-divider'));
    expect(dividers, findsNWidgets(2));
    final divider = tester.getRect(dividers.first);
    expect(divider.left - group.left, 54);
    expect(group.right - divider.right, 16);
    expect(divider.bottom - group.top, 52);
  });

  testWidgets('分组第一行的分隔线不被圆角裁掉', (tester) async {
    await pump(tester, page(rows: 3));
    final clips = tester
        .renderObjectList<RenderClipRSuperellipse>(
          find.byType(ClipRSuperellipse),
        )
        .toList();
    expect(clips, hasLength(2));
    for (final (clip, extra) in [(clips.first, 1), (clips.last, 0)]) {
      final shape = clip.clipper!.getClip(clip.size);
      expect(shape.height, clip.size.height + extra);
    }
  });
}
