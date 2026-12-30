// iOS 26 起漫画与小说阅读器的控件用系统的液态玻璃（ios.md §5.21「材质」）。
// 玻璃本身只有模拟器或真机才画得出来，这里检查给它的配置、位置与操作。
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
                  glass: style,
                  focusNode: focus,
                  onKeyEvent: (_, _) => KeyEventResult.ignored,
                  body: const SizedBox.expand(),
                  showControls: visible,
                  title: '星之栖处',
                  subtitle: '第 12 话',
                  settingsIcon: Icons.tune_rounded,
                  onContents: () {},
                  onSettings: () {},
                  controls: CupertinoReaderBar(
                    glass: style,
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
      for (final (style, appearance, tint) in [
        (
          CupertinoGlassStyle.dark,
          n.CNGlassAppearance.dark,
          const Color(0x9928282C),
        ),
        (CupertinoGlassStyle.light, n.CNGlassAppearance.light, null),
      ]) {
        await pump(tester, style: style, app: app);
        expect(configs(tester), hasLength(4));
        for (final config in configs(tester)) {
          expect(config.appearance, appearance);
          expect(config.tint, tint);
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
            const Rect.fromLTWH(390 - 16 - 88, 58, 88, 44),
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
