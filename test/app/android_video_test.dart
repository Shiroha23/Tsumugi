// 安卓播放页（docs/design/android.md §5.9，画板 A1-21、A2-15、A2-17）。
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/player/material_video_controls.dart';
import 'package:tsumugi/features/video/player/video_episode_panel.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_player_layout.dart';
import 'package:tsumugi/features/video/player/video_playlist.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/app_page.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/source.dart';

import '../features/video/video_touch_controls_test.dart' show FakePlayback;
import '../tooltip_finder.dart';
import 'android_test_host.dart';

const _boundary = ValueKey('boundary');

void main() {
  Future<(FakePlayback, List<String>)> pump(
    WidgetTester tester, {
    Size size = const Size(390, 219),
    bool fullscreen = false,
    bool loading = false,
    bool buffering = false,
    bool playing = true,
    bool reduceMotion = false,
    double textScale = 1,
    bool screenReader = false,
    VoidCallback? onPrevious,
    Duration duration = const Duration(minutes: 24, seconds: 10),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final playback = FakePlayback(
      VideoPlaybackState(
        position: const Duration(minutes: 12, seconds: 5),
        duration: duration,
        playing: playing,
        buffering: buffering,
      ),
    );
    final events = <String>[];
    await tester.pumpWidget(
      RepaintBoundary(
        key: _boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: androidTheme(Brightness.light),
          darkTheme: androidTheme(Brightness.dark),
          themeMode: ThemeMode.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduceMotion,
              accessibleNavigation: screenReader,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: ColoredBox(
            color: const Color(0xFF2B3A55),
            child: VideoTouchControls(
              key: UniqueKey(),
              playback: playback,
              loading: loading,
              fullscreen: fullscreen,
              title: '第七个夏天',
              subtitle: '第 2 集',
              onPrevious: onPrevious,
              onNext: () => events.add('next'),
              onToggleFullscreen: () => events.add('fullscreen'),
              onBack: () => events.add('back'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return (playback, events);
  }

  double scrimOpacity(WidgetTester tester) => tester
      .widget<Opacity>(
        find
            .ancestor(
              of: find.byWidgetPredicate(
                (w) => w is ColoredBox && w.color == const Color(0x59000000),
              ),
              matching: find.byType(Opacity),
            )
            .first,
      )
      .opacity;

  Future<void> tapArea(WidgetTester tester) async {
    await tester.tapAt(const Offset(40, 40));
    await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 1));
  }

  testWidgets('竖屏：按钮、进度条与时间的位置照画板', (tester) async {
    await pump(tester, onPrevious: () {});
    final play = tester.getRect(find.byType(AppVideoPlayButton));
    expect(play.size, const Size.square(64));
    expect(play.center.dx, 195);
    expect(play.center.dy, closeTo(219 / 2 - 6.4, 0.01));
    // 图标 28，边缘离按钮 24。
    final previous = tester.getRect(find.byIcon(Icons.skip_previous));
    final next = tester.getRect(find.byIcon(Icons.skip_next));
    expect(previous.size, const Size.square(28));
    expect(play.left - previous.right, 24);
    expect(next.left - play.right, 24);
    // 进度条：左右 12，手柄中心离底 8 + 22 + 10。
    final slider = tester.getRect(find.byType(AppSlider));
    expect(slider.left, 12);
    expect(slider.right, 378);
    expect(slider.center.dy, 219 - 40);
    expect(
      tester.getCenter(find.text('12:05 / 24:10')).dy,
      closeTo(219 - 19, 0.5),
    );
    expect(tester.getTopLeft(find.text('12:05 / 24:10')).dx, 12);
    final full = tester.getRect(find.byIcon(Icons.fullscreen));
    expect(full.size, const Size.square(22));
    expect(full.right, 378);
    expect(full.bottom, 219 - 8);
    // 强调色固定为深色方案的 primary。
    final theme = SliderTheme.of(tester.element(find.byType(Slider)));
    expect(theme.trackHeight, 6);
    expect(theme.trackGap, 4);
    expect(
      Theme.of(tester.element(find.byType(AppSlider))).colorScheme.primary,
      androidTheme(Brightness.dark).colorScheme.primary,
    );
    await shot(tester, find.byKey(_boundary), 'video-portrait');
  });

  testWidgets('竖屏时画面不在屏幕底部，控件不让出手势条；左右布局与全屏时让出', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.reset);
    final playback = FakePlayback(
      const VideoPlaybackState(duration: Duration(minutes: 1)),
    );
    for (final (size, fullscreen, inset) in const [
      (Size(390, 844), false, 0.0),
      (Size(1280, 800), false, 24.0),
      (Size(844, 390), true, 24.0),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          theme: androidTheme(Brightness.light),
          home: VideoPlayerLayout(
            fullscreen: fullscreen,
            appBar: AppBar(),
            onExitFullscreen: () {},
            panel: const SizedBox.expand(),
            player: VideoTouchControls(
              playback: playback,
              loading: false,
              fullscreen: fullscreen,
              onToggleFullscreen: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final area = tester.getRect(find.byType(VideoTouchControls));
      final trackBottom = fullscreen ? 16 + 22 + 4 + 10 : 8 + 22 + 10;
      expect(
        area.bottom - tester.getCenter(find.byType(AppSlider)).dy,
        trackBottom + inset,
        reason: '$size',
      );
    }
  });

  testWidgets('手机横屏、不全屏：画面与选集左右排列，选集让出右侧系统栏', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 32, right: 48);
    addTearDown(tester.view.reset);
    final playback = FakePlayback(
      const VideoPlaybackState(
        position: Duration(minutes: 12, seconds: 5),
        duration: Duration(minutes: 24, seconds: 10),
      ),
    );
    for (final (size, stacked) in const [
      (Size(844, 390), false),
      (Size(915, 412), false),
      // 剩余高度正好够与差一点的情况（顶栏 64）。
      (Size(640, 64 + 360 + 144), true),
      (Size(640, 64 + 360 + 143), false),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: androidTheme(Brightness.light),
          home: RepaintBoundary(
            key: _boundary,
            child: VideoPlayerLayout(
              fullscreen: false,
              appBar: AppBar(
                toolbarHeight: 64,
                title: const AppPageTitle('第七个夏天', '第 2 集'),
              ),
              onExitFullscreen: () {},
              player: ColoredBox(
                color: const Color(0xFF2B3A55),
                child: VideoTouchControls(
                  playback: playback,
                  loading: false,
                  fullscreen: false,
                  onPrevious: () {},
                  onNext: () {},
                  onToggleFullscreen: () {},
                ),
              ),
              panel: VideoEpisodePanel(
                playlist: VideoPlaylist(
                  Detail(
                    id: 'd',
                    title: '第七个夏天',
                    units: [
                      for (var i = 1; i <= 24; i++)
                        Unit(id: 'e$i', title: '第 $i 集'),
                    ],
                  ),
                ),
                current: (line: 0, index: 1),
                readUnitIds: const {'e1'},
                onOpen: (_) {},
                onSwitchLine: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size');
      final player = tester.getRect(find.byType(VideoTouchControls));
      final panel = tester.getRect(find.byType(VideoEpisodePanel));
      if (stacked) {
        expect(panel.top, player.bottom, reason: '$size');
        expect(panel.height, 144);
      } else {
        expect(panel.left, player.right, reason: '$size');
        expect((panel.right, panel.width), (size.width - 48, 320));
        // 进度条让出左侧的刘海。
        expect(tester.getRect(find.byType(AppSlider)).left, 32 + 12);
      }
      if (size.width == 844) {
        await shot(tester, find.byKey(_boundary), 'video-landscape-split');
      }
    }
  });

  testWidgets('横屏全屏：顶栏 64，暂停 72 在正中，进度条左右 24', (tester) async {
    final (_, events) = await pump(
      tester,
      size: const Size(844, 390),
      fullscreen: true,
      onPrevious: () {},
    );
    expect(
      tester.getSize(find.byType(MaterialVideoTopBar)),
      const Size(844, 64),
    );
    expect(find.text('第 2 集'), findsOneWidget);
    final play = tester.getRect(find.byType(AppVideoPlayButton));
    expect(play.size, const Size.square(72));
    expect(play.center, const Offset(422, 195));
    final previous = tester.getRect(find.byIcon(Icons.skip_previous));
    expect(previous.size, const Size.square(32));
    expect(play.left - previous.right, 48);
    final slider = tester.getRect(find.byType(AppSlider));
    expect(slider.left, 24);
    expect(slider.right, 820);
    expect(slider.center.dy, 390 - 16 - 22 - 4 - 10);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.tap(find.byIcon(Icons.fullscreen_exit));
    expect(events, ['back', 'fullscreen']);
    await shot(tester, find.byKey(_boundary), 'video-landscape');
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('显示与隐藏逐帧符合 Default Effects；隐藏后按钮不可点、读屏读不到', (tester) async {
    final handle = tester.ensureSemantics();
    final (playback, _) = await pump(tester);
    expect(scrimOpacity(tester), 1);
    await tester.tapAt(const Offset(40, 40));
    await tester.pump(kDoubleTapTimeout);
    await tester.pump();
    await tester.pump();
    for (var ms = 0; ms <= 160; ms += 16) {
      expect(
        scrimOpacity(tester),
        closeTo(springAt(Springs.expressiveDefaultEffects, 1, 0, ms), 0.02),
        reason: '$ms ms',
      );
      await shot(tester, find.byKey(_boundary), 'video-fade-$ms');
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(scrimOpacity(tester), 0);
    expect(find.semantics.byLabel('暂停'), findsNothing);
    await tester.tapAt(tester.getCenter(find.byType(AppVideoPlayButton)));
    await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 1));
    expect(playback.calls, isEmpty, reason: '第一下只叫出控件');
    await tester.pumpAndSettle(const Duration(milliseconds: 16));
    expect(find.semantics.byLabel('暂停'), findsOne);
    handle.dispose();
  });

  testWidgets('播放中 3 秒后自动隐藏；减弱动态效果时直接切换', (tester) async {
    await pump(tester, reduceMotion: true);
    await tester.pump(const Duration(milliseconds: 2900));
    expect(scrimOpacity(tester), 1);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(scrimOpacity(tester), 0);
    await tapArea(tester);
    await tester.pump();
    expect(scrimOpacity(tester), 1);
  });

  testWidgets('开着读屏时不自动隐藏', (tester) async {
    await pump(tester, screenReader: true);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(scrimOpacity(tester), 1);
  });

  testWidgets('拖动进度条时显示拖到的时间，松手才跳转；拖动期间不自动隐藏', (tester) async {
    final (playback, _) = await pump(tester);
    final slider = tester.getRect(find.byType(AppSlider));
    final gesture = await tester.startGesture(slider.center);
    await gesture.moveTo(Offset(slider.right, slider.center.dy));
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('24:10 / 24:10'), findsOneWidget);
    expect(playback.seeks, isEmpty);
    expect(scrimOpacity(tester), 1);
    await gesture.up();
    await tester.pump();
    expect(playback.seeks, [const Duration(minutes: 24, seconds: 10)]);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('上一集不可用时禁用；缓冲时加载指示器在暂停按钮里', (tester) async {
    final (playback, events) = await pump(tester, buffering: true);
    expect(
      find.descendant(
        of: find.byType(AppVideoPlayButton),
        matching: find.byType(AppProgressRing),
      ),
      findsOneWidget,
    );
    expect(find.byType(AppProgressRing), findsOneWidget);
    await tester.tap(find.byIcon(Icons.skip_previous));
    await tester.tap(find.byIcon(Icons.skip_next));
    await tester.tap(find.byType(AppVideoPlayButton));
    expect(events, ['next']);
    expect(playback.calls, ['pause']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('加载中只有全屏顶栏；没有时长的流只显示当前时间', (tester) async {
    await pump(tester, loading: true, fullscreen: true);
    expect(find.byType(AppVideoPlayButton), findsNothing);
    expect(findTooltip('退出全屏'), findsOneWidget);
    await pump(tester, duration: Duration.zero, playing: false);
    expect(find.text('12:05'), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('字体 $scale 倍：触控区与标签', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, playing: false, onPrevious: () {}, textScale: scale);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  }

  group('选集', () {
    // 测试字体每个字都是方的，标题里不加空格才和真实字体差不多宽。
    VideoPlaylist playlist(int lines, {int episodes = 12, String? title}) =>
        VideoPlaylist(
          Detail(
            id: 'x',
            title: '第七个夏天',
            groups: [
              for (var l = 1; l <= lines; l++)
                UnitGroup(
                  name: '线路 $l',
                  units: [
                    for (var i = 1; i <= episodes; i++)
                      Unit(id: '$l-$i', title: title ?? '第$i集'),
                  ],
                ),
            ],
          ),
        );

    Future<(List<EpisodeLocation>, List<int>)> pumpPanel(
      WidgetTester tester,
      VideoPlaylist playlist, {
      double width = 390,
      double textScale = 1,
      Brightness brightness = Brightness.light,
    }) async {
      tester.view.physicalSize = Size(width, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final opened = <EpisodeLocation>[];
      final lines = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: androidTheme(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: VideoEpisodePanel(
              playlist: playlist,
              current: (line: 0, index: 1),
              readUnitIds: const {'1-1'},
              onOpen: opened.add,
              onSwitchLine: lines.add,
            ),
          ),
        ),
      );
      return (opened, lines);
    }

    Rect surface(WidgetTester tester, String title) => tester.getRect(
      find
          .ancestor(of: find.text(title), matching: find.byType(Material))
          .first,
    );

    testWidgets('4 列、高 44、间距 8；当前集用 primary', (tester) async {
      final (opened, lines) = await pumpPanel(tester, playlist(2));
      final first = surface(tester, '第1集');
      final second = surface(tester, '第2集');
      final fifth = surface(tester, '第5集');
      expect(first.left, 16);
      expect(first.size, const Size((358 - 24) / 4, 44));
      expect(second.left - first.right, 8);
      expect(fifth.top - first.bottom, 8);
      expect(fifth.left, first.left);
      final group = tester.getRect(find.byType(AppSegmented<int>));
      expect(first.top - group.bottom, 12 - 4, reason: '按钮组的触控区下方多出 4');
      final scheme = schemeOf(tester);
      Color? color(String title) => tester
          .widget<Material>(
            find
                .ancestor(of: find.text(title), matching: find.byType(Material))
                .first,
          )
          .color;
      expect(color('第2集'), scheme.primary);
      expect(color('第3集'), scheme.surfaceContainerHigh);

      await tester.tap(find.text('第2集'));
      await tester.tap(find.text('第3集'));
      await tester.tap(find.text('线路 1'));
      await tester.tap(find.text('线路 2'));
      await tester.pumpAndSettle();
      expect(opened, [(line: 0, index: 2)]);
      expect(lines, [1]);
    });

    testWidgets('读屏：已看与正在播放；触控区 48', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPanel(tester, playlist(1));
      expect(find.byType(AppSegmented<int>), findsNothing);
      expect(find.bySemanticsLabel('第1集，已看'), findsOneWidget);
      expect(find.bySemanticsLabel('第2集，正在播放'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('多于 3 条线路用芯片；长标题减少列数，最少 2 列', (tester) async {
      await pumpPanel(tester, playlist(5));
      expect(find.byType(AppChoiceChip), findsNWidgets(5));
      await pumpPanel(tester, playlist(1, title: '第 12 集 很长很长很长很长的标题'));
      final cells = find.byType(AppEpisodeCell);
      expect(tester.getSize(cells.first).width, (358 - 8) / 2);
    });

    testWidgets('字体 200% 与平板宽度不溢出', (tester) async {
      await pumpPanel(tester, playlist(2), textScale: 2);
      expect(tester.takeException(), isNull);
      await pumpPanel(tester, playlist(2), width: 800);
      expect(tester.takeException(), isNull);
    });
  });

  group('出错', () {
    Future<List<String>> pumpError(WidgetTester tester, Widget error) async {
      tester.view.physicalSize = const Size(390, 219);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: RepaintBoundary(
            key: _boundary,
            child: MaterialApp(
              theme: androidTheme(Brightness.light),
              home: Scaffold(body: error),
            ),
          ),
        ),
      );
      return [];
    }

    testWidgets('说明与重试；按钮用浮层强调色', (tester) async {
      var retries = 0;
      await pumpError(
        tester,
        VideoPlayerError(
          message: '视频地址返回 403',
          sourceId: 'com.example.video',
          onRetry: () => retries++,
        ),
      );
      expect(find.text('播放出错'), findsOneWidget);
      expect(find.text('打开验证页'), findsNothing);
      await tester.tap(find.text('重试'));
      expect(retries, 1);
      expect(
        Theme.of(tester.element(find.text('重试'))).colorScheme.brightness,
        Brightness.dark,
      );
    });

    testWidgets('需要验证时有「打开验证页」', (tester) async {
      await pumpError(
        tester,
        VideoPlayerError(
          error: const SourceException(SourceErrorCode.challenge),
          sourceId: 'com.example.video',
          onRetry: () {},
        ),
      );
      expect(find.text('打开验证页'), findsOneWidget);
      expect(find.text('站点要求人机验证，请打开验证页手动完成后重试。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('播放器报错：没有播放过时整块说明，已在播放或恢复后保留画面', (tester) async {
    final playback = FakePlayback(const VideoPlaybackState());
    Future<void> pumpCover(String? message) => tester.pumpWidget(
      ProviderScope(
        child: androidHost(
          SizedBox(
            height: 219,
            child: PlayerErrorCover(
              playback: playback,
              message: message,
              sourceId: 'com.example.video',
              onRetry: () {},
              child: const Text('画面'),
            ),
          ),
        ),
      ),
    );
    await pumpCover(null);
    expect(find.text('画面'), findsOneWidget);
    await pumpCover('打开失败');
    expect(find.text('播放出错'), findsOneWidget);
    // 没有时长的直播恢复播放。
    playback.value = playback.value.copyWith(
      position: const Duration(seconds: 1),
    );
    await tester.pump();
    expect(find.text('播放出错'), findsNothing);
    expect(find.text('画面'), findsOneWidget);
  });

  testWidgets('倍速面板：标出当前项，选中后带回', (tester) async {
    double? picked;
    await tester.pumpWidget(
      androidHost(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showVideoChoices<double>(
              context,
              title: '倍速',
              items: const [
                AppMenuItem(value: 1, label: '1.0×', selected: true),
                AppMenuItem(value: 1.5, label: '1.5×'),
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
}
