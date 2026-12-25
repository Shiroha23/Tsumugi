// iOS 阅读器与播放器的浮动控件（docs/design/ios.md §5.20–§5.22、§7）。
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/common/cupertino_media_controls.dart';
import 'package:tsumugi/features/common/cupertino_reader.dart';
import 'package:tsumugi/features/video/player/cupertino_video_controls.dart';
import 'package:tsumugi/features/video/player/material_video_controls.dart';
import 'package:tsumugi/features/video/player/video_episode_panel.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_player_layout.dart';
import 'package:tsumugi/features/video/player/video_playlist.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/cupertino_motion.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/source.dart';

import '../features/video/video_touch_controls_test.dart' show FakePlayback;
import '../tooltip_finder.dart';

ThemeData _theme(Brightness brightness) => buildTheme(
  brightness,
  style: AppPlatformStyle.cupertino,
).copyWith(platform: TargetPlatform.iOS);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
  EdgeInsets padding = EdgeInsets.zero,
  double textScale = 1,
  bool highContrast = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: _theme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: padding,
            textScaler: TextScaler.linear(textScale),
            highContrast: highContrast,
          ),
          child: child!,
        ),
        home: child,
      ),
    ),
  );
}

void main() {
  group('阅读器', () {
    final focus = FocusNode();
    tearDownAll(focus.dispose);

    Widget frame({
      bool visible = true,
      bool rtl = false,
      double value = 8,
      double max = 19,
      CupertinoGlassStyle glass = CupertinoGlassStyle.dark,
      ValueChanged<double>? onSeek,
      VoidCallback? onPrevious,
    }) => CupertinoReaderFrame(
      background: Colors.black,
      pageTheme: _theme(Brightness.dark),
      glass: glass,
      focusNode: focus,
      onKeyEvent: (_, _) => KeyEventResult.ignored,
      body: const SizedBox.expand(),
      showControls: visible,
      title: '星之栖处',
      subtitle: '第 12 话',
      settingsIcon: Icons.tune_rounded,
      onContents: () {},
      onSettings: () {},
      badge: const Text('9/20'),
      controls: CupertinoReaderBar(
        glass: glass,
        value: value,
        max: max,
        divisions: max > 0 ? max.round() : null,
        rtl: rtl,
        sliderLabel: '漫画页码',
        start: '${value.round() + 1}',
        startOf: (v) => '${v.round() + 1}',
        end: '20',
        widest: '20',
        captionOf: (v) => '${v.round() + 1} / 20',
        onSeek: onSeek ?? (_) {},
        onPrevious: onPrevious,
        onNext: () {},
      ),
    );

    testWidgets('位置照画板：上距顶 58，下距底 34、高 56，左右 16', (tester) async {
      await _pump(
        tester,
        frame(),
        padding: const EdgeInsets.only(top: 54, bottom: 34),
      );
      final glass = find.byType(CupertinoGlass);
      final rects = [for (var i = 0; i < 4; i++) tester.getRect(glass.at(i))];
      expect(rects[0], const Rect.fromLTWH(16, 58, 44, 44));
      expect(rects[1], const Rect.fromLTWH(390 - 16 - 88, 58, 88, 44));
      expect(rects[2].top, 58);
      expect(rects[2].height, 44);
      expect(rects[2].center.dx, 195);
      expect(rects[3], const Rect.fromLTRB(16, 844 - 90, 374, 844 - 34));
      for (final label in ['返回', '目录', '阅读设置', '上一章', '下一章']) {
        expect(tester.getSize(findTooltip(label)), const Size(44, 44));
      }
    });

    testWidgets('没有安全区时底部留 16；iPad 上底部胶囊宽 640 居中', (tester) async {
      await _pump(tester, frame(), size: const Size(1180, 820));
      expect(
        tester.getRect(find.byType(CupertinoGlass).last),
        const Rect.fromLTWH(270, 820 - 16 - 56, 640, 56),
      );
    });

    testWidgets('显示与隐藏逐帧符合弹簧；模糊与透明度同步；隐藏后移除', (tester) async {
      double opacity() => tester
          .widget<Opacity>(
            find
                .ancestor(
                  of: findTooltip('上一章'),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;
      await _pump(tester, frame(visible: false));
      expect(findTooltip('返回'), findsNothing);
      await _pump(tester, frame());
      for (final ms in [0, 50, 100, 200, 400]) {
        await _pump(tester, frame(visible: false));
        await tester.pumpAndSettle();
        await _pump(tester, frame());
        await tester.pump();
        await tester.pump(Duration(milliseconds: ms));
        final t = CupertinoMotion.curve.transform(
          ms / CupertinoMotion.settle.inMilliseconds,
        );
        final glass = tester.widget<BackdropFilter>(
          find.byType(BackdropFilter).first,
        );
        expect(opacity(), moreOrLessEquals(t, epsilon: .001), reason: '$ms');
        expect(
          glass.filter.toString(),
          contains(
            '${ui.ImageFilter.blur(sigmaX: 16 * t, sigmaY: 16 * t)}'
                .split(', un')
                .first,
          ),
          reason: '$ms',
        );
      }
      await tester.pumpAndSettle();
      expect(opacity(), 1);
      // 中途打断：从当前值继续，不跳变。
      await _pump(tester, frame(visible: false));
      await tester.pump(const Duration(milliseconds: 100));
      final before = opacity();
      expect(before, inExclusiveRange(0, 1));
      expect(findTooltip('返回').hitTestable(), findsNothing);
      await _pump(tester, frame());
      expect(opacity(), moreOrLessEquals(before, epsilon: .001));
      await _pump(tester, frame(visible: false));
      await tester.pumpAndSettle();
      expect(findTooltip('返回'), findsNothing);
      expect(find.text('9/20'), findsOneWidget);
    });

    testWidgets('隐藏状态栏后上方安全区变小，正文不移动', (tester) async {
      await _pump(tester, frame(), padding: const EdgeInsets.only(top: 20));
      await _pump(tester, frame(visible: false));
      final body = tester.element(
        find
            .descendant(of: find.byType(Scaffold), matching: find.byType(Focus))
            .first,
      );
      expect(MediaQuery.paddingOf(body).top, 20);
    });

    testWidgets('拖动时只更新起点一侧的数字，跨页有触感，松手才跳转', (tester) async {
      final haptics = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final seeks = <double>[];
      await _pump(tester, frame(onSeek: seeks.add));
      final before = tester.getRect(find.byType(CupertinoTrackSlider));
      final g = await tester.startGesture(before.center);
      await g.moveTo(before.centerRight);
      await tester.pump();
      expect(find.text('9'), findsNothing);
      expect(find.text('20'), findsNWidgets(3), reason: '占位、当前、总数');
      expect(tester.getRect(find.byType(CupertinoTrackSlider)), before);
      expect(seeks, isEmpty);
      expect(haptics, contains('HapticFeedbackType.selectionClick'));
      await g.up();
      expect(seeks, [19]);
    });

    testWidgets('从右往左：起点与终点对调；停用的按钮变淡；读屏读「9 / 20」', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, frame(rtl: true));
      final slider = tester.getRect(find.byType(CupertinoTrackSlider));
      expect(tester.getCenter(find.text('9')).dx, greaterThan(slider.right));
      expect(tester.getCenter(find.text('20').last).dx, lessThan(slider.left));
      final node = find.semantics.byLabel('漫画页码').evaluate().single;
      expect(node.value, '9 / 20');
      expect(
        find.semantics
            .byLabel('上一章')
            .evaluate()
            .single
            .getSemanticsData()
            .flagsCollection
            .isEnabled,
        ui.Tristate.isFalse,
      );
      semantics.dispose();
    });

    testWidgets('只有一页时没有滑块；增强对比度时底色不透明；大字号不溢出', (tester) async {
      await _pump(
        tester,
        frame(value: 0, max: 0),
        textScale: 3,
        highContrast: true,
        size: const Size(320, 568),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(Slider), findsNothing);
      final fill = tester.widget<ColoredBox>(
        find
            .descendant(
              of: find.byType(BackdropFilter).first,
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(fill.color.a, 1);
    });

    for (final scale in [1.3, 2.8, 3.1]) {
      testWidgets('目录：字体 $scale 倍不溢出', (tester) async {
        await _pump(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showCupertinoReaderContents(
                  context,
                  chapters: const [Unit(id: '1', title: '第 1 章')],
                  current: 0,
                ),
                child: const Text('打开'),
              ),
            ),
          ),
          textScale: scale,
        );
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('目录：打开时滚到当前章节附近，标出当前章节', (tester) async {
      Unit? picked;
      await _pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showCupertinoReaderContents(
                context,
                chapters: [
                  for (var i = 1; i <= 2000; i++)
                    Unit(id: '$i', title: '第 $i 章'),
                ],
                current: 999,
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('目录（2000）'), findsOneWidget);
      final current = find.widgetWithText(CupertinoGroupRow, '第 1000 章');
      expect(tester.widget<CupertinoGroupRow>(current).checked, isTrue);
      expect(tester.getSize(current).height, 48);
      await tester.tap(find.text('第 1001 章'));
      await tester.pumpAndSettle();
      expect(picked?.id, '1001');
    });
  });

  group('视频', () {
    Future<FakePlayback> pump(
      WidgetTester tester, {
      Size size = const Size(390, 219),
      EdgeInsets padding = EdgeInsets.zero,
      bool fullscreen = false,
      Duration duration = const Duration(minutes: 24, seconds: 10),
      VoidCallback? onSubtitles,
    }) async {
      final playback = FakePlayback(
        VideoPlaybackState(
          position: const Duration(minutes: 12, seconds: 4),
          duration: duration,
          playing: true,
        ),
      );
      await _pump(
        tester,
        VideoTouchControls(
          playback: playback,
          fullscreen: fullscreen,
          title: '第七个夏天',
          subtitle: '第 2 集',
          onPrevious: () {},
          onNext: () {},
          onToggleFullscreen: () {},
          onBack: () {},
          onSubtitles: onSubtitles,
          actions: [
            CupertinoVideoPill(label: '倍速', text: '1.0×', onPressed: () {}),
          ],
        ),
        size: size,
        padding: padding,
      );
      return playback;
    }

    testWidgets('竖屏：播放键 60、两侧 44、总宽 220；控件条高 34、距边 12、距底 10', (tester) async {
      await pump(tester);
      expect(
        tester.getRect(findTooltip('暂停')),
        Rect.fromCenter(
          center: const Offset(195, 109.5),
          width: 60,
          height: 60,
        ),
      );
      expect(tester.getRect(findTooltip('上一集')).left, 195 - 110);
      expect(tester.getRect(findTooltip('下一集')).right, 195 + 110);
      expect(tester.getSize(findTooltip('下一集')), const Size(44, 44));
      expect(
        tester.getRect(find.byType(CupertinoGlass).last),
        const Rect.fromLTRB(12, 219 - 44, 378, 219 - 10),
      );
      expect(find.text('12:04'), findsOneWidget);
      expect(find.text('-12:06'), findsOneWidget);
      expect(tester.getSize(find.byType(CupertinoTrackSlider)).height, 44);
      expect(findTooltip('全屏'), findsOneWidget);
    });

    testWidgets('手机横屏、不全屏：画面与剧集左右排列，不溢出', (tester) async {
      await _pump(
        tester,
        VideoPlayerLayout(
          fullscreen: false,
          onExitFullscreen: () {},
          appBar: AppBar(title: const Text('第七个夏天')),
          player: const Placeholder(key: ValueKey('player')),
          panel: const Placeholder(key: ValueKey('panel')),
        ),
        size: const Size(844, 390),
      );
      expect(tester.takeException(), isNull);
      final panel = tester.getRect(find.byKey(const ValueKey('panel')));
      expect((panel.left, panel.width), (844 - 320, 320));
      expect(
        tester.getRect(find.byKey(const ValueKey('player'))).right,
        panel.left,
      );
    });

    testWidgets('左右布局：剧集让出右侧的刘海，宽度不变', (tester) async {
      await _pump(
        tester,
        VideoPlayerLayout(
          fullscreen: false,
          onExitFullscreen: () {},
          appBar: AppBar(title: const Text('第七个夏天')),
          player: const Placeholder(key: ValueKey('player')),
          panel: const Placeholder(key: ValueKey('panel')),
        ),
        size: const Size(844, 390),
        padding: const EdgeInsets.fromLTRB(59, 0, 59, 21),
      );
      final panel = tester.getRect(find.byKey(const ValueKey('panel')));
      expect((panel.right, panel.width), (844 - 59, 320));
    });

    testWidgets('左右布局、不全屏时，控件条让出刘海与底部横条', (tester) async {
      await pump(
        tester,
        size: const Size(612, 334),
        padding: const EdgeInsets.only(left: 59, bottom: 21),
      );
      expect(
        tester.getRect(find.byType(CupertinoGlass).last),
        const Rect.fromLTRB(59, 334 - 21 - 34, 600, 334 - 21),
      );
    });

    testWidgets('横屏全屏：左右 60、顶部 20、控件条距底 24；没有字幕时不显示按钮', (tester) async {
      var subtitles = 0;
      await pump(
        tester,
        size: const Size(844, 390),
        padding: const EdgeInsets.fromLTRB(59, 0, 59, 21),
        fullscreen: true,
        onSubtitles: () => subtitles++,
      );
      expect(
        tester.getRect(findTooltip('退出全屏')),
        const Rect.fromLTWH(60, 20, 44, 44),
      );
      expect(tester.getRect(findTooltip('倍速，1.0×')).right, 784);
      expect(tester.getSize(findTooltip('暂停')), const Size(64, 64));
      expect(tester.getRect(findTooltip('上一集')).left, 422 - 130);
      final bar = tester.getRect(
        find
            .descendant(
              of: find.byType(CupertinoVideoControls),
              matching: find.byType(CupertinoGlass),
            )
            .last,
      );
      expect(bar, const Rect.fromLTRB(60, 390 - 58, 784, 390 - 24));
      expect(findTooltip('全屏'), findsNothing);
      await tester.tap(findTooltip('字幕'));
      expect(subtitles, 1);

      await pump(tester, size: const Size(844, 390), fullscreen: true);
      expect(findTooltip('字幕'), findsNothing);
    });

    testWidgets('拖进度条松手才定位；直播不能拖，也没有剩余时间', (tester) async {
      final playback = await pump(tester);
      final slider = tester.getRect(find.byType(CupertinoTrackSlider));
      final g = await tester.startGesture(slider.center);
      await g.moveTo(slider.centerLeft);
      await tester.pump(const Duration(seconds: 4));
      expect(playback.seeks, isEmpty);
      expect(find.text('0:00'), findsOneWidget);
      expect(findTooltip('全屏').hitTestable(), findsOneWidget);
      await g.up();
      expect(playback.seeks, [Duration.zero]);

      final live = await pump(tester, duration: Duration.zero);
      await tester.tapAt(slider.centerLeft);
      await tester.pumpAndSettle();
      expect(live.seeks, isEmpty);
      expect(find.textContaining('-'), findsNothing);
    });

    testWidgets('剧集：390 宽 4 列、高 44、间距 8；宽处列数增加；大字号减少列数', (tester) async {
      Future<void> panel(double width, [double scale = 1]) => _pump(
        tester,
        Scaffold(
          body: VideoEpisodePanel(
            playlist: VideoPlaylist(
              Detail(
                id: 'x',
                title: 't',
                units: [
                  for (var i = 1; i < 25; i++) Unit(id: '$i', title: '$i 集'),
                ],
              ),
            ),
            current: (line: 0, index: 1),
            readUnitIds: const {},
            onOpen: (_) {},
            onSwitchLine: (_) {},
          ),
        ),
        size: Size(width, 800),
        textScale: scale,
      );
      Rect cell(int i) =>
          tester.getRect(find.widgetWithText(CupertinoEpisodeCell, '$i 集'));
      int columns() =>
          [for (var i = 1; i < 13; i++) cell(i)]
              .where((r) => r.top == cell(1).top)
              .length;
      await panel(390);
      expect(columns(), 4);
      expect(cell(1).size, const Size(83.5, 44));
      expect(cell(2).left - cell(1).right, 8);
      expect(cell(5).top - cell(1).bottom, 8);
      await panel(820);
      expect(columns(), greaterThan(4));
      await panel(390, 3);
      expect(columns(), 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('出错：需要验证时多一个「打开验证页」；播放器报错显示原因', (tester) async {
      var retries = 0;
      await _pump(
        tester,
        VideoPlayerError(
          message: '片源返回 403',
          sourceId: 's',
          onRetry: () => retries++,
        ),
        size: const Size(390, 219),
      );
      expect(find.text('无法播放'), findsOneWidget);
      expect(find.text('片源返回 403'), findsOneWidget);
      await tester.tap(findTooltip('重试'));
      expect(retries, 1);
      await _pump(
        tester,
        VideoPlayerError(
          error: const SourceException(SourceErrorCode.challenge),
          sourceId: 's',
          onRetry: () {},
        ),
        size: const Size(390, 219),
      );
      expect(findTooltip('打开验证页'), findsOneWidget);
      expect(findTooltip('重试'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('倍速从表单里选：标出当前项，选中后带回', (tester) async {
      double? picked;
      await _pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showVideoChoices<double>(
                context,
                title: '倍速',
                items: [
                  for (final rate in [1.0, 1.5])
                    AppMenuItem(
                      value: rate,
                      label: '$rate×',
                      selected: rate == 1,
                    ),
                ],
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      await tester.tap(find.text('1.5×'));
      await tester.pumpAndSettle();
      expect(picked, 1.5);
    });
  });
}
