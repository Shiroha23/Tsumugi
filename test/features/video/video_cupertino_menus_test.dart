// iOS 的倍速、清晰度、字幕菜单（ios.md §5.20）。
import 'package:cupertino_ui/cupertino_ui.dart' as c;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/common/cupertino_media_controls.dart';
import 'package:tsumugi/features/video/player/cupertino_video_controls.dart';
import 'package:tsumugi/features/video/player/video_menu.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/content.dart';

import '../../app/android_test_host.dart' show shot;
import '../../shot_fonts.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';
import 'video_page_app.dart';
import 'video_page_host.dart';
import 'video_touch_controls_test.dart' show FakePlayback;

const _content = VideoContent(
  streams: [
    StreamRef(url: 'https://example.com/paper.mp4', quality: '1080p'),
    StreamRef(url: 'https://example.com/paper-sd.mp4', quality: '720p'),
    StreamRef(url: 'https://example.com/paper-x.mp4'),
  ],
  subtitles: [
    SubtitleRef(url: 'https://example.com/zh.srt', lang: '简体中文'),
    SubtitleRef(url: 'https://example.com/en.srt', lang: 'English'),
    SubtitleRef(url: 'https://example.com/x.srt'),
  ],
);

void main() {
  setUpAll(loadShotFonts);

  Future<(AppHarness, FakeVideoPlayer)> landscape(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    double scale = 1,
    Locale? locale,
  }) async {
    if (locale != null) {
      tester.platformDispatcher.localesTestValue = [locale];
    }
    const size = Size(844, 390);
    tester.view.padding = const FakeViewPadding(
      left: 59,
      right: 59,
      bottom: 21,
    );
    tester.view.display.size = size;
    addTearDown(tester.view.display.reset);
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.cupertino,
      size: size,
      videoControls: true,
      onContent: (_) async => _content,
      app: styledVideoApp(AppPlatformStyle.cupertino, brightness, scale),
    );
    app.router.push(VideoRoutes.play(videoSource, videoItem));
    await pumpFrames(tester, 20);
    return (app, players.last);
  }

  final item = find.byType(c.CupertinoMenuItem);

  // 倍速是图标，当前值由读屏读出。
  Finder rate(String value) => findTooltip('倍速，$value').hitTestable();
  Finder pill(String text) =>
      find.widgetWithText(CupertinoVideoPill, text).hitTestable();

  bool controlsVisible(WidgetTester tester) => tester
      .widgetList<CupertinoControlsFade>(find.byType(CupertinoControlsFade))
      // 手势的提示平时不显示，不算控件。
      .where((fade) => fade.child is! Align)
      .every((fade) => fade.visible);

  /// 菜单固定深色；文字是白的，底色由 [c.CupertinoTheme] 的亮度决定。
  void expectDark(WidgetTester tester) {
    final context = tester.element(item.first);
    expect(c.CupertinoTheme.brightnessOf(context), Brightness.dark);
    expect(Theme.of(context).brightness, Brightness.dark);
  }

  for (final brightness in Brightness.values) {
    testWidgets('${brightness.name}：点倍速弹出深色菜单，选中后生效并收起', (tester) async {
      final (app, player) = await landscape(tester, brightness: brightness);
      await tester.tap(rate('1.0×'));
      await pumpFrames(tester, 20);
      expect(item, findsNWidgets(6));
      expect(find.byType(CupertinoGroupRow), findsNothing);
      expectDark(tester);
      final checked = find.ancestor(
        of: find.byIcon(Icons.check_rounded),
        matching: item,
      );
      expect(
        find.descendant(of: checked, matching: find.text('1.0×')),
        findsOneWidget,
      );
      // 从按钮下面弹出，不出屏幕。
      final button = tester.getRect(rate('1.0×').first);
      expect(
        tester.getRect(item.first).top,
        greaterThanOrEqualTo(button.bottom),
      );
      expect(tester.getRect(item.first).right, lessThanOrEqualTo(844));
      await shot(
        tester,
        find.byKey(videoShotBoundary),
        'ios-menu-${brightness.name}-speed',
      );

      // 菜单开着时控件不隐藏。
      await tester.pump(const Duration(seconds: 5));
      await pumpFrames(tester);
      expect(controlsVisible(tester), isTrue);
      expect(item, findsNWidgets(6));

      await tester.tap(find.widgetWithText(c.CupertinoMenuItem, '1.5×'));
      await pumpFrames(tester, 40);
      expect(player.state.rate, 1.5);
      expect(item, findsNothing);
      expect(rate('1.5×'), findsOneWidget);
      // 收起后重新计时。
      expect(controlsVisible(tester), isTrue);
      await tester.pump(const Duration(seconds: 4));
      await pumpFrames(tester, 20);
      expect(controlsVisible(tester), isFalse);
      await closeVideoApp(tester, app);
    });
  }

  testWidgets('竖屏：「···」里直接选清晰度与倍速，没有底部表单，选中后生效', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 54, bottom: 34);
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.cupertino,
      videoControls: true,
      onContent: (_) async => _content,
      app: styledVideoApp(AppPlatformStyle.cupertino, Brightness.light, 1),
    );
    app.router.push(VideoRoutes.play(videoSource, videoItem)).ignore();
    await pumpFrames(tester, 20);
    final player = tester.getRect(find.byType(VideoTouchControls));
    expect(player.top, 54);
    expect(
      tester.getRect(findTooltip('返回')),
      const Rect.fromLTWH(12, 58, 44, 44),
    );
    await shot(tester, find.byKey(videoShotBoundary), 'ios-portrait-bar');
    await tester.tap(findTooltip('更多'));
    await pumpFrames(tester, 20);
    expect(item, findsNWidgets(9));
    expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
    expectDark(tester);
    await shot(tester, find.byKey(videoShotBoundary), 'ios-portrait-more');
    final rate = find.widgetWithText(c.CupertinoMenuItem, '1.5×');
    await tester.ensureVisible(rate);
    await pumpFrames(tester);
    await tester.tap(rate);
    await pumpFrames(tester, 40);
    expect(players.last.state.rate, 1.5);
    expect(item, findsNothing);
    expect(find.byType(CupertinoGroupRow), findsNothing);

    await tester.tap(findTooltip('字幕'));
    await pumpFrames(tester, 20);
    expect(item, findsNWidgets(4));
    await shot(tester, find.byKey(videoShotBoundary), 'ios-portrait-subtitles');
    await tester.tapAt(const Offset(200, 780));
    await pumpFrames(tester, 40);
    await closeVideoApp(tester, app);
  });

  testWidgets('点菜单外面只收起菜单，控件重新计时', (tester) async {
    final (app, player) = await landscape(tester);
    await tester.tap(rate('1.0×'));
    await pumpFrames(tester, 20);
    await tester.tapAt(const Offset(200, 300));
    await pumpFrames(tester, 40);
    expect(item, findsNothing);
    expect(player.state.rate, 1);
    expect(controlsVisible(tester), isTrue);
    await tester.pump(const Duration(seconds: 4));
    await pumpFrames(tester, 20);
    expect(controlsVisible(tester), isFalse);
    await closeVideoApp(tester, app);
  });

  for (final (locale, name, subtitles) in const [
    (Locale('zh', 'CN'), 'zh', '字幕'),
    (Locale('zh', 'TW'), 'hant', '字幕'),
    (Locale('en'), 'en', 'Subtitles'),
  ]) {
    testWidgets('$name：清晰度与字幕也是深色菜单，字幕向上弹出，文字不截断', (tester) async {
      final (app, _) = await landscape(tester, locale: locale);
      void expectWhole() {
        for (final text
            in find
                .descendant(of: item, matching: find.byType(RichText))
                .evaluate()) {
          final paragraph = text.renderObject! as RenderParagraph;
          expect(paragraph.didExceedMaxLines, isFalse);
          expect(
            paragraph.getMaxIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(paragraph.size.width + .5),
          );
        }
      }

      await tester.tap(pill('1080p'));
      await pumpFrames(tester, 20);
      expect(item, findsNWidgets(3));
      expectDark(tester);
      expectWhole();
      await shot(
        tester,
        find.byKey(videoShotBoundary),
        'ios-menu-$name-quality',
      );
      await tester.tap(find.widgetWithText(c.CupertinoMenuItem, '720p'));
      await pumpFrames(tester, 40);
      expect(pill('720p'), findsOneWidget);

      final button = findTooltip(subtitles).hitTestable();
      final icon = find.byIcon(Icons.subtitles_outlined);
      expect(IconTheme.of(tester.element(icon)).color, Colors.white);
      final top = tester.getRect(button).top;
      await tester.tap(button);
      await pumpFrames(tester, 20);
      expect(item, findsNWidgets(4));
      expectDark(tester);
      expectWhole();
      expect(tester.getRect(item.last).bottom, lessThanOrEqualTo(top + .5));
      expect(tester.getRect(item.first).top, greaterThanOrEqualTo(0));
      await shot(
        tester,
        find.byKey(videoShotBoundary),
        'ios-menu-$name-subtitles',
      );
      await tester.tap(find.widgetWithText(c.CupertinoMenuItem, 'English'));
      await pumpFrames(tester, 40);
      await tester.tap(button);
      await pumpFrames(tester, 20);
      expect(
        find.descendant(
          of: find.widgetWithText(c.CupertinoMenuItem, 'English'),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await closeVideoApp(tester, app);
    });
  }

  testWidgets('字号 200% 时放不下的倍速可以滚到', (tester) async {
    final (app, player) = await landscape(tester, scale: 2);
    await tester.tap(rate('1.0×'));
    await pumpFrames(tester, 20);
    expect(tester.takeException(), isNull);
    await shot(tester, find.byKey(videoShotBoundary), 'ios-menu-200');
    final last = find.widgetWithText(c.CupertinoMenuItem, '2.0×');
    await tester.ensureVisible(last);
    await pumpFrames(tester, 20);
    await tester.tap(last);
    await pumpFrames(tester, 40);
    expect(player.state.rate, 2);
    await closeVideoApp(tester, app);
  });

  testWidgets('iOS 26：用系统菜单，固定深色，从按钮处打开', (tester) async {
    final calls = <MethodCall>[];
    const channel = MethodChannel('cn_context_menu');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return [1];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final playback = FakePlayback(
      const VideoPlaybackState(duration: Duration(minutes: 24)),
    );
    addTearDown(playback.dispose);
    final picked = <String>[];
    VideoMenu menu(String label, IconData? icon) => VideoMenu(
      label: label,
      icon: icon,
      text: 'A',
      items: [
        for (final text in ['A', 'B'])
          AppMenuItem(
            value: () => picked.add('$label$text'),
            selected: text == 'A',
            label: text,
          ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light, style: AppPlatformStyle.cupertino),
        home: AppPlatformStyleScope(
          style: AppPlatformStyle.cupertino,
          child: AppNativeControlsScope(
            enabled: true,
            child: VideoTouchControls(
              playback: playback,
              fullscreen: true,
              onToggleFullscreen: () {},
              subtitles: menu('字幕', Icons.subtitles),
              menus: [menu('倍速', null)],
            ),
          ),
        ),
      ),
    );
    for (final button in [pill('A'), findTooltip('字幕')]) {
      final centre = tester.getCenter(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      final call = calls.removeLast();
      final show = call.arguments as Map;
      expect(call.method, 'show');
      expect(show['isDark'], isTrue);
      expect(Offset(show['x'] as double, show['y'] as double), centre);
    }
    expect(item, findsNothing);
    expect(picked, ['倍速B', '字幕B']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
