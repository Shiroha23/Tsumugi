// 安卓的字幕、清晰度、倍速菜单（android.md §5.9）。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/player/material_video_controls.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/content.dart';

import '../../app/android_test_host.dart' show shot;
import '../../shot_fonts.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';
import 'video_page_app.dart';
import 'video_page_host.dart';

const _content = VideoContent(
  streams: [
    StreamRef(url: 'https://example.com/paper.mp4', quality: '1080p'),
    StreamRef(url: 'https://example.com/paper-sd.mp4', quality: '720p'),
  ],
  subtitles: [
    SubtitleRef(url: 'https://example.com/zh.srt', lang: '简体中文'),
    SubtitleRef(url: 'https://example.com/en.srt', lang: 'English'),
  ],
);

void main() {
  setUpAll(loadShotFonts);

  final item = find.byType(MenuItemButton);

  Future<(AppHarness, FakeVideoPlayer)> open(
    WidgetTester tester,
    Size size, {
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.padding = size.width > size.height && size.height < 480
        ? const FakeViewPadding(left: 32, bottom: 16)
        : const FakeViewPadding(top: 32, bottom: 24);
    tester.view.display.size = size;
    addTearDown(tester.view.display.reset);
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.material,
      size: size,
      videoControls: true,
      onContent: (_) async => _content,
      app: styledVideoApp(AppPlatformStyle.material, brightness, 1),
    );
    app.router.push(VideoRoutes.play(videoSource, videoItem)).ignore();
    await pumpFrames(tester, 20);
    return (app, players.last);
  }

  Future<void> choose(WidgetTester tester, String label) async {
    final target = find.widgetWithText(MenuItemButton, label);
    await tester.ensureVisible(target);
    await pumpFrames(tester);
    await tester.tap(target);
    await pumpFrames(tester, 20);
  }

  /// 菜单从画面上打开，用深色方案。
  void expectDark(WidgetTester tester) =>
      expect(Theme.of(tester.element(item.first)).brightness, Brightness.dark);

  bool barShown(WidgetTester tester) =>
      findTooltip('更多').hitTestable().evaluate().isNotEmpty;

  for (final (name, size) in const [
    ('phone', Size(390, 844)),
    ('tablet', Size(1280, 800)),
    ('tablet-portrait', Size(800, 1280)),
  ]) {
    testWidgets('$name：「⋮」里直接选清晰度与倍速；菜单开着时按钮不隐藏', (tester) async {
      final (app, player) = await open(tester, size);
      expect(find.byType(AppBar), findsNothing);
      expect(tester.getRect(find.byType(VideoTouchControls)).top, 32);
      // 量到的是图标，触控区四边各多 12。
      expect(
        tester.getRect(findTooltip('返回')).inflate(12),
        const Rect.fromLTWH(4, 36, 48, 48),
      );
      final right = tester.getRect(find.byType(VideoTouchControls)).right;
      expect(tester.getRect(findTooltip('更多')).right, right - 16);
      expect(tester.getRect(findTooltip('字幕')).right, right - 64);
      await shot(tester, find.byKey(videoShotBoundary), 'md-bar-$name');

      await tester.tap(findTooltip('更多'));
      await pumpFrames(tester, 20);
      expect(item, findsNWidgets(8));
      expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
      expect(find.byType(BottomSheet), findsNothing);
      expectDark(tester);
      await shot(tester, find.byKey(videoShotBoundary), 'md-more-$name');
      await tester.pump(const Duration(seconds: 5));
      await pumpFrames(tester, 20);
      expect(item, findsNWidgets(8));
      expect(tester.getSize(item.first).height, greaterThanOrEqualTo(48));
      await choose(tester, '1.5×');
      expect(player.state.rate, 1.5);
      expect(item, findsNothing);
      expect(barShown(tester), isTrue);
      await tester.pump(const Duration(seconds: 4));
      await pumpFrames(tester, 20);
      expect(barShown(tester), isFalse);
      expect(findTooltip('返回').hitTestable(), findsNothing);
      await closeVideoApp(tester, app);
    });
  }

  testWidgets('字幕菜单；换清晰度后按钮还在', (tester) async {
    final (app, player) = await open(tester, const Size(390, 844));
    await tester.tap(findTooltip('字幕'));
    await pumpFrames(tester, 20);
    expect(item, findsNWidgets(3));
    await shot(tester, find.byKey(videoShotBoundary), 'md-subtitles-phone');
    await choose(tester, 'English');
    await tester.tap(findTooltip('更多'));
    await pumpFrames(tester, 20);
    await choose(tester, '720p');
    expect(player.starts, hasLength(2));
    expect(barShown(tester), isTrue);
    await closeVideoApp(tester, app);
  });

  testWidgets('横屏全屏：倍速从按钮处的菜单里选，「⋮」里只有清晰度', (tester) async {
    final (app, player) = await open(tester, const Size(844, 390));
    expect(find.byType(MaterialVideoTopBar), findsOneWidget);
    double left(Finder finder) => tester.getRect(finder).left;
    expect(left(findTooltip('字幕')), lessThan(left(find.text('1.0×'))));
    expect(left(find.text('1.0×')), lessThan(left(find.text('选集'))));
    expect(left(find.text('选集')), lessThan(left(findTooltip('更多'))));
    await tester.tap(find.text('1.0×'));
    await pumpFrames(tester, 20);
    expect(item, findsNWidgets(6));
    expect(find.byType(BottomSheet), findsNothing);
    expectDark(tester);
    expect(tester.takeException(), isNull);
    await shot(tester, find.byKey(videoShotBoundary), 'md-speed-full');
    await tester.pump(const Duration(seconds: 5));
    await pumpFrames(tester, 20);
    expect(item, findsNWidgets(6));
    await choose(tester, '2.0×');
    expect(player.state.rate, 2);
    expect(find.text('2.0×'), findsOneWidget);
    await tester.tap(findTooltip('更多'));
    await pumpFrames(tester, 20);
    expect(item, findsNWidgets(2));
    await shot(tester, find.byKey(videoShotBoundary), 'md-more-full');
    await choose(tester, '720p');
    expect(player.starts, hasLength(2));
    await closeVideoApp(tester, app);
  });
}
