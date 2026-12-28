import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/video/player/material_video_controls.dart';
import 'package:tsumugi/features/video/player/video_player_page.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/media_session/media_session.dart';
import 'package:tsumugi/shared/media_session/media_session_channel.dart';
import 'package:tsumugi/shared/video/media_proxy_providers.dart';
import 'package:tsumugi/shared/video/subtitle_providers.dart';
import 'package:tsumugi/shared/video/video_settings.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/content.dart';
import 'package:tsumugi/sources/network_error_mapping.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/session/source_sessions.dart';
import 'package:tsumugi/sources/source.dart';

import '../test/core/storage/test_database.dart';
import '../test/sources/runtime/runtime_support.dart';
import 'test_mock.dart';

const _sourceId = 'com.example.mock.video.declarative';
const _itemId = 'mock';
const _clip = VideoContent(streams: [StreamRef(url: '/video/media/clip.mp4')]);
const _first = Unit(id: '1', title: '第 1 集');
const _detail = Detail(
  id: _itemId,
  title: 'Mock 视频',
  units: [
    _first,
    Unit(id: '2', title: '第 2 集'),
  ],
);

class _Session extends NoopMediaSessionController {
  final states = <MediaPlayback>[];
  final metadata = <MediaMetadata>[];

  @override
  Future<bool> activate() async => true;

  @override
  Future<void> updatePlayback(MediaPlayback playback) async =>
      states.add(playback);

  @override
  Future<void> updateMetadata(MediaMetadata value) async => metadata.add(value);
}

void _setBackground(WidgetTester tester, bool background) {
  final states = background
      ? [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]
      : [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ];
  for (final state in states) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

Future<void> _waitFor(
  WidgetTester tester,
  FutureOr<bool> Function() ready,
  String reason,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  const tick = Duration(milliseconds: 50);
  while (!await ready()) {
    if (DateTime.now().isAfter(deadline)) fail(reason);
    if (tester.binding.lifecycleState == AppLifecycleState.paused) {
      // 暂停时 binding 不绘制新帧，播放器与 Dart 回调仍在运行。
      await Future<void>.delayed(tick);
    } else {
      await tester.pump(tick);
    }
  }
}

Future<(Player, List<String>, ProviderContainer)> _start(
  WidgetTester tester, {
  required bool enabled,
  Future<VideoContent> Function()? nextContent,
  TestMock? mock,
  bool downloaded = false,
  _Session? session,
}) async {
  final server = mock ?? await TestMock.start();
  addTearDown(server.close);
  final db = openTestDatabase();
  addTearDown(db.close);
  await SourceRegistry(db)
      .importText(await server.fixture('sources/mock_video_declarative.json'));
  final contents = <String>[];
  final factory = FakeFactory(
    (manifest) => FakeSource(
      manifest,
      onDetail: (_) async => _detail,
      onContent: (unit) async {
        contents.add(unit);
        if (unit == '2' && nextContent != null) return nextContent();
        return _clip;
      },
    ),
  );
  final downloads = downloaded
      ? await (await getTemporaryDirectory()).createTemp('tsumugi_bgplay_')
      : null;
  if (downloads != null) {
    addTearDown(() => downloads.delete(recursive: true));
  }
  var offline = false;
  // 在 provider 回调中直接 expect 会与进行中的 tester.pump 冲突（Guarded function conflict），
  // 因此只计数，测试结束时再断言。
  var offlineClients = 0;
  if (downloaded) {
    addTearDown(() => expect(offlineClients, 0, reason: '离线回放不应创建上游客户端'));
  }
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      // 模拟器的系统语言是英文；测试按简体中文的文字查找。
      initialAppearanceProvider.overrideWithValue(
        const AppearancePreferences(language: AppLanguage.zhHans),
      ),
      sessionPersistenceProvider.overrideWithValue(null),
      videoSettingsStoreProvider.overrideWithValue(
        MemoryVideoSettingsStore(VideoSettings(backgroundPlayback: enabled)),
      ),
      subtitlePreferencesStoreProvider.overrideWithValue(
        MemorySubtitlePreferencesStore(),
      ),
      if (session != null)
        mediaSessionControllerProvider.overrideWithValue(session),
      sourceFactoriesProvider.overrideWithValue(SourceFactories([factory])),
      if (downloads != null)
        downloadStoreProvider.overrideWithValue(DownloadStore(() => downloads)),
      mediaProxyClientProvider.overrideWith(
        (ref) => (manifest) {
          if (offline) offlineClients++;
          return DioSourceHttpClient(
            networkConfigFromManifest(manifest),
            adapter: server.adapter(),
            session: ref.read(sourceSessionsProvider).of(manifest.id),
          );
        },
      ),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(() async {
    if (tester.binding.lifecycleState == AppLifecycleState.paused) {
      _setBackground(tester, false);
    }
    await tester.pumpWidget(const SizedBox());
  });
  if (downloaded) {
    final manager = container.read(downloadManagerProvider);
    await manager.enqueue(
      const LibraryItem(
        sourceId: _sourceId,
        itemId: _itemId,
        title: 'Mock 视频',
        mediaType: MediaType.video,
      ),
      _detail,
      const [DownloadRequestUnit(_first, groupName: '默认', index: 0)],
    );
    await manager.idle;
    final saved = await container
        .read(downloadRepositoryProvider)
        .unit(_sourceId, _itemId, _first.id);
    expect(saved?.status, DownloadStatus.done, reason: saved?.errorCode);
    contents.clear();
    await server.goOffline();
    offline = true;
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: VideoPlayerPage(
          sourceId: _sourceId,
          itemId: _itemId,
          unitId: '1',
          start: Duration.zero,
        ),
      ),
    ),
  );
  final controls = find.byType(VideoTouchControls);
  await _waitFor(tester, () {
    if (controls.evaluate().isEmpty) return false;
    final widget = tester.widget<VideoTouchControls>(controls);
    return !widget.loading &&
        widget.playback.value.playing &&
        widget.playback.value.position > Duration.zero;
  }, 'mock 视频未开始播放');
  final player = tester.widget<Video>(find.byType(Video)).controller.player;
  return (player, contents, container);
}

