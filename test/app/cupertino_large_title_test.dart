import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/app_page.dart';
import 'package:tsumugi/shared/ui/cupertino_grouped_page.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

/// 非空时逐帧写成 PNG，供人工查看；字体参数同 cupertino_verification_test。
const _shotDir = String.fromEnvironment('SHOT_DIR');
const _shotFont = String.fromEnvironment('SHOT_FONT');
const _shotIcons = String.fromEnvironment('SHOT_ICONS');

const _safeTop = 47.0;

/// iPhone 的大标题（docs/design/ios.md §3.2）。
void main() {
  setUpAll(() async {
    if (_shotFont.isEmpty) return;
    for (final (family, path) in [
      ('Roboto', _shotFont),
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

  Future<void> pump(
    WidgetTester tester, {
    int rows = 30,
    bool actions = true,
    Size size = const Size(390, 844),
    double textScale = 1,
    bool reduceMotion = false,
    RefreshCallback? onRefresh,
  }) async {
    tester.view.physicalSize = size;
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
          home: CupertinoGroupedPage.slivers(
            title: '源',
            root: true,
            // 与「我的」相同，大标题下再加 16（ios.md §5.11）。
            top: 16,
            onRefresh: onRefresh,
            actions: [
              if (actions)
                AppPageAction(
                  icon: Icons.delete_outline_rounded,
                  label: '管理',
                  onPressed: () {},
                ),
            ],
            slivers: [
              CupertinoSliverGroup(
                itemCount: rows,
                itemBuilder: (_, i) => CupertinoGroupRow(title: Text('第 $i 行')),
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

  final inline = find.byKey(const ValueKey('inline-title'));
  Finder large() =>
      find.byWidgetPredicate((w) => w is Text && w.data == '源').first;
  double firstRow(WidgetTester tester) =>
      tester.getTopLeft(find.byType(CupertinoGroupRow).first).dy;

  testWidgets('有按钮时大标题与按钮同一行，左对齐到 16', (tester) async {
    await pump(tester);
    expect(tester.getTopLeft(large()), const Offset(16, _safeTop + 5.5));
    expect(tester.getSize(large()).height, 41);
    expect(inline, findsNothing);
    final button = find.byType(CupertinoBarButton);
    expect(tester.getCenter(button).dy, tester.getCenter(large()).dy);
    expect(tester.getRect(large()).overlaps(tester.getRect(button)), isFalse);
    // 大标题下方 18，再加分组上方的 16。
    expect(firstRow(tester), _safeTop + 5.5 + 41 + 18 + 16);
  });

  testWidgets('没有按钮的根页紧跟状态栏', (tester) async {
    await pump(tester, actions: false);
    expect(tester.getTopLeft(large()), const Offset(16, _safeTop));
    expect(firstRow(tester), _safeTop + 41 + 18 + 16);
  });

  testWidgets('下拉时大标题跟着内容往下走并略微放大，松手后回到原处', (tester) async {
    await pump(tester, actions: false);
    final row = firstRow(tester);
    final title = tester.getRect(large());
    final gesture = await tester.startGesture(const Offset(195, 300));
    var width = title.width;
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      final pulled = firstRow(tester) - row;
      final rect = tester.getRect(large());
      expect(pulled, i == 0 ? greaterThanOrEqualTo(0) : greaterThan(0));
      expect(rect.left, moreOrLessEquals(16, epsilon: 0.01));
      expect(rect.width, greaterThanOrEqualTo(width));
      // 按字的下缘放大，与内容的距离不变。
      expect(rect.bottom, moreOrLessEquals(title.bottom + pulled, epsilon: 1));
      width = rect.width;
      await shot(tester, 'pull_$i');
    }
    expect(width, greaterThan(title.width * 1.02));
    expect(width, lessThanOrEqualTo(title.width * 1.1 + 0.01));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(large()), title);
  });

  testWidgets('与按钮同一行的大标题下拉时不动', (tester) async {
    await pump(tester);
    final title = tester.getRect(large());
    final gesture = await tester.startGesture(const Offset(195, 300));
    await gesture.moveBy(const Offset(0, 40));
    await gesture.moveBy(const Offset(0, 80));
    await tester.pump();
    expect(tester.getRect(large()), title);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('滚动时标题跟手上移，收起后换成居中的小标题', (tester) async {
    await pump(tester);
    final top = firstRow(tester);
    final title = tester.getTopLeft(large()).dy;
    final gesture = await tester.startGesture(const Offset(195, 600));
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    var last = firstRow(tester);
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 16));
      final row = firstRow(tester);
      expect(last - row, moreOrLessEquals(10, epsilon: .5), reason: '第 $i 帧');
      last = row;
      if (inline.evaluate().isEmpty) {
        expect(
          title - tester.getTopLeft(large()).dy,
          moreOrLessEquals(top - row, epsilon: .5),
        );
      }
      await shot(tester, 'scroll-$i');
    }
    await tester.pump(const Duration(milliseconds: 200));
    expect(inline, findsOneWidget);
    final text = find.descendant(of: inline, matching: find.byType(Text));
    expect(tester.getCenter(text).dx, 195);
    expect(tester.getCenter(text).dy, _safeTop + 26);
    await gesture.up();
    await tester.pumpAndSettle();
    await shot(tester, 'scroll-end');
  });

  testWidgets('停在半途时归到较近的一端', (tester) async {
    // 大字号时收起的行程才明显：标题最高 60 × 41/34，下方 18，收起后 48。
    const range = 60 * 41 / 34 + 18 - 48;
    await pump(tester, textScale: 2);
    final top = firstRow(tester);
    // 先挪 20（过了触发滚动的距离），再挪 [dy]（为负时往回）。
    Future<void> release(double dy) async {
      final gesture = await tester.startGesture(const Offset(195, 600));
      var ms = 0;
      Future<void> move(double by) async {
        ms += 16;
        await gesture.moveBy(
          Offset(0, by),
          timeStamp: Duration(milliseconds: ms),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }

      await move(-20);
      await move(-dy);
      // 停住再松手，没有惯性。
      for (var i = 0; i < 12; i++) {
        await move(0);
      }
      await gesture.up(timeStamp: Duration(milliseconds: ms + 16));
      await tester.pumpAndSettle();
    }

    await release(-12);
    expect(firstRow(tester), top);
    await release(4);
    expect(firstRow(tester), moreOrLessEquals(top - range, epsilon: .5));
    expect(inline, findsOneWidget);
  });

  testWidgets('内容不满一屏：松手后标题回到展开', (tester) async {
    await pump(tester, rows: 3);
    final top = firstRow(tester);
    await tester.drag(find.text('第 1 行'), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(firstRow(tester), top);
    expect(inline, findsNothing);
  });

  testWidgets('点状态栏回到顶部并展开标题', (tester) async {
    await pump(tester);
    final top = firstRow(tester);
    await tester.drag(find.text('第 5 行'), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(inline, findsOneWidget);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.statusBar.name,
      SystemChannels.statusBar.codec.encodeMethodCall(
        const MethodCall('handleScrollToTop'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(firstRow(tester), top);
    expect(inline, findsNothing);
  });

  testWidgets('下拉刷新仍可用', (tester) async {
    var refreshed = 0;
    await pump(tester, onRefresh: () async => refreshed++);
    final gesture = await tester.startGesture(const Offset(195, 300));
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
      if (i.isEven) await shot(tester, 'pull-${i ~/ 2}');
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(refreshed, 1);
  });

  testWidgets('大字号、减弱动态效果与横屏不溢出', (tester) async {
    await pump(tester, textScale: 3.1, reduceMotion: true);
    expect(tester.takeException(), isNull);
    await tester.drag(find.text('第 2 行'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(inline, findsOneWidget);
    await pump(tester, size: const Size(844, 390));
    // 横屏高度不足：标题在导航栏中间，没有大标题。
    expect(tester.getCenter(find.text('源')).dx, 422);
    expect(tester.takeException(), isNull);
  });
}
