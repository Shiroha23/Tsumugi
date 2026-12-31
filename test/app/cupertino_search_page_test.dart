import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_native_better/cupertino_native_better.dart'
    show CNScrollEdgeEffect, CNScrollEdgeStyle;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/search/search_routes.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/cupertino_search_page.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

/// 非空时逐帧写成 PNG，供人工查看；参数同 cupertino_large_title_test。
const _shotDir = String.fromEnvironment('SHOT_DIR');
const _shotFont = String.fromEnvironment('SHOT_FONT');
const _shotIcons = String.fromEnvironment('SHOT_ICONS');

const _safeTop = 47.0;

/// 大标题 41 加下方 8。
const _title = 49.0;

/// iPhone 搜索标签页的搜索框（docs/design/ios.md §4.5）。
void main() {
  setUpAll(() async {
    if (_shotFont.isEmpty) return;
    for (final (family, path) in [
      ('.AppleSystemUIFont', _shotFont),
      ('CupertinoSystemText', _shotFont),
      ('CupertinoSystemDisplay', _shotFont),
      (Icons.close.fontFamily!, _shotIcons),
    ]) {
      final bytes = File(path).readAsBytesSync();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
  });

  final field = find.byKey(const ValueKey('search-field'));
  final glass = find.byKey(const ValueKey('search-glass'));
  final edge = find.byKey(const ValueKey('search-edge'));
  final edgeEffect = find.byKey(const ValueKey('scroll-edge-top'));
  final row = find.byKey(const ValueKey('row-0'));

  late TextEditingController text;
  late FocusNode focus;
  late bool leave;
  late int cancelled;

  Future<void> pump(
    WidgetTester tester, {
    bool native = true,
    int rows = 30,
    double textScale = 1,
    bool reduceMotion = false,
  }) async {
    text = TextEditingController();
    focus = FocusNode();
    leave = false;
    cancelled = 0;
    addTearDown(text.dispose);
    addTearDown(focus.dispose);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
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
                  padding: const EdgeInsets.only(top: _safeTop),
                  viewPadding: const EdgeInsets.only(top: _safeTop),
                  textScaler: TextScaler.linear(textScale),
                  disableAnimations: reduceMotion,
                ),
                child: child!,
              ),
            ),
          ),
          home: CupertinoSearchScaffold(
            title: '搜索',
            hintText: '搜索收藏和所有源',
            controller: text,
            focusNode: focus,
            onSubmitted: () {},
            onCancel: () => cancelled++,
            canLeave: () => leave,
            slivers: [
              SliverList.builder(
                itemCount: rows,
                itemBuilder: (_, i) => Container(
                  key: ValueKey('row-$i'),
                  height: 60,
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  color: Colors.primaries[i % Colors.primaries.length],
                  child: Text('第 $i 行'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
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

  double fill(WidgetTester tester) =>
      tester.widget<CupertinoSearchField>(field).fill;
  double top(WidgetTester tester) => tester.getTopLeft(field).dy;
  double offset(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position
      .pixels;

  testWidgets('滚动：大标题滚走，搜索框停在安全区顶部并变成玻璃；滚回变灰底', (tester) async {
    await pump(tester);
    expect(tester.getRect(field), const Rect.fromLTWH(16, 96, 358, 44));
    expect(fill(tester), 1);
    expect(glass, findsNothing);
    expect(edge, findsNothing);
    await shot(tester, 'scroll-0');

    final gesture = await tester.startGesture(const Offset(200, 600));
    await gesture.moveBy(const Offset(0, -20));
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    expect(top(tester), closeTo(96 - offset(tester), .1), reason: '跟手');
    expect(offset(tester), inExclusiveRange(0, _title));
    expect(glass, findsNothing);
    await shot(tester, 'scroll-1');

    await gesture.moveBy(const Offset(0, -80));
    await tester.pump();
    expect(top(tester), _safeTop);
    expect(edge, findsNothing);
    final effect = tester.widget<CNScrollEdgeEffect>(edgeEffect);
    expect(effect.height, _safeTop + 44);
    expect(effect.style, CNScrollEdgeStyle.soft);
    final metrics = effect.scrollMetrics!.value!;
    expect(
      metrics.extentBefore,
      closeTo(offset(tester) - _title, .1),
      reason: '大标题滚走之后才算有内容在下面',
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(fill(tester), closeTo(.5, .02));
    expect(glass, findsOneWidget);
    await shot(tester, 'scroll-2');
    await gesture.up();
    await tester.pumpAndSettle();
    expect(fill(tester), 0);
    await shot(tester, 'scroll-3');

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(top(tester), 96);
    expect(fill(tester), 1);
    expect(glass, findsNothing);
  });

  testWidgets('下拉时大标题跟着内容走并略微放大', (tester) async {
    await pump(tester);
    final title = find.text('搜索');
    final before = tester.getRect(title);
    final gesture = await tester.startGesture(const Offset(195, 400));
    await gesture.moveBy(const Offset(0, 40));
    await gesture.moveBy(const Offset(0, 120));
    await tester.pump();
    final pulled = -offset(tester);
    expect(pulled, greaterThan(20));
    final rect = tester.getRect(title);
    expect(rect.left, moreOrLessEquals(16, epsilon: 0.01));
    expect(rect.width, greaterThan(before.width * 1.01));
    expect(rect.width, lessThanOrEqualTo(before.width * 1.1 + 0.01));
    expect(rect.bottom, moreOrLessEquals(before.bottom + pulled, epsilon: 1));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(title), before);
  });

  testWidgets('松手时大标题停在半途，归到较近的一端', (tester) async {
    for (final (move, end) in [(-15.0, 0.0), (-35.0, _title)]) {
      await pump(tester);
      final g = await tester.startGesture(const Offset(200, 600));
      await g.moveBy(const Offset(0, -20));
      await g.moveBy(Offset(0, move + offset(tester)));
      await tester.pump(const Duration(milliseconds: 200));
      await g.up();
      await tester.pumpAndSettle();
      expect(offset(tester), end);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('点开：标题收起，搜索框上移变玻璃，右侧出现 ✕；点 ✕ 还原', (tester) async {
    await pump(tester);
    final rest = tester.getTopLeft(row).dy;
    await tester.tap(field);
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    var last = 96.0;
    for (var i = 1; i <= 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(top(tester), lessThan(last), reason: '第 $i 帧');
      last = top(tester);
      expect(
        tester.getTopLeft(row).dy - rest,
        closeTo(last - 96, .1),
        reason: '内容与搜索框一起移动',
      );
      await shot(tester, 'open-$i');
    }
    await tester.pumpAndSettle();
    expect(tester.getRect(field), const Rect.fromLTWH(16, 47, 304, 44));
    expect(fill(tester), 0);
    final cancel = find.bySemanticsLabel('取消');
    expect(
      tester.getRect(
        find.ancestor(of: cancel, matching: find.byType(CupertinoGlassSurface)),
      ),
      const Rect.fromLTWH(330, 47, 44, 44),
    );
    await shot(tester, 'open-9');

    // 收起键盘后仍在搜索。
    await tester.enterText(field, '星');
    await tester.tapAt(const Offset(200, 600));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
    expect(top(tester), _safeTop);

    await tester.tap(cancel);
    await tester.pump();
    for (var i = 1; i <= 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await shot(tester, 'close-$i');
    }
    await tester.pumpAndSettle();
    expect(cancelled, 1);
    expect(text.text, isEmpty);
    expect(cancel, findsNothing);
    expect(glass, findsNothing);
    expect(tester.getRect(field), const Rect.fromLTWH(16, 96, 358, 44));
  });

  testWidgets('滚动过再点开：内容不跳，只去掉还露着的标题', (tester) async {
    await pump(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final visible = find.byKey(const ValueKey('row-6'));
    final before = tester.getTopLeft(visible).dy;
    await tester.tap(field);
    await tester.pump();
    expect(tester.getTopLeft(visible).dy, closeTo(before, .1));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(visible).dy, closeTo(before, .1));
    expect(top(tester), _safeTop);
  });

  testWidgets('没有关键词也没有结果时，点别处退出搜索', (tester) async {
    await pump(tester, rows: 1);
    leave = true;
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 600));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
    expect(top(tester), 96);
    expect(cancelled, 0);
  });

  testWidgets('旧系统：一直是灰底，右侧是「取消」，停住时后面是实底', (tester) async {
    await pump(tester, native: false);
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(fill(tester), 1);
    expect(find.byType(CupertinoGlassSurface), findsNothing);
    expect(tester.getRect(find.text('取消')).right, closeTo(374, 1));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(edge, findsOneWidget);
    await shot(tester, 'old');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(top(tester), 96);
  });

  testWidgets('减弱动态效果时直接切换；大字号不溢出', (tester) async {
    await pump(tester, textScale: 3, reduceMotion: true);
    await tester.tap(field);
    await tester.pump();
    await tester.pump();
    expect(top(tester), _safeTop);
    expect(fill(tester), 0);
    await shot(tester, 'large-text');
  });

  testWidgets('点 ✕ 清掉结果，取消后到的结果不再出现', (tester) async {
    final app = AppHarness(
      FakeFactory(
        (m) => FakeSource(
          m,
          onSearch: (_, _) async => const PageResult(
            items: [SearchItem(id: '/1', title: '星之栖处')],
            hasMore: false,
          ),
        ),
      ),
      style: AppPlatformStyle.cupertino,
      nativeControls: true,
    );
    await app.install(tester, [fakeManifestJson('com.example.a', name: '源甲')]);
    app.router.go(SearchRoutes.tab);
    await app.pump(tester, size: const Size(390, 844));
    await tester.tap(field);
    await tester.enterText(field, '星');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('源甲'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('取消'));
    await tester.pumpAndSettle();
    expect(find.text('源甲'), findsNothing);
    expect(find.text('输入关键词后，各个源的结果会分别列出。'), findsOneWidget);
    await app.dispose(tester);
  });
}