const _channel = MethodChannel(mediaSessionChannelName);

Future<Map<String, Object?>> _nativeState() async =>
    (await _channel.invokeMapMethod<String, Object?>('session.debugState'))!;

Future<void> _nativeCommand(String type, {int? positionMs}) async {
  expect(
    await _channel.invokeMethod<bool>('session.debugCommand', {
      'type': type,
      'positionMs': ?positionMs,
    }),
    isTrue,
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!Platform.isAndroid && !Platform.isIOS) return;
  MediaKit.ensureInitialized();

  testWidgets('后台继续播放，视频轨关闭且回前台后恢复', (tester) async {
    final (player, contents, _) = await _start(
      tester,
      enabled: true,
      session: _Session(),
    );
    final original = player.state.track.video.id;
    expect(original, isNot('no'));
    final start = player.state.position;

    _setBackground(tester, true);
    await _waitFor(tester, () => player.state.track.video.id == 'no', '视频轨未关闭');
    await _waitFor(tester, () => player.state.position > start, '后台播放位置未前进');
    expect(player.state.playing, isTrue);

    final backgroundPosition = player.state.position;
    _setBackground(tester, false);
    await _waitFor(
      tester,
      () => player.state.track.video.id == original,
      '视频轨未恢复',
    );
    await _waitFor(
      tester,
      () => player.state.position > backgroundPosition,
      '回到前台后播放位置未前进',
    );
    expect(player.state.playing, isTrue);
    expect(contents, ['1']);
  });

  testWidgets('设置关闭时切到后台暂停，回前台保持暂停', (tester) async {
    final session = _Session();
    final (player, _, _) = await _start(
      tester,
      enabled: false,
      session: session,
    );
    _setBackground(tester, true);
    await _waitFor(tester, () => !player.state.playing, '切到后台后未暂停');
    final position = player.state.position;
    _setBackground(tester, false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(player.state.playing, isFalse);
    expect(player.state.position, position);
    expect(session.states, isEmpty);
  });

  for (final (label, downloaded) in [('在线', false), ('离线', true)]) {
    testWidgets('$label 播放的代理停止后回前台，使用新会话从原位置重新打开', (tester) async {
      final server = await TestMock.start();
      final (player, contents, container) = await _start(
        tester,
        enabled: false,
        mock: server,
        downloaded: downloaded,
        session: _Session(),
      );
      final requestsBeforeResume = downloaded
          ? (await server.requests()).length
          : null;
      final proxy = await container.read(mediaProxyProvider.future);
      final url = player.state.playlist.medias.single.uri;
      await _waitFor(
        tester,
        () => player.state.position.inMilliseconds >= 1500,
        '起播位置未前进',
      );
      _setBackground(tester, true);
      await _waitFor(tester, () => !player.state.playing, '切到后台后未暂停');
      final position = player.state.position;
      await proxy.close();
      _setBackground(tester, false);
      final controls = find.byType(VideoTouchControls);
      await _waitFor(tester, () {
        final entries = player.state.playlist.medias;
        return entries.isNotEmpty &&
            entries.single.uri != url &&
            !tester.widget<VideoTouchControls>(controls).loading;
      }, '代理停止后未重新打开');
      expect(
        await container.read(mediaProxyProvider.future),
        isNot(same(proxy)),
      );
      final current = Uri.parse(player.state.playlist.medias.single.uri);
      expect(
        current.pathSegments.first,
        isNot(Uri.parse(url).pathSegments.first),
      );
      expect(
        (player.state.position - position).inMilliseconds.abs(),
        lessThan(1000),
      );
      expect(player.state.playing, isFalse);
      await player.play();
      await _waitFor(
        tester,
        () =>
            player.state.position >
            position + const Duration(milliseconds: 200),
        '恢复后的会话未继续播放',
      );
      expect(contents, downloaded ? isEmpty : ['1', '1']);
      if (requestsBeforeResume != null) {
        expect(await server.requests(), hasLength(requestsBeforeResume));
      }
    });
  }

  testWidgets('在后台播完后打开下一集并继续播放', (tester) async {
    final session = _Session();
    final (player, contents, _) = await _start(
      tester,
      enabled: true,
      session: session,
    );
    _setBackground(tester, true);
    await _waitFor(
      tester,
      () =>
          session.metadata.any((m) => m.title == '第 2 集') &&
          player.state.track.video.id == 'no' &&
          player.state.playing,
      '下一集未在后台开始播放',
    );
    expect(contents, ['1', '2']);
    expect(session.states.any((s) => s.loading), isTrue);
    expect(session.states.last.playing, isTrue);
  });

  testWidgets('设置关闭时，切到后台才加载完的下一集立即暂停', (tester) async {
    final next = Completer<VideoContent>();
    final session = _Session();
    final (player, contents, _) = await _start(
      tester,
      enabled: false,
      nextContent: () => next.future,
      session: session,
    );
    await _waitFor(tester, () => contents.contains('2'), '没有自动加载下一集');
    _setBackground(tester, true);
    next.complete(_clip);
    await _waitFor(
      tester,
      () =>
          player.state.position > Duration.zero &&
          player.state.position < const Duration(seconds: 3) &&
          !player.state.playing,
      '后台加载完毕后未暂停',
    );
    expect(contents, ['1', '2']);
    expect(session.states, isEmpty);
  });

  testWidgets('后台换集需要验证时停止，无自动重试，回前台显示错误', (tester) async {
    final session = _Session();
    final (player, contents, _) = await _start(
      tester,
      enabled: true,
      nextContent: () async =>
          throw const SourceException(SourceErrorCode.challenge),
      session: session,
    );
    _setBackground(tester, true);
    await _waitFor(
      tester,
      () => session.states.any((s) => s.error != null),
      '未上报验证错误',
    );
    expect(session.states.last.error, '需要验证，请回到应用');
    expect(player.state.playing, isFalse);
    _setBackground(tester, false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(VideoPlayerError), findsOneWidget);
    expect(find.text('打开验证页'), findsOneWidget);
    expect(contents, ['1', '2']);
  });

  testWidgets('系统媒体会话发布状态并转发命令，随播放页释放', (tester) async {
    final (player, contents, _) = await _start(tester, enabled: true);
    await _waitFor(tester, () async {
      final state = await _nativeState();
      return state['active'] == true &&
          state['playing'] == true &&
          state['title'] == '第 1 集' &&
          state['durationMs'] == player.state.duration.inMilliseconds;
    }, '系统媒体会话未报告第一集');
    final state = await _nativeState();
    expect(state['durationMs'], player.state.duration.inMilliseconds);
    expect(
      state['actions'],
      unorderedEquals([
        'play',
        'pause',
        'seekTo',
        'skipForward',
        'skipBackward',
        'next',
        if (Platform.isIOS) 'togglePlayPause',
      ]),
    );
    if (Platform.isAndroid) {
      expect(state['serviceRunning'], isTrue);
      expect(state['wakeLockHeld'], isTrue);
      expect(state['wifiLockHeld'], isTrue);
    } else {
      expect(state['rate'], 1.0);
    }

    await _nativeCommand('pause');
    await _waitFor(tester, () async {
      final paused = await _nativeState();
      return !player.state.playing &&
          paused['playing'] == false &&
          (Platform.isAndroid
              ? paused['wakeLockHeld'] == false &&
                    paused['wifiLockHeld'] == false
              : paused['rate'] == 0);
    }, '系统暂停未生效或未释放播放资源');
    await _nativeCommand('seekTo', positionMs: 1000);
    await _waitFor(tester, () {
      final position = player.state.position.inMilliseconds;
      return (position - 1000).abs() < 250;
    }, '系统跳转未生效');
    await _nativeCommand('play');
    await _waitFor(tester, () => player.state.playing, '系统播放未生效');
    await _nativeCommand('next');
    await _waitFor(tester, () async {
      final next = await _nativeState();
      return next['title'] == '第 2 集' && next['playing'] == true;
    }, '系统下一集未生效');
    expect(contents, ['1', '2']);

    _setBackground(tester, true);
    await _waitFor(
      tester,
      () => player.state.track.video.id == 'no',
      '后台视频轨未关闭',
    );
    expect(player.state.playing, isTrue);
    expect((await _nativeState())['active'], isTrue);
    _setBackground(tester, false);

    // 素材不足 10 秒，在最后一集暂停后验证快进被限制在结尾。
    await _nativeCommand('pause');
    await _waitFor(tester, () => !player.state.playing, '第二集未暂停');
    await _nativeCommand('skipForward');
    await _waitFor(tester, () {
      return player.state.completed ||
          (player.state.duration - player.state.position).abs() <
              const Duration(milliseconds: 500);
    }, '系统快进未跳到结尾');

    await tester.pumpWidget(const SizedBox());
    final stopped = await _nativeState();
    expect(stopped['active'], isFalse);
    if (Platform.isAndroid) expect(stopped['serviceRunning'], isFalse);
  });

  testWidgets('设置关闭时系统媒体会话保持未激活', (tester) async {
    await _start(tester, enabled: false);
    final state = await _nativeState();
    expect(state['active'], isFalse);
    if (Platform.isAndroid) expect(state['serviceRunning'], isFalse);
  });
}
