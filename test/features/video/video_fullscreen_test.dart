import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/player/fluent_video_controls.dart';
import 'package:tsumugi/features/video/player/video_menu.dart';
import 'package:tsumugi/features/video/player/video_episode_panel.dart';
import 'package:tsumugi/features/video/player/video_fullscreen.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_player_layout.dart';
import 'package:tsumugi/features/video/player/video_playlist.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import 'video_touch_controls_test.dart' show FakePlayback;

class FakeSystemUi implements VideoSystemUi {
  final calls = <Object>[];

  @override
  Future<void> setSystemUiMode(SystemUiMode mode) async => calls.add(mode);

  @override
  Future<void> setOrientations(List<DeviceOrientation> orientations) async =>
      calls.add(orientations);

  /// 正在等手机竖起来时不为 null。
  VoidCallback? upright;

  @override
  VoidCallback watchUpright(VoidCallback onUpright) {
    upright = onUpright;
    return () => upright = null;
  }
}

/// 播放页的替身：用 [VideoPlayerLayout] 与 [VideoFullscreenController]，播放器是一个计数器（检查状态是否保留）。
class _Page extends StatefulWidget {
  const _Page({required this.controller});

  final VideoFullscreenController controller;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  final _playerKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    widget.controller.restore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => VideoPlayerLayout(
    fullscreen: widget.controller.isFullscreen,
    onExitFullscreen: () => widget.controller.exit(phone: true),
    appBar: AppBar(title: const Text('标题栏')),
    player: KeyedSubtree(key: _playerKey, child: const _Counter()),
    panel: const Text('选集面板'),
  );
}

VideoWideContent _wide(Widget Function({Widget? info}) panel) {
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  return (
    info: const SizedBox(height: 200),
    episodes: panel(),
    stacked: (player) => panel(info: player),
    controller: scroll,
  );
}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _n = 0;

  @override
  Widget build(BuildContext context) =>
      TextButton(onPressed: () => setState(() => _n++), child: Text('播放器 $_n'));
}

