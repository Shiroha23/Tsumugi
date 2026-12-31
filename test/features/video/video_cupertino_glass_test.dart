// iOS 26 起播放画面上的控件用系统的液态玻璃（ios.md §5.20「材质」）。
// 玻璃本身只有模拟器或真机才画得出来，这里检查给它的配置、位置与操作。
import 'package:cupertino_native_better/cupertino_native_better.dart' as n;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/common/cupertino_media_controls.dart';
import 'package:tsumugi/features/video/player/cupertino_video_controls.dart';
import 'package:tsumugi/features/video/player/video_menu.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../../tooltip_finder.dart';
import 'video_touch_controls_test.dart' show FakePlayback;

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);

void main() {
  final glass = find.byType(n.LiquidGlassContainer);
  final hiddenGlass = find.byType(n.LiquidGlassContainer, skipOffstage: false);

  Finder dim(Color color) =>
      find.byWidgetPredicate((w) => w is ColoredBox && w.color == color);

  Widget app(
    Widget child, {
    bool native = true,
    bool highContrast = false,
    Brightness brightness = Brightness.light,
  }) => MaterialApp(
    theme: buildTheme(brightness, style: AppPlatformStyle.cupertino),
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(highContrast: highContrast),
        child: AppPlatformStyleScope(
          style: AppPlatformStyle.cupertino,
          child: AppNativeControlsScope(
            enabled: native,
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    ),
  );

  Future<(FakePlayback, List<String>)> pump(
    WidgetTester tester, {
    bool native = true,
    bool fullscreen = true,
    bool highContrast = false,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final playback = FakePlayback(
      const VideoPlaybackState(
        playing: true,
        position: Duration(minutes: 6),
        duration: Duration(minutes: 24),
      ),
    );
    addTearDown(playback.dispose);
    final events = <String>[];
    await tester.pumpWidget(
      app(
        VideoTouchControls(
          playback: playback,
          fullscreen: fullscreen,
          title: '第七个夏天',
          onBack: () => events.add('back'),
          onToggleFullscreen: () => events.add('fullscreen'),
          menus: const [
            VideoMenu(
              label: '倍速',
              icon: Icons.speed_rounded,
              text: '1.0×',
              items: [],
            ),
          ],
          onLeave: fullscreen ? null : () => events.add('leave'),
          inlineMenus: const [
            VideoMenu(label: '字幕', icon: Icons.subtitles, text: '', items: []),
            VideoMenu(label: '更多', icon: Icons.more_horiz, text: '', items: []),
          ],
        ),
        native: native,
        highContrast: highContrast,
        brightness: brightness,
      ),
    );
    // 控件包在调试模式下等 0.5 秒才创建原生视图。
    await tester.pump(const Duration(milliseconds: 600));
    return (playback, events);
  }

  for (final brightness in Brightness.values) {
    testWidgets('${brightness.name}：关闭、倍速、播放键与控件条都是不着色的玻璃，后面压暗，尺寸不变', (
      tester,
    ) async {
      await pump(tester, brightness: brightness);
      final configs = [
        for (final widget in tester.widgetList<n.LiquidGlassContainer>(glass))
          widget.config,
      ];
      expect(configs, hasLength(4));
      for (final config in configs) {
        expect(config.appearance, n.CNGlassAppearance.dark);
        // HIG：画面上的控件用 clear，不着色，靠 35% 的压暗层保证清楚。
        expect(config.effect, n.CNGlassEffect.clear);
        expect(config.shape, n.CNGlassEffectShape.capsule);
        expect(config.tint, isNull);
        // 点按由 Flutter 处理，玻璃不能接走触摸。
        expect(config.interactive, isFalse);
      }
      expect(find.byType(BackdropFilter), findsNothing);
      expect(dim(const Color(0x59000000)), findsOneWidget);
      final rects = [
        for (final element in glass.evaluate())
          tester.getRect(find.byElementPredicate((e) => e == element)),
      ];
      expect(
        rects,
        containsAll([
          const Rect.fromLTWH(60, 20, 44, 44),
          Rect.fromCenter(
            center: const Offset(422, 195),
            width: 64,
            height: 64,
          ),
          // 倍速是圆形图标。
          const Rect.fromLTWH(784 - 44, 20, 44, 44),
          const Rect.fromLTRB(60, 390 - 24 - 34, 784, 390 - 24),
        ]),
      );
      expect(
        IconTheme.of(tester.element(find.byIcon(Icons.close_rounded))).color,
        Colors.white,
      );
    }, variant: _ios);
  }

  testWidgets('点按与拖进度条照常，读屏名称不变', (tester) async {
    final semantics = tester.ensureSemantics();
    final (playback, events) = await pump(tester);
    for (final label in ['退出全屏', '暂停', '倍速，1.0×', '上一集', '下一集']) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    await tester.tap(findTooltip('暂停'));
    await tester.pump();
    expect(playback.calls, ['pause']);

    final slider = tester.getRect(find.byType(CupertinoTrackSlider));
    final drag = await tester.startGesture(
      Offset(slider.left + slider.width / 4, slider.center.dy),
    );
    await drag.moveTo(Offset(slider.left + slider.width / 2, slider.center.dy));
    await tester.pump();
    await drag.up();
    await tester.pump();
    expect(playback.seeks.single.inMinutes, closeTo(12, 1));

    await tester.tap(findTooltip('退出全屏'));
    expect(events, ['back']);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    semantics.dispose();
  }, variant: _ios);

  testWidgets('玻璃与文字逐帧同步淡出；隐藏后原生视图留着，点不到，再点画面时恢复', (tester) async {
    final (playback, events) = await pump(tester);
    final before = hiddenGlass.evaluate().toList();
    double opacity(Finder of) => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: of,
                matching: find.byType(Opacity, skipOffstage: false),
              )
              .first,
        )
        .opacity;
    final title = find.text('第七个夏天', skipOffstage: false);

    await tester.pump(const Duration(seconds: 3));
    final values = <double>[];
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final value = opacity(title);
      values.add(value);
      for (var g = 0; g < 4; g++) {
        expect(opacity(hiddenGlass.at(g)), value);
      }
    }
    expect(values.where((v) => v > .05 && v < .95), isNotEmpty);
    expect(values.last, 0);

    // 留在树上但不画。
    expect(glass, findsNothing);
    expect(hiddenGlass.evaluate().toList(), before);
    await tester.tapAt(const Offset(82, 42));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(events, isEmpty);
    expect(playback.calls, isEmpty);
    expect(glass, findsNWidgets(4));
    expect(hiddenGlass.evaluate().toList(), before);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }, variant: _ios);

  testWidgets('增强对比度时玻璃不透明', (tester) async {
    await pump(tester, highContrast: true);
    for (final widget in tester.widgetList<n.LiquidGlassContainer>(glass)) {
      expect(widget.config.tint, const Color(0xFF28282C));
    }
  }, variant: _ios);

  testWidgets('不全屏：返回、字幕与「···」、播放键、控件条也是系统玻璃，隐藏后留着', (tester) async {
    final (_, events) = await pump(tester, fullscreen: false);
    expect(find.byType(BackdropFilter), findsNothing);
    final rects = [
      for (final element in glass.evaluate())
        tester.getRect(find.byElementPredicate((e) => e == element)),
    ];
    expect(rects, hasLength(4));
    expect(
      rects,
      containsAll([
        const Rect.fromLTWH(12, 4, 44, 44),
        const Rect.fromLTRB(844 - 12 - 104, 4, 844 - 12, 48),
      ]),
    );
    final before = hiddenGlass.evaluate().toList();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(glass, findsNothing);
    expect(hiddenGlass.evaluate().toList(), before);
    // 隐藏时点不到返回，点一下先叫出控件。
    await tester.tapAt(const Offset(34, 26));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(events, isEmpty);
    await tester.tap(findTooltip('返回'));
    expect(events, ['leave']);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }, variant: _ios);

  testWidgets('iOS 26 以前仍是 Flutter 画的底色', (tester) async {
    await pump(tester, native: false, fullscreen: false);
    expect(glass, findsNothing);
    expect(find.byType(BackdropFilter), findsNWidgets(4));
    await pump(tester, native: false);
    expect(dim(const Color(0x4D000000)), findsOneWidget);
    expect(glass, findsNothing);
    expect(find.byType(BackdropFilter), findsNWidgets(4));
    // 旧系统隐藏后仍从树上移除。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoGlass, skipOffstage: false), findsNothing);
  }, variant: _ios);

  testWidgets('底部控件条可以单独退回 Flutter 画的底色', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        CupertinoVideoControls(
          state: const VideoPlaybackState(duration: Duration(minutes: 24)),
          position: Duration.zero,
          fullscreen: true,
          barGlass: false,
          onPlayPause: () {},
          onPrevious: null,
          onNext: null,
          onScrub: (_) {},
          onSeek: (_) {},
          onEnterFullscreen: () {},
        ),
      ),
    );
    expect(glass, findsOneWidget);
    expect(tester.getSize(glass), const Size(64, 64));
    expect(
      tester.getRect(find.byType(BackdropFilter)),
      const Rect.fromLTRB(60, 390 - 24 - 34, 784, 390 - 24),
    );
  }, variant: _ios);
}
