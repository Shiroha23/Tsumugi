// Windows 画中画小窗（docs/design/windows.md §5.9）：真实窗口、真实播放器，用真实鼠标拖动、调整大小与点击。
//
//   flutter test integration_test/video_pip_test.dart -d windows --dart-define=SHOT_DIR=C:/Temp/tsumugi
//
// 会在屏幕上打开窗口并移动鼠标，运行时不要动鼠标。只用 mock 服务器与内存数据库。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/features/video/player/fluent_pip_controls.dart';
import 'package:tsumugi/features/video/player/fluent_video_controls.dart';
import 'package:tsumugi/features/video/player/video_player_page.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/ui/window_fullscreen.dart';
import 'package:tsumugi/shared/video/media_proxy_providers.dart';
import 'package:tsumugi/shared/video/player_options.dart';
import 'package:tsumugi/shared/video/subtitle_providers.dart';
import 'package:tsumugi/sources/network_error_mapping.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/session/source_sessions.dart';

import '../test/core/storage/test_database.dart';
import '../test/sources/runtime/runtime_support.dart';
import 'test_mock.dart';

const _shotDir = String.fromEnvironment('SHOT_DIR');

typedef _Window = ({Rect window, Rect client, bool zoomed, bool topmost});

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // 真实鼠标的事件要传给应用，画面照常刷新。
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  binding.shouldPropagateDevicePointerEvents = true;
  MediaKit.ensureInitialized();

  testWidgets('小窗：进入、拖动、调整大小、回到原窗口', skip: !Platform.isWindows, (tester) async {
    Future<_Window> tool(String action, [List<num> at = const []]) async {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        'integration_test/window_tool.ps1',
        '-ProcessId',
        '$pid',
        '-Do',
        action,
        for (final (i, v) in at.indexed) ...[
          ['-X', '-Y', '-X2', '-Y2'][i],
          '${v.round()}',
        ],
      ]);
      if (result.exitCode != 0 || '${result.stderr}'.isNotEmpty) {
        fail('$action: ${result.stderr}');
      }
      final json = jsonDecode('${result.stdout}') as Map<String, dynamic>;
      Rect rect(String key) {
        final v = (json[key] as List).cast<int>();
        return Rect.fromLTRB(
          v[0].toDouble(),
          v[1].toDouble(),
          v[2].toDouble(),
          v[3].toDouble(),
        );
      }

      debugPrint('$action $at → ${result.stdout}'.trim());
      return (
        window: rect('window'),
        client: rect('client'),
        zoomed: json['zoomed'] as bool,
        topmost: json['topmost'] as bool,
      );
    }

    Future<void> shot(String name) async {
      if (_shotDir.isEmpty) return;
      Directory(_shotDir).createSync(recursive: true);
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        'integration_test/window_tool.ps1',
        '-ProcessId',
        '$pid',
        '-Do',
        'shot',
        '-Out',
        '$_shotDir/$name.png',
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }

    Future<void> until(bool Function() done, String reason) async {
      final end = DateTime.now().add(const Duration(seconds: 15));
      while (!done()) {
        if (DateTime.now().isAfter(end)) fail('超时：$reason');
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> wait(int ms) => tester.pump(Duration(milliseconds: ms));

    final server = await TestMock.start();
    final db = openTestDatabase();
    late Player player;
    final container = ProviderContainer(
      overrides: [
        videoPlayerFactoryProvider.overrideWithValue(() {
          player = createVideoPlayer();
          return (player: player, controller: createVideoController(player));
        }),
        appDatabaseProvider.overrideWithValue(db),
        initialAppearanceProvider.overrideWithValue(
          const AppearancePreferences(language: AppLanguage.zhHans),
        ),
        sessionPersistenceProvider.overrideWithValue(null),
        subtitlePreferencesStoreProvider.overrideWithValue(
          MemorySubtitlePreferencesStore(),
        ),
        explorePreferencesStoreProvider.overrideWithValue(
          MemoryExplorePreferencesStore(),
        ),
        sourceFactoriesProvider.overrideWith(
          (ref) => adapterFactories(
            server.adapter,
            session: ref.read(sourceSessionsProvider).of,
          ),
        ),
        mediaProxyClientProvider.overrideWith(
          (ref) =>
              (manifest) => DioSourceHttpClient(
                networkConfigFromManifest(manifest),
                adapter: server.adapter(),
                session: ref.read(sourceSessionsProvider).of(manifest.id),
              ),
        ),
      ],
    );
    await SourceRegistry(db)
        .importText(await server.fixture('sources/mock_video_script.json'));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TsumugiApp(),
      ),
    );
    await wait(500);
    container
        .read(routerProvider)
        .push(
          VideoRoutes.play(
            'com.example.mock.video.script',
            '/video/api/show/2',
          ),
        )
        .ignore();
    await until(
      () => find.byType(FluentVideoControls).evaluate().isNotEmpty,
      '播放页',
    );
    await until(() => player.state.position > Duration.zero, '开始播放');
    // 测试视频很短：循环播放，不触发自动换集。
    await player.setPlaylistMode(PlaylistMode.single);

    bool inPip() => find.byType(FluentPipControls).evaluate().isNotEmpty;
    Future<_Window> enter() async {
      tester
          .widget<FluentVideoControls>(find.byType(FluentVideoControls).last)
          .onPip!();
      await until(inPip, '进入小窗');
      await wait(400);
      return tool('info');
    }

    double ratio(_Window w) => w.client.width / w.client.height;
    final video = player.state.width! / player.state.height!;

    // 普通窗口 → 小窗。
    final normal = await tool('front');
    final entered = await enter();
    expect(entered.topmost, isTrue);
    expect(ratio(entered), closeTo(video, .02));
    expect(player.state.playing, isTrue);
    await tool('move', [normal.window.left + 5, normal.window.top + 5]);
    await wait(1000);
    await shot('real-pip-idle');
    final center = entered.client.center;
    await tool('move', [center.dx - 120, center.dy + 60]);
    await wait(400);
    await shot('real-pip-hover');

    // 按住画面拖动：大小不变，播放不停。
    final from = center + const Offset(-150, 80);
    final to = from + const Offset(-600, -400);
    final moved = await tool('drag', [from.dx, from.dy, to.dx, to.dy]);
    await wait(500);
    expect(moved.window.size, entered.window.size);
    expect(
      // 模拟鼠标每步约 24 像素，拖动开始前的一两步不算在内。
      (moved.window.topLeft - entered.window.topLeft - const Offset(-600, -400))
          .distance,
      lessThan(50),
    );
    expect(player.state.playing, isTrue);
    final position = player.state.position;
    await until(() => player.state.position != position, '拖动后仍在播放');

    // 拖动之后，单击照常暂停与继续。
    final picture = moved.client.center + const Offset(-150, 80);
    for (final playing in [false, true]) {
      await tool('click', [picture.dx, picture.dy]);
      await wait(kDoubleTapTimeout.inMilliseconds + 100);
      expect(player.state.playing, playing);
    }

    // 拖边缘与角：比例不变；上边缘在画面里，也能拖。
    var last = moved;
    for (final (name, start, delta) in [
      (
        '左上角',
        last.window.topLeft + const Offset(4, 3),
        const Offset(-200, -110),
      ),
      ('左边', null, const Offset(150, 0)),
      ('上边', null, const Offset(0, -60)),
      ('右下角', null, const Offset(-120, -70)),
    ]) {
      final at =
          start ??
          switch (name) {
            '左边' => last.window.centerLeft + const Offset(4, 0),
            '上边' => last.window.topCenter + const Offset(0, 3),
            _ => last.window.bottomRight - const Offset(4, 4),
          };
      final next = await tool('drag', [
        at.dx,
        at.dy,
        at.dx + delta.dx,
        at.dy + delta.dy,
      ]);
      await wait(300);
      expect(next.window.size, isNot(last.window.size), reason: name);
      expect(ratio(next), closeTo(video, .02), reason: name);
      last = next;
    }
    await shot('real-pip-resized');

    // 双击画面：回到原来的位置与大小。
    final spot = last.client.center + const Offset(-100, 60);
    await tool('doubleclick', [spot.dx, spot.dy]);
    await until(() => !inPip(), '双击回到原窗口');
    await wait(400);
    var back = await tool('info');
    expect(back.window, normal.window);
    expect(back.topmost, isFalse);
    expect(player.state.playing, isTrue);
    await shot('real-restored');

    // 最大化 → 小窗 → 点「回到原窗口」。
    final maximized = await tool('maximize');
    await wait(400);
    expect(maximized.zoomed, isTrue);
    var small = await enter();
    expect(small.zoomed, isFalse);
    expect(small.window, entered.window);
    final scale = tester.view.devicePixelRatio;
    Offset button(double right) =>
        small.client.topRight + Offset(-right, 28) * scale;
    await tool('click', [button(68).dx, button(68).dy]);
    await until(() => !inPip(), '点「回到原窗口」');
    await wait(400);
    back = await tool('info');
    expect(back.zoomed, isTrue);
    expect(back.window, maximized.window);
    await tool('restore');
    await wait(400);

    // 全屏 → 小窗 → 点「关闭」：暂停，回到全屏之前的窗口。
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await until(() => windowFullscreen.value, '全屏');
    await wait(500);
    small = await enter();
    expect(windowFullscreen.value, isFalse);
    expect(small.window, entered.window);
    await shot('real-pip-from-fullscreen');
    await tool('click', [button(28).dx, button(28).dy]);
    await until(() => !inPip(), '点「关闭」');
    await wait(400);
    back = await tool('info');
    expect(back.window, normal.window);
    expect(back.zoomed, isFalse);
    expect(player.state.playing, isFalse);
    await shot('real-closed');

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await wait(100);
    await db.close();
    await server.close();
  });
}