void main() {
  group('VideoFullscreenController', () {
    test('横向视频横屏全屏，竖向视频竖屏全屏，尺寸未知按横屏', () async {
      for (final (aspect, orientations) in [
        (16 / 9, landscapeOrientations),
        (1.0, landscapeOrientations),
        (null, landscapeOrientations),
        (9 / 16, portraitOrientations),
      ]) {
        final ui = FakeSystemUi();
        final c = VideoFullscreenController(systemUi: ui);
        await c.enter(aspectRatio: aspect);
        expect(c.isFullscreen, isTrue);
        expect(c.landscape, orientations == landscapeOrientations);
        expect(ui.calls, [SystemUiMode.immersiveSticky, orientations]);
      }
    });

    test('退出：恢复系统栏；手机锁回竖屏，平板不限制', () async {
      final ui = FakeSystemUi();
      final c = VideoFullscreenController(systemUi: ui);
      await c.enter(aspectRatio: 16 / 9);
      ui.calls.clear();
      await c.exit(phone: true);
      expect(c.isFullscreen, isFalse);
      expect(c.landscape, isNull);
      expect(ui.calls, [SystemUiMode.edgeToEdge, portraitOrientations]);

      await c.enter();
      ui.calls.clear();
      await c.exit(phone: false);
      expect(ui.calls, [SystemUiMode.edgeToEdge, <DeviceOrientation>[]]);
    });

    test('手机退出后竖起来一次就解除竖屏锁定', () async {
      final ui = FakeSystemUi();
      final c = VideoFullscreenController(systemUi: ui);
      await c.enterByRotation();
      expect(ui.upright, isNull);
      await c.exit(phone: true);
      expect(ui.calls.last, portraitOrientations);
      ui.calls.clear();
      ui.upright!();
      expect(ui.calls, [<DeviceOrientation>[]]);
    });

    test('又进全屏、离开页面时不再等手机竖起来；平板不等', () async {
      final ui = FakeSystemUi();
      final c = VideoFullscreenController(systemUi: ui);
      await c.enter();
      await c.exit(phone: true);
      expect(ui.upright, isNotNull);
      await c.enter();
      expect(ui.upright, isNull);

      // 退出还没完成就又进了全屏。
      final exiting = c.exit(phone: true);
      await c.enter();
      await exiting;
      expect(ui.upright, isNull);

      await c.exit(phone: true);
      expect(ui.upright, isNotNull);
      await c.restore();
      expect(ui.upright, isNull);

      await c.enter();
      await c.exit(phone: false);
      expect(ui.upright, isNull);
    });

    testWidgets('原生通道：只在锁定期间且应用在前台时读传感器', (tester) async {
      const channel = MethodChannel('io.github.tsumugi/posture');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> upright() => messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('upright')),
        (_) {},
      );

      var count = 0;
      const ui = PlatformVideoSystemUi();
      ui.watchUpright(() => count++);
      expect(calls, ['start']);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      expect(calls, ['start', 'stop', 'start']);
      await upright();
      await upright();
      expect(count, 1);
      expect(calls, ['start', 'stop', 'start', 'stop']);

      // 旧的取消不影响新的。
      final first = ui.watchUpright(() => count += 10);
      final second = ui.watchUpright(() => count += 100);
      first();
      await upright();
      expect(count, 101);
      calls.clear();
      second();
      expect(calls, isEmpty);
    });

    test('转动手机进入：不锁定方向，退出时也不锁定', () async {
      final ui = FakeSystemUi();
      final c = VideoFullscreenController(systemUi: ui);
      await c.enterByRotation();
      expect(c.isFullscreen, isTrue);
      expect(c.byRotation, isTrue);
      expect(ui.calls, [SystemUiMode.immersiveSticky]);
      await c.exit(phone: false);
      expect(c.byRotation, isFalse);

      await c.enter();
      expect(c.byRotation, isFalse);
    });

    test('重复进入 / 退出无副作用', () async {
      final ui = FakeSystemUi();
      final c = VideoFullscreenController(systemUi: ui);
      await c.exit(phone: true);
      expect(ui.calls, isEmpty);
      await c.enter();
      await c.enter(aspectRatio: 9 / 16);
      expect(c.landscape, isTrue);
      expect(ui.calls, hasLength(2));
    });

    test('restore：进入过全屏才恢复系统栏与方向', () async {
      final ui = FakeSystemUi();
      final c = VideoFullscreenController(systemUi: ui);
      await c.restore();
      expect(ui.calls, isEmpty);

      await c.enter();
      ui.calls.clear();
      await c.restore();
      expect(c.isFullscreen, isFalse);
      expect(ui.calls, [SystemUiMode.edgeToEdge, <DeviceOrientation>[]]);
    });

    test('isTouchVideoPlatform', () {
      expect(isTouchVideoPlatform(TargetPlatform.android), isTrue);
      expect(isTouchVideoPlatform(TargetPlatform.iOS), isTrue);
      expect(isTouchVideoPlatform(TargetPlatform.windows), isFalse);
    });
  });

  group('VideoPlayerLayout', () {
    const playerKey = ValueKey('fluent-player');

    Future<void> pumpFluentLayout(
      WidgetTester tester,
      Size size, {
      Widget player = const SizedBox.expand(key: playerKey),
      PreferredSizeWidget appBar = const PreferredSize(
        preferredSize: Size.zero,
        child: SizedBox.shrink(),
      ),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [f.FluentLocalizations.delegate],
          home: AppPlatformStyleScope(
            style: AppPlatformStyle.fluent,
            child: f.FluentTheme(
              data: f.FluentThemeData(),
              child: VideoPlayerLayout(
                fullscreen: false,
                // 测试尺寸对应 Windows 自绘标题栏下方的内容区。
                appBar: appBar,
                player: player,
                wide: _wide(
                  ({info}) => VideoEpisodePanel(
                    info: info,
                    playlist: VideoPlaylist(
                      const Detail(
                        id: 'video',
                        title: '作品',
                        groups: [
                          UnitGroup(
                            name: '线路 1',
                            units: [Unit(id: 'episode', title: '第 1 集')],
                          ),
                        ],
                      ),
                    ),
                    current: (line: 0, index: 0),
                    readUnitIds: const {},
                    onOpen: (_) {},
                    onSwitchLine: (_) {},
                  ),
                ),
                onExitFullscreen: () {},
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('全屏时隐藏标题栏与面板并保留播放器状态；返回键先退出全屏再离开页面', (tester) async {
      final ui = FakeSystemUi();
      final controller = VideoFullscreenController(systemUi: ui);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _Page(controller: controller),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('标题栏'), findsOneWidget);
      expect(find.text('选集面板'), findsOneWidget);

      await tester.tap(find.text('播放器 0'));
      await tester.pump();
      expect(find.text('播放器 1'), findsOneWidget);

      await controller.enter(aspectRatio: 16 / 9);
      await tester.pump();
      expect(find.text('标题栏'), findsNothing);
      expect(find.text('选集面板'), findsNothing);
      expect(find.text('播放器 1'), findsOneWidget); // 状态保留

      // 返回键：只退出全屏。
      ui.calls.clear();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(controller.isFullscreen, isFalse);
      expect(find.text('标题栏'), findsOneWidget);
      expect(find.text('播放器 1'), findsOneWidget);
      expect(ui.calls, [SystemUiMode.edgeToEdge, portraitOrientations]);

      // 再按：离开页面，恢复方向限制。
      ui.calls.clear();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('打开'), findsOneWidget);
      expect(ui.calls, [SystemUiMode.edgeToEdge, <DeviceOrientation>[]]);
    });

    testWidgets('Fluent 宽 900 时右侧面板宽 300', (tester) async {
      await pumpFluentLayout(tester, const Size(900, 800));
      final player = tester.getRect(find.byKey(playerKey));
      final panel = tester.getRect(find.byType(VideoEpisodePanel));

      expect(panel.left, player.right + videoFluentMargin);
      expect(panel.top, player.top);
      expect(panel.width, 300);
    });

    testWidgets('Fluent 600×300 和 600×800 的播放进度条完整显示', (tester) async {
      final playback = FakePlayback(
        const VideoPlaybackState(
          position: Duration(minutes: 12, seconds: 4),
          duration: Duration(minutes: 24, seconds: 10),
        ),
      );
      addTearDown(playback.dispose);
      final controls = FluentVideoControls(
        playback: playback,
        fullscreen: false,
        onPlayPause: () {},
        onFullscreen: () {},
        onVolume: (_) {},
        volume: 70,
        volumeChanges: const Stream.empty(),
        onPrevious: () {},
        onNext: () {},
        menus: [
          for (final (label, text) in [('清晰度', '1080P'), ('倍速', '1.0×')])
            VideoMenu(
              label: label,
              text: text,
              items: [AppMenuItem(value: () {}, label: text)],
            ),
        ],
      );

      for (final size in [const Size(600, 300), const Size(600, 800)]) {
        await pumpFluentLayout(
          tester,
          size,
          player: controls,
          appBar: AppBar(title: const Text('标题栏')),
        );
        expect(tester.takeException(), isNull, reason: '$size');
        final playerFinder = find.byType(FluentVideoControls);
        final seekBarFinder = find.descendant(
          of: playerFinder,
          matching: find.byType(f.Slider),
        );
        expect(seekBarFinder.hitTestable(), findsOneWidget, reason: '$size');
        final player = tester.getRect(playerFinder);
        final seekBar = tester.getRect(seekBarFinder);
        expect(player.expandToInclude(seekBar), player, reason: '$size');
      }
    });
  });

  group('VideoBackgroundPause', () {
    testWidgets('切到后台时暂停一次，回到前台不自动播放；inactive 不算', (tester) async {
      var paused = 0;
      var enabled = true;
      final b = VideoBackgroundPause(
        enabled: () => enabled,
        onBackground: () => paused++,
      )..attach();
      addTearDown(b.detach);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(paused, 0);
      expect(b.inBackground, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(paused, 1);
      expect(b.inBackground, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(b.inBackground, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(b.inBackground, isFalse);
      expect(paused, 1);

      enabled = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(paused, 1);
      expect(b.inBackground, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
  });
}
