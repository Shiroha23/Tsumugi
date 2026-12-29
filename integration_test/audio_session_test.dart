import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/video/player/video_player_page.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/media_session/audio_session.dart';
import 'package:tsumugi/shared/video/media_proxy_providers.dart';
import 'package:tsumugi/shared/video/subtitle_providers.dart';
import 'package:tsumugi/sources/network_error_mapping.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/session/source_sessions.dart';

import '../test/core/storage/test_database.dart';
import '../test/sources/runtime/runtime_support.dart';
import 'test_mock.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!Platform.isAndroid && !Platform.isIOS) return;
  MediaKit.ensureInitialized();

  const channel = MethodChannel(
    MethodChannelAudioSessionController.channelName,
  );

  Future<Map<String, Object?>> state() async =>
      (await channel.invokeMapMethod<String, Object?>('audio.debugState'))!;

  testWidgets('播放 mock 视频时取得音频焦点或激活音频会话，离开后释放', (tester) async {
    final server = await TestMock.start();
    addTearDown(server.close);
    final db = openTestDatabase();
    addTearDown(db.close);
    await SourceRegistry(
      db,
    ).importText(await server.fixture('sources/mock_video_declarative.json'));
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // 模拟器的系统语言是英文；测试按简体中文的文字查找。
        initialAppearanceProvider.overrideWithValue(
          const AppearancePreferences(language: AppLanguage.zhHans),
        ),
        sessionPersistenceProvider.overrideWithValue(null),
        subtitlePreferencesStoreProvider.overrideWithValue(
          MemorySubtitlePreferencesStore(),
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
    addTearDown(container.dispose);

    final activeKey = Platform.isAndroid ? 'hasFocus' : 'active';
    expect((await state())[activeKey], isFalse);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: VideoPlayerPage(
            sourceId: 'com.example.mock.video.declarative',
            itemId: '/video/show/1',
            unitId: '/video/show/1/ep/1',
          ),
        ),
      ),
    );

    final controls = find.byType(VideoTouchControls);
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (true) {
      if (controls.evaluate().isNotEmpty) {
        final widget = tester.widget<VideoTouchControls>(controls);
        final playback = widget.playback.value;
        if (!widget.loading &&
            playback.playing &&
            playback.position > Duration.zero) {
          break;
        }
      }
      if (DateTime.now().isAfter(deadline)) fail('mock 视频未开始播放');
      await tester.pump(const Duration(milliseconds: 100));
    }

    final playing = await state();
    expect(playing[activeKey], isTrue);
    if (Platform.isIOS) {
      expect(playing['category'], 'AVAudioSessionCategoryPlayback');
      expect(playing['mode'], 'AVAudioSessionModeMoviePlayback');
    }

    await tester.pumpWidget(const SizedBox());
    expect((await state())[activeKey], isFalse);
  });
}
