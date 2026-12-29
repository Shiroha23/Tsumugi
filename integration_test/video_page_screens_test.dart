// 合并后的视频页（architecture §5.2）：真实窗口、真实播放器与 mock 服务器的视频，三个平台的样式逐个截图。
//
//   flutter test integration_test/video_page_screens_test.dart -d windows --dart-define=SHOT_DIR=C:/Temp/tsumugi
//
// Android 模拟器上只跑安卓样式、用设备自己的大小；电脑看到日志里的「SHOT <名字>」后用
// `adb exec-out screencap -p` 截整屏（测试在这时停留 [_hold]）。mock 服务器的启动见 video_playback_test.dart。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/features/video/player/video_fullscreen.dart';
import 'package:tsumugi/features/video/player/video_player_layout.dart';
import 'package:tsumugi/features/video/player/video_player_page.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/video/media_proxy_providers.dart';
import 'package:tsumugi/shared/video/player_options.dart';
import 'package:tsumugi/shared/video/subtitle_providers.dart';
import 'package:tsumugi/sources/network_error_mapping.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/session/source_sessions.dart';

import '../test/app/android_test_host.dart' show shot;
import '../test/core/storage/test_database.dart';
import '../test/features/video/video_page_app.dart';
import '../test/sources/runtime/runtime_support.dart';
import '../test/tooltip_finder.dart';
import 'test_mock.dart';

const _sourceId = 'com.example.mock.video.script';
const _itemId = '/video/api/show/2';

const _hold = Duration(seconds: 3);

Future<void> capture(WidgetTester tester, Finder boundary, String name) async {
  if (Platform.isWindows) return shot(tester, boundary, name);
  debugPrint('SHOT $name');
  final end = DateTime.now().add(_hold);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  Future<void> until(
    WidgetTester tester,
    bool Function() done,
    String reason,
  ) async {
    final end = DateTime.now().add(const Duration(seconds: 30));
    while (!done()) {
      if (DateTime.now().isAfter(end)) fail('超时：$reason');
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  for (final (style, brightness, size) in [
    (AppPlatformStyle.fluent, Brightness.light, const Size(1280, 800)),
    (AppPlatformStyle.fluent, Brightness.dark, const Size(760, 800)),
    (AppPlatformStyle.material, Brightness.light, const Size(390, 844)),
    (AppPlatformStyle.material, Brightness.dark, const Size(1280, 800)),
    (AppPlatformStyle.cupertino, Brightness.light, const Size(390, 844)),
    (AppPlatformStyle.cupertino, Brightness.dark, const Size(1180, 820)),
  ]) {
    final name = 'real-${style.name}-${brightness.name}-${size.width.toInt()}';
    testWidgets(
      name,
      skip:
          !Platform.isWindows &&
          !(Platform.isAndroid && style == AppPlatformStyle.material),
      (tester) async {
        if (Platform.isWindows) {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.reset);
        }
        final server = await TestMock.start();
        final db = openTestDatabase();
        Player? player;
        final container = ProviderContainer(
          overrides: [
            videoPlayerFactoryProvider.overrideWithValue(() {
              final created = player = createVideoPlayer();
              return (
                player: created,
                controller: createVideoController(created),
              );
            }),
            routerPlatformStyleProvider.overrideWithValue(style),
            appDatabaseProvider.overrideWithValue(db),
            // 模拟器的系统语言是英文；测试按简体中文的文字查找。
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
        await tester.runAsync(
          () async => SourceRegistry(
            db,
          ).importText(await server.fixture('sources/mock_video_script.json')),
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: styledVideoApp(style, brightness, 1),
          ),
        );
        await tester.pump();
        final boundary = find.byKey(videoShotBoundary);
        final router = container.read(routerProvider);
        router.push(VideoRoutes.play(_sourceId, _itemId)).ignore();
        await until(
          tester,
          () => (player?.state.position ?? Duration.zero) > Duration.zero,
          '开始播放',
        );
        await settle(tester);
        expect(find.byType(VideoPlayerNotice), findsNothing);
        if (style == AppPlatformStyle.fluent) {
          await showDesktopControls(tester);
          await capture(tester, boundary, '$name-controls');
          // 控件显示时也不压到字幕。
          final subtitle = find.byKey(const ValueKey('video-subtitle-text'));
          expect(subtitle, findsOneWidget);
          expect(
            tester.getRect(subtitle).bottom,
            lessThanOrEqualTo(
              tester
                  .getRect(
                    find.byKey(const ValueKey('fluent-video-controls-surface')),
                  )
                  .top,
            ),
          );
        }
        await capture(tester, boundary, '$name-playing');
        expect(tester.takeException(), isNull);

        final details = find.text('详情 ›');
        if (details.evaluate().isNotEmpty) {
          await tester.tap(details);
          await settle(tester);
          await capture(tester, boundary, '$name-sheet');
          await tester.tap(findTooltip('关闭'));
          await settle(tester);
        }

        // 换集：同一个播放器打开第 2 集。
        await tester.tap(find.text('第 2 集').first);
        await until(
          tester,
          () =>
              container
                  .read(routerProvider)
                  .state
                  .uri
                  .path
                  .contains('/video/') &&
              player!.state.playing &&
              player!.state.position > Duration.zero,
          '换集后播放',
        );
        await settle(tester);
        await capture(tester, boundary, '$name-next');

        // 手机横过来直接全屏，转回竖屏退出。
        if (Platform.isAndroid) {
          bool fullscreen() => tester
              .widget<VideoPlayerLayout>(find.byType(VideoPlayerLayout))
              .fullscreen;
          await SystemChrome.setPreferredOrientations(landscapeOrientations);
          await until(tester, fullscreen, '横屏后全屏');
          await settle(tester);
          expect(player!.state.playing, isTrue);
          await capture(tester, boundary, '$name-landscape');
          await SystemChrome.setPreferredOrientations(portraitOrientations);
          await until(tester, () => !fullscreen(), '竖屏后退出全屏');
          await settle(tester);
          await capture(tester, boundary, '$name-portrait');
          await SystemChrome.setPreferredOrientations(const []);
        }

        // 返回后停止播放。
        router.pop();
        await settle(tester);
        expect(find.byType(VideoPlayerPage), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        await tester.pump(const Duration(milliseconds: 100));
        await db.close();
        await server.close();
      },
    );
  }
}
