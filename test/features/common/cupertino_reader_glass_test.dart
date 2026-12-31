// iOS 26 起漫画与小说阅读器的控件用系统的液态玻璃（ios.md §5.21「材质」）。
// 玻璃本身只有模拟器或真机才画得出来，这里检查给它的配置、位置与操作。
import 'dart:typed_data';

import 'package:cupertino_native_better/cupertino_native_better.dart' as n;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/common/cupertino_media_controls.dart';
import 'package:tsumugi/features/common/cupertino_reader.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../../tooltip_finder.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);

void main() {
  final glass = find.byType(n.LiquidGlassContainer);
  final hiddenGlass = find.byType(n.LiquidGlassContainer, skipOffstage: false);
  final focus = FocusNode();
  tearDownAll(focus.dispose);

  Future<void> pump(
    WidgetTester tester, {
    CupertinoGlassStyle style = CupertinoGlassStyle.dark,
    Brightness app = Brightness.light,
    bool native = true,
    bool followsPicture = false,
    Widget body = const SizedBox.expand(),
    bool visible = true,
    bool highContrast = false,
    VoidCallback? onNext,
    ValueChanged<double>? onSeek,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(app, style: AppPlatformStyle.cupertino),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              highContrast: highContrast,
              padding: const EdgeInsets.only(top: 54, bottom: 34),
            ),
            child: AppPlatformStyleScope(
              style: AppPlatformStyle.cupertino,
              child: AppNativeControlsScope(
                enabled: native,
                child: CupertinoReaderFrame(
                  background: Colors.black,
                  pageTheme: buildTheme(
                    style == CupertinoGlassStyle.light
                        ? Brightness.light
                        : Brightness.dark,
                    style: AppPlatformStyle.cupertino,
                  ),
                  glass: followsPicture ? null : style,
                  focusNode: focus,
                  onKeyEvent: (_, _) => KeyEventResult.ignored,
                  body: body,
                  showControls: visible,
                  title: '星之栖处',
                  subtitle: '第 12 话',
                  settingsIcon: Icons.tune_rounded,
                  onContents: () {},
                  onSettings: () {},
                  controls: (glass) => CupertinoReaderBar(
                    glass: glass,
                    value: 8,
                    max: 19,
                    divisions: 19,
                    sliderLabel: '漫画页码',
                    start: '9',
                    startOf: (v) => '${v.round() + 1}',
                    end: '20',
                    widest: '20',
                    captionOf: (v) => '${v.round() + 1} / 20',
                    onSeek: onSeek ?? (_) {},
                    onPrevious: () {},
                    onNext: onNext ?? () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // 控件包在调试模式下等 0.5 秒才创建原生视图。
    await tester.pump(const Duration(milliseconds: 600));
  }

  List<n.LiquidGlassConfig> configs(WidgetTester tester) => [
    for (final widget in tester.widgetList<n.LiquidGlassContainer>(glass))
      widget.config,
  ];

  for (final app in Brightness.values) {
    testWidgets('应用为 ${app.name} 时，玻璃的深浅只跟着阅读背景，位置不变', (tester) async {
      for (final (style, appearance) in [
        (CupertinoGlassStyle.dark, n.CNGlassAppearance.dark),
        (CupertinoGlassStyle.light, n.CNGlassAppearance.light),
      ]) {
        await pump(tester, style: style, app: app);
        expect(configs(tester), hasLength(4));
        for (final config in configs(tester)) {
          expect(config.appearance, appearance);
          expect(config.tint, isNull);
          expect(config.effect, n.CNGlassEffect.regular);
          expect(config.shape, n.CNGlassEffectShape.capsule);
          // 点按由 Flutter 处理，玻璃不能接走触摸。
          expect(config.interactive, isFalse);
        }
        // 轨道的颜色也只跟着阅读背景，不用随应用的默认值。
        expect(
          tester
              .widget<n.CNSlider>(find.byType(n.CNSlider))
              .trackBackgroundColor,
          style == CupertinoGlassStyle.light
              ? const Color(0x33787880)
              : Colors.white.withValues(alpha: .3),
        );
        expect(find.byType(BackdropFilter), findsNothing);
        final rects = [
          for (final element in glass.evaluate())
            tester.getRect(find.byElementPredicate((e) => e == element)),
        ];
        expect(
          rects,
          containsAll([
            const Rect.fromLTWH(16, 58, 44, 44),
            const Rect.fromLTWH(390 - 16 - 104, 58, 104, 44),
            const Rect.fromLTRB(16, 844 - 90, 374, 844 - 34),
          ]),
        );
        expect(
          IconTheme.of(
            tester.element(find.byIcon(Icons.format_list_bulleted_rounded)),
          ).color,
          style.foreground,
        );
      }
    }, variant: _ios);
  }

  Color? icon(WidgetTester tester, IconData icon) =>
      IconTheme.of(tester.element(find.byIcon(icon))).color;

  for (final (app, name, foreground) in [
    (Brightness.light, '浅色', Colors.black),
    (Brightness.dark, '深色', Colors.white),
  ]) {
    testWidgets('正文是图片：iOS 26 以前控件跟着应用的$name外观', (tester) async {
      await pump(tester, followsPicture: true, app: app, native: false);
      expect(icon(tester, Icons.format_list_bulleted_rounded), foreground);
      expect(icon(tester, Icons.tune_rounded), foreground);
    }, variant: _ios);
  }

  testWidgets('正文是图片：iOS 26 起玻璃与图标随后面的画面变，上下各自判断，不加暗层', (tester) async {
    Future<void> show(Color top, Color bottom, Brightness app) async {
      await pump(
        tester,
        followsPicture: true,
        app: app,
        body: Column(
          children: [
            Expanded(
              child: ColoredBox(color: top, child: const SizedBox.expand()),
            ),
            Expanded(
              child: ColoredBox(color: bottom, child: const SizedBox.expand()),
            ),
          ],
        ),
      );
      // 读回画面要等真实的时间。
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    await show(Colors.white, Colors.black, Brightness.dark);
    expect(icon(tester, Icons.format_list_bulleted_rounded), Colors.black);
    expect(configs(tester).map((c) => c.appearance), [
      for (var i = 0; i < 3; i++) n.CNGlassAppearance.light,
      n.CNGlassAppearance.dark,
    ]);
    expect(configs(tester).map((c) => c.effect).toSet(), {
      n.CNGlassEffect.regular,
    });
    expect(
      find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == CupertinoGlass.dim,
      ),
      findsNothing,
    );
    await show(Colors.black, Colors.white, Brightness.light);
    expect(icon(tester, Icons.format_list_bulleted_rounded), Colors.white);
    expect(configs(tester).last.appearance, n.CNGlassAppearance.light);
  }, variant: _ios);

  test('画面亮度在分界附近不来回变', () {
    bool bright(int grey, bool? before) => readerPictureIsBright(
      ByteData.sublistView(
        Uint8List.fromList([
          // 第一行不在量的范围里。
          for (var i = 0; i < 2; i++) ...[0, 0, 0, 255],
          for (var i = 0; i < 2; i++) ...[grey, grey, grey, 255],
        ]),
      ),
      width: 2,
      fromRow: 1,
      toRow: 2,
      before: before,
    );
    expect([bright(255, null), bright(0, null)], [true, false]);
    // 128 / 255 ≈ 0.5。
    expect([bright(125, true), bright(131, false)], [true, false]);
    expect([bright(100, true), bright(150, false)], [false, true]);
  });

  testWidgets('增强对比度时玻璃不透明', (tester) async {
    await pump(tester, highContrast: true);
    expect(configs(tester).map((c) => c.tint).toSet(), {
      const Color(0xFF28282C),
    });
    await pump(tester, style: CupertinoGlassStyle.light, highContrast: true);
    expect(configs(tester).map((c) => c.tint).toSet(), {Colors.white});
  }, variant: _ios);

  testWidgets('隐藏时先建好玻璃但不画，显示后用同一批；隐藏后点不到', (tester) async {
    var next = 0;
    await pump(tester, visible: false, onNext: () => next++);
    expect(glass, findsNothing);
    final before = hiddenGlass.evaluate().toList();
    expect(before, hasLength(4));

    double opacity(Finder of) => tester
        .widget<Opacity>(
          find.ancestor(of: of, matching: find.byType(Opacity)).first,
        )
        .opacity;
    await pump(tester, onNext: () => next++);
    await tester.pumpAndSettle();
    expect(glass.evaluate().toList(), before);
    expect(opacity(glass.first), 1);
    await tester.tap(findTooltip('下一章'));
    expect(next, 1);

    final at = tester.getCenter(findTooltip('下一章'));
    await pump(tester, visible: false, onNext: () => next++);
    await tester.pumpAndSettle();
    expect(glass, findsNothing);
    expect(hiddenGlass.evaluate().toList(), before);
    await tester.tapAt(at);
    expect(next, 1);
    expect(find.bySemanticsLabel('下一章'), findsNothing);
  }, variant: _ios);

  testWidgets('滑块颜色：漫画为黑或白，小说为系统蓝，深浅跟着玻璃', (tester) async {
    for (final (glass, tinted, color) in [
      (CupertinoGlassStyle.light, false, Colors.black),
      (CupertinoGlassStyle.dark, false, Colors.white),
      (CupertinoGlassStyle.light, true, const Color(0xFF0088FF)),
      (CupertinoGlassStyle.dark, true, const Color(0xFF0091FF)),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CupertinoReaderBar(
              glass: glass,
              tinted: tinted,
              value: 1,
              max: 9,
              sliderLabel: '页码',
              start: '2',
              startOf: (v) => '$v',
              end: '10',
              widest: '10',
              captionOf: (v) => '$v',
              onSeek: (_) {},
              onPrevious: null,
              onNext: null,
            ),
          ),
        ),
      );
      final slider = tester.widget<CupertinoTrackSlider>(
        find.byType(CupertinoTrackSlider),
      );
      expect(slider.color, color);
    }
  }, variant: _ios);

  testWidgets('滑块照常跳转', (tester) async {
    final seeks = <double>[];
    await pump(tester, onSeek: seeks.add);
    final slider = tester.getRect(find.byType(CupertinoTrackSlider));
    final drag = await tester.startGesture(
      Offset(slider.left + slider.width * .45, slider.center.dy),
    );
    await drag.moveTo(Offset(slider.right - 4, slider.center.dy));
    await tester.pump();
    expect(seeks, isEmpty);
    await drag.up();
    await tester.pump();
    expect(seeks.single, greaterThan(15));
  }, variant: _ios);

  testWidgets('iOS 26 以前仍是 Flutter 画的底色，隐藏后移除', (tester) async {
    await pump(tester, native: false);
    expect(glass, findsNothing);
    expect(find.byType(BackdropFilter), findsNWidgets(4));
    await pump(tester, native: false, visible: false);
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoGlass, skipOffstage: false), findsNothing);
  }, variant: _ios);
}
