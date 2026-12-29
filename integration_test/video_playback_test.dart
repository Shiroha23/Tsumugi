// M4 视频：真实的 libmpv 经本地媒体代理播放 mock 服务器上的自制测试视频
// （architecture §5.2「视频播放」、§6.4）。
//
// Windows（mock 服务器在测试进程内启动，从工作目录读取 test/fixtures/）：
//
//   flutter test integration_test/video_playback_test.dart -d windows
//
// Android 设备（设备读不到电脑的文件：先在电脑上以 --test-control 启动 mock 服务器，测试经局域网连接它）：
//
//   dart run tool/mock_server/main.dart --host 0.0.0.0 --port 8081 --test-control
//   flutter drive --profile --driver=test_driver/integration_test.dart \
//     --target=integration_test/video_playback_test.dart -d <设备> \
//     --dart-define=TSUMUGI_MOCK_SERVER=<电脑局域网 IP>:8081
//
// （profile 模式要用 flutter drive；`flutter test ... -d <设备>` 只支持 debug 模式。）

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/network/media/media_proxy.dart';
import 'package:tsumugi/core/network/source_http_client.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/core/subtitle/hls_subtitle_loader.dart';
import 'package:tsumugi/features/video/player/fluent_video_controls.dart';
import 'package:tsumugi/features/video/player/video_episode_panel.dart';
import 'package:tsumugi/features/video/player/video_player_page.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/video/media_proxy_providers.dart';
import 'package:tsumugi/shared/video/player_options.dart';
import 'package:tsumugi/shared/video/subtitle_providers.dart';
import 'package:tsumugi/sources/network_error_mapping.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/session/source_sessions.dart';

import '../test/core/storage/test_database.dart';
import '../test/features/video/video_page_app.dart';
import '../test/sources/runtime/runtime_support.dart';
import '../test/tooltip_finder.dart';
import 'test_mock.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  late TestMock server;

  setUp(() async => server = await TestMock.start());
  tearDown(() => server.close());

  group('播放器 + 代理', () {
    late DioSourceHttpClient client;
    late MediaProxy proxy;

    setUp(() async {
      client = DioSourceHttpClient(
        SourceNetworkConfig(
          sourceId: 'com.example.video',
          baseUrl: Uri.parse('http://video.example.com'),
          defaultHeaders: const {'User-Agent': 'TsumugiVideoTest'},
          timeout: const Duration(seconds: 5),
          retryBaseDelay: const Duration(milliseconds: 10),
        ),
        adapter: server.adapter(),
      );
      proxy = await MediaProxy.start(
        log: (m) => debugPrint('[media_proxy] $m'),
        trace: videoVerboseLogs ? (m) => debugPrint('[media_proxy] $m') : null,
      );
    });
    tearDown(() async {
      await proxy.close();
      client.close();
    });

    /// 从 [start] 播放到结束，返回 (画面宽, 高, 时长, 开始播放时的位置)。
    Future<(int?, int?, Duration, Duration)> playToEnd(
      WidgetTester tester,
      Uri url, {
      Duration start = Duration.zero,
      bool alwaysReopen = false,
    }) async {
      final player = createVideoPlayer();
      final controller = createVideoController(player);
      final errors = <String>[];
      final sub = player.stream.error.listen(errors.add);
      // libmpv 的错误日志（失败时便于排查）。
      final logs = player.stream.log.listen((l) => debugPrint('mpv: $l'));
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: Video(controller: controller)),
          ),
        );
        await hardenVideoPlayer(player);
        await player.setRate(2);
        // 与播放页相同；返回时已真正开始播放。
        await openVideo(
          player,
          controller,
          url.toString(),
          start: start,
          alwaysReopen: alwaysReopen,
        );
        final completed = player.stream.completed.firstWhere((c) => c);
        final startedAt = player.state.position;

        if (start == Duration.zero) {
          // 进度：播放中途暂停再继续，再跳到 4 s。
          await player.stream.position
              .firstWhere((p) => p > const Duration(seconds: 1))
              .timeout(const Duration(seconds: 20));
          await player.pause();
          expect(player.state.playing, isFalse);
          await player.seek(const Duration(seconds: 4));
          await player.play();
        }

        await completed.timeout(const Duration(seconds: 30));
        expect(errors, isEmpty);
        debugPrint('decoder ${await describeVideoDecoder(player)}');
        return (
          player.state.width,
          player.state.height,
          player.state.duration,
          startedAt,
        );
      } finally {
        debugPrint('errors: $errors');
        await sub.cancel();
        await logs.cancel();
        await player.dispose();
        await tester.pumpWidget(const SizedBox());
      }
    }

    Future<void> expectOnlyThroughSource() async {
      final video = (await server.requests()).where(
        (r) => r.path.startsWith('/video/'),
      );
      expect(video, isNotEmpty);
      // 每个请求都经源客户端：虚构主机名、源的 UA，没有 libmpv 自己的 UA。
      expect(video.map((r) => r.host).toSet(), {'video.example.com'});
      expect(video.map((r) => r.headers['user-agent']).toSet(), {
        'TsumugiVideoTest',
      });
    }

    testWidgets('MP4', (tester) async {
      final session = proxy.open(
        client: client,
        url: Uri.parse('http://video.example.com/video/media/clip.mp4'),
      );
      final (w, h, duration, startedAt) = await playToEnd(tester, session.url);
      expect((w, h), (320, 180));
      expect(duration.inMilliseconds, closeTo(6000, 200));
      // 回归：Android 上曾直接跳到结尾（首个进度为 6 s）。
      expect(startedAt, lessThan(const Duration(seconds: 1)));
      await expectOnlyThroughSource();
      session.close();
    });

    for (final file in ['clip.ts', 'clip_pts0.ts']) {
      testWidgets('MPEG-TS 单文件（诊断素材）$file', (tester) async {
        final session = proxy.open(
          client: client,
          url: Uri.parse('http://video.example.com/video/media/$file'),
        );
        final (w, h, duration, _) = await playToEnd(tester, session.url);
        expect((w, h), (320, 180));
        expect(duration.inMilliseconds, closeTo(6000, 300));
        session.close();
      });
    }

    testWidgets('HLS：视频输出就绪后重新打开（Android 的路径）也从头播放', (tester) async {
      final session = proxy.open(
        client: client,
        url: Uri.parse('http://video.example.com/video/media/hls/master.m3u8'),
      );
      final (w, h, duration, startedAt) = await playToEnd(
        tester,
        session.url,
        alwaysReopen: true,
      );
      expect((w, h), (320, 180));
      expect(duration.inMilliseconds, closeTo(6000, 300));
      expect(startedAt, lessThan(const Duration(seconds: 1)));
      session.close();
    });

    for (final (name, file, labels) in [
      ('独立 WebVTT 分片', 'master_sub.m3u8', [('HLS Chinese', 'zh')]),
      (
        'BYTERANGE 与 EXT-X-MAP',
        'master_sub_framed.m3u8',
        [('HLS ranges', 'zh'), ('HLS map', 'en')],
      ),
    ]) {
      testWidgets('HLS 字幕轨不交给 libmpv；$name 在线按时间轴对齐', (tester) async {
        final session = proxy.open(
          client: client,
          url: Uri.parse('http://video.example.com/video/media/hls/$file'),
        );
        final player = createVideoPlayer();
        final controller = createVideoController(player);
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(body: Video(controller: controller)),
            ),
          );
          await hardenVideoPlayer(player);
          await openVideo(player, controller, session.url.toString());
          final native = player.platform as NativePlayer;
          final tracks = jsonDecode(await native.getProperty('track-list'));
          expect(
            [for (final t in tracks as List) t['type']],
            isNot(contains('sub')),
            reason: 'libmpv 看不到字幕轨',
          );
          expect(
            player.state.tracks.subtitle.map((t) => t.id),
            isNot(contains('1')),
          );
          final start = await presentationStartOf(player);
          // mock 素材的分片时间戳从 1.4 s 开始（与 X-TIMESTAMP-MAP 的 MPEGTS:126000 一致）。
          expect(start.inMilliseconds, closeTo(1400, 50));
          expect(
            session.subtitleTracks.map((t) => (t.name, t.language)),
            labels,
          );
          for (final track in session.subtitleTracks) {
            final doc = (await tester.runAsync(
              () => loadHlsSubtitles(
                Uri.parse(track.url),
                presentationStart: start,
                position: player.state.position,
              ),
            ))!;
            expect(
              doc.textAt(const Duration(milliseconds: 500)),
              'HLS subtitle 1',
            );
            expect(
              doc.textAt(const Duration(milliseconds: 2500)),
              'HLS subtitle 2',
            );
            expect(
              doc.textAt(const Duration(milliseconds: 4500)),
              'HLS subtitle 3',
            );
          }
        } finally {
          await player.dispose();
          session.close();
          await tester.pumpWidget(const SizedBox());
        }
      });
    }

    for (final (name, file) in [
      ('HLS', 'hls/master.m3u8'),
      ('MP4', 'clip.mp4'),
    ]) {
      for (final reopen in [false, true]) {
        testWidgets('$name：从起始位置打开（续播 / 换清晰度）${reopen ? '，重新打开' : ''}', (
          tester,
        ) async {
          final session = proxy.open(
            client: client,
            url: Uri.parse('http://video.example.com/video/media/$file'),
          );
          final (_, _, duration, startedAt) = await playToEnd(
            tester,
            session.url,
            start: const Duration(seconds: 3),
            alwaysReopen: reopen,
          );
          expect(duration.inMilliseconds, closeTo(6000, 300));
          expect(startedAt.inMilliseconds, inInclusiveRange(2000, 4500));
          session.close();
        });
      }
    }

    testWidgets('HLS（AES-128，需要 Referer 与 Cookie）', (tester) async {
      await client.getText('/video/show/1'); // 站点种下 vtoken Cookie
      final session = proxy.open(
        client: client,
        url: Uri.parse(
          'http://video.example.com/video/protected/hls/master.m3u8',
        ),
        headers: {'Referer': 'http://video.example.com/video/show/1'},
      );
      final (w, h, duration, startedAt) = await playToEnd(tester, session.url);
      expect((w, h), (320, 180));
      expect(duration.inMilliseconds, closeTo(6000, 300));
      expect(startedAt, lessThan(const Duration(seconds: 1)));
      await expectOnlyThroughSource();
      // 密钥由代理取得并解密（FFmpeg 的协议白名单中没有 crypto）。
      final requests = await server.requests();
      final paths = requests.map((r) => r.path).toSet();
      expect(
        paths,
        containsAll([
          '/video/protected/hls/master.m3u8',
          '/video/protected/hls/index.m3u8',
          '/video/protected/hls/key.bin',
          '/video/protected/hls/seg0.ts',
          '/video/protected/hls/seg2.ts',
        ]),
      );
      expect(
        requests
            .where((r) => r.path.startsWith('/video/protected/'))
            .map((r) => r.headers['referer'])
            .toSet(),
        {'http://video.example.com/video/show/1'},
      );
      session.close();
    });
  });

  // 播放页：多线路 / 多清晰度的虚构脚本源（mock 服务器 /video/api/*）。
  group('播放页', () {
    const sourceId = 'com.example.mock.video.script';
    const itemId = '/video/api/show/2';
    const declarativeId = 'com.example.mock.video.declarative';
    late AppDatabase db;
    late ProviderContainer container;
    late MemorySubtitlePreferencesStore subtitlePrefs;

    setUp(() async {
      db = openTestDatabase();
      subtitlePrefs = MemorySubtitlePreferencesStore();
      final registry = SourceRegistry(db);
      await registry.importText(
        await server.fixture('sources/mock_video_script.json'),
      );
      await registry.importText(
        await server.fixture('sources/mock_video_declarative.json'),
      );
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          // 模拟器的系统语言是英文；测试按简体中文的文字查找。
          initialAppearanceProvider.overrideWithValue(
            const AppearancePreferences(language: AppLanguage.zhHans),
          ),
          sessionPersistenceProvider.overrideWithValue(null),
          subtitlePreferencesStoreProvider.overrideWithValue(subtitlePrefs),
          // 与应用一样，源实例与媒体代理共用该源的会话（Cookie：线路 A 的密钥要求详情页种下的 vtoken）。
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
    });
    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<void> pumpPage(
      WidgetTester tester,
      String unitId, {
      String source = sourceId,
      String item = itemId,
      Duration? start,
    }) => tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        // 测试手势到不了 iOS 26 的系统控件，用 Flutter 绘制的那一套。
        child: AppNativeControlsScope(
          enabled: false,
          child: hostApp(
            VideoPlayerPage(
              sourceId: source,
              itemId: item,
              unitId: unitId,
              start: start,
            ),
          ),
        ),
      ),
    );

    Future<void> pumpUntil(
      WidgetTester tester,
      bool Function() done, {
      Duration timeout = const Duration(seconds: 30),
      String? reason,
    }) async {
      final end = DateTime.now().add(timeout);
      while (!done()) {
        if (DateTime.now().isAfter(end)) fail('超时：${reason ?? ''}');
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// 选集里正在播放的一集。
    String? currentEpisode(WidgetTester tester) {
      final panel = tester
          .widgetList<VideoEpisodePanel>(find.byType(VideoEpisodePanel))
          .firstOrNull;
      final current = panel?.current;
      return current == null ? null : panel!.playlist?.unitAt(current)?.title;
    }

    // Windows 的控件比加载圈消失晚一帧出现，等它出现才能操作。
    // iOS 加载中用系统的活动指示器，不是 AppProgressRing，所以还要看加载页。
    bool playing() =>
        find.byType(VideoPlayerLoading).evaluate().isEmpty &&
        find.byType(AppProgressRing).evaluate().isEmpty &&
        (defaultTargetPlatform != TargetPlatform.windows ||
            find.byType(FluentVideoControls).evaluate().isNotEmpty);

    /// 播放器当前的播放位置。
    Duration position(WidgetTester tester) =>
        (defaultTargetPlatform == TargetPlatform.windows
                ? tester
                      .widget<FluentVideoControls>(
                        find.byType(FluentVideoControls),
                      )
                      .playback
                : tester
                      .widget<VideoTouchControls>(
                        find.byType(VideoTouchControls),
                      )
                      .playback)
            .value
            .position;

    Future<UnitProgress?> unit(String id) => container
        .read(historyRepositoryProvider)
        .unitProgress(sourceId, itemId, id);

    /// 等菜单打开或收起。菜单开着时播放控件不隐藏，进度条一直在动，
    /// pumpAndSettle 会一直等到这一集播完、换集后菜单关掉。
    Future<void> settleMenu(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    /// 当前清晰度：安卓与 iOS 是「更多」菜单里的选项，Windows 直接显示在按钮上。
    Future<void> expectQuality(
      WidgetTester tester,
      String label, {
      String? reason,
    }) async {
      if (defaultTargetPlatform == TargetPlatform.windows) {
        expect(find.text(label), findsOneWidget, reason: reason);
        return;
      }
      await showInlineBar(tester);
      await tester.tap(findTooltip('更多'));
      await settleMenu(tester);
      expect(find.text(label), findsOneWidget, reason: reason);
      await tester.tapAt(const Offset(4, 300));
      await settleMenu(tester);
    }

    /// 换到清晰度 [label]。给出 [current] 时先核对当前的清晰度：每集只有 6 秒，
    /// 单独开关一次菜单来核对的话，慢的机器上还没换就播完了。
    Future<void> chooseQuality(
      WidgetTester tester,
      String label, {
      String? current,
    }) async {
      if (defaultTargetPlatform == TargetPlatform.windows) {
        if (current != null) expect(find.text(current), findsOneWidget);
        await showDesktopControls(tester);
        await tester.tap(findTooltip('清晰度'));
      } else {
        await showInlineBar(tester);
        await tester.tap(findTooltip('更多'));
      }
      await settleMenu(tester);
      await tester.tap(find.text(label).last);
      await tester.pump();
      // Material 的 MenuItemButton 在帧末才回调选择，加载圈要到下一帧才出现；
      // 少这一帧 playing() 会把切换前的画面当成已开始播放。
      await tester.pump();
    }

    testWidgets('换清晰度保持位置；播完自动下一集；再次打开从上次位置续播', (tester) async {
      const ep1 = '/video/api/play/b/1';
      const ep2 = '/video/api/play/b/2';
      await pumpPage(tester, ep1);
      await pumpUntil(tester, playing, reason: '第 1 集开始播放');
      expect(find.text('第 1 集'), findsWidgets); // 标题栏与选集列表
      expect(find.text('线路 B'), findsOneWidget);

      // 播放到 2 s 左右换到 360p（MP4）。
      await tester.pump(const Duration(seconds: 2));
      await chooseQuality(tester, '360p', current: '720p');
      await pumpUntil(tester, playing, reason: '360p 开始播放');
      expect(
        (await server.requests()).map((r) => r.path),
        contains('/video/media/clip.mp4'),
      );
      final afterSwitch = await tester.runAsync(() => unit(ep1));
      expect(
        afterSwitch!.position,
        greaterThan(1000),
        reason: '换清晰度后从原位置继续（不是从 0 开始）',
      );

      // 播完后自动播放第 2 集，第 1 集标为已看。
      await pumpUntil(
        tester,
        () => currentEpisode(tester) == '第 2 集',
        reason: '自动下一集',
      );
      await pumpUntil(tester, playing, reason: '第 2 集开始播放');
      final read = await tester.runAsync(() => unit(ep1));
      expect(read!.read, isTrue);
      expect(read.position, 0);
      await expectQuality(tester, '360p', reason: '换集沿用清晰度');

      // 看到 2 s 左右离开，再次打开从记录的位置继续。
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
      final saved = (await tester.runAsync(() => unit(ep2)))!.position!;
      expect(saved, greaterThan(1000));

      await pumpPage(tester, ep2);
      await pumpUntil(tester, playing, reason: '续播开始');
      final resumed = (await tester.runAsync(() => unit(ep2)))!.position!;
      expect(resumed, greaterThanOrEqualTo(saved - 2000));
      final latest = await tester.runAsync(
        () => container
            .read(historyRepositoryProvider)
            .latestProgress(sourceId, itemId),
      );
      expect(latest!.unitId, ep2);
      expect(latest.item.coverHeaders, isNull, reason: '没有封面');
      await tester.pumpWidget(const SizedBox());
    });

    // 字幕（architecture §5.2「字幕」、§6.4.7）。
    String subtitleText(WidgetTester tester) {
      return [
        for (final key in const [
          'video-subtitle-top-text',
          'video-subtitle-middle-text',
          'video-subtitle-text',
        ])
          for (final text in tester.widgetList<Text>(find.byKey(ValueKey(key))))
            text.textSpan!.toPlainText(),
      ].join('\n');
    }

    Future<void> chooseSubtitle(WidgetTester tester, String label) async {
      await showDesktopControls(tester);
      await showInlineBar(tester);
      await tester.tap(findTooltip('字幕'));
      await settleMenu(tester);
      await tester.tap(find.text(label).last);
      await tester.pump();
      // 与 chooseQuality 相同：Material 的菜单在帧末才回调选择。
      await tester.pump();
    }

    List<AppMenuItem<Object?>> subtitleItems(WidgetTester tester) => [
      if (defaultTargetPlatform != TargetPlatform.windows)
        ...inlineVideoMenu(tester, '字幕')
      else
        for (final menu in tester.widgetList<AppMenuButton<Object?>>(
          find.byWidgetPredicate(
            (w) => w is AppMenuButton && w.tooltip == '字幕',
          ),
        ))
          ...menu.items,
    ];

    /// 关掉播放页再打开，从头播放：不清掉进度会接着上次的位置，可能只剩片尾。
    Future<void> reopenFromStart(WidgetTester tester, String unitId) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500)); // 离开时写入进度
      await tester.runAsync(
        () => container.read(historyRepositoryProvider).clearHistory(),
      );
      await pumpPage(tester, unitId);
    }

    testWidgets('字幕：默认第一条外挂字幕；GBK / ASS；失败退回关闭；HLS 内嵌轨；按源记住', (tester) async {
      await pumpPage(tester, '/video/api/play/b/1');
      await pumpUntil(tester, playing, reason: '开始播放');

      // 没有记录：显示第一条外挂字幕（简体中文，UTF-8 带 BOM 的 srt）。
      await pumpUntil(
        tester,
        () => subtitleText(tester).startsWith('第'),
        reason: '外挂字幕（简体中文）',
      );
      expect(subtitlePrefs.values, isEmpty, reason: '自动选择不记住');

      // GBK 编码的 srt（服务器不带 charset）。
      await chooseSubtitle(tester, '简体中文（GBK）');
      await pumpUntil(
        tester,
        () => subtitleText(tester).startsWith('GBK 字幕：'),
        reason: 'GBK 字幕',
      );
      expect(subtitlePrefs.values[sourceId], const SubtitleLabel('简体中文（GBK）'));

      // 伪装成 srt 的 HTML：提示失败、退回关闭、不记住。
      await chooseSubtitle(tester, '损坏示例');
      await pumpUntil(
        tester,
        () => find.textContaining('加载失败').evaluate().isNotEmpty,
        reason: '失败提示',
      );
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // 没有提示条，原因写在字幕的位置（ios.md §4.6）；菜单里选中的是「关闭」。
        expect(subtitleText(tester), contains('加载失败'));
        final items = inlineVideoMenu(tester, '字幕');
        expect(items.singleWhere((item) => item.selected).label, '关闭');
      } else {
        expect(subtitleText(tester), '');
        // 提示停在底部，会盖住字幕按钮，等它消失。
        await pumpUntil(
          tester,
          () => find.textContaining('加载失败').evaluate().isEmpty,
          reason: '提示消失',
        );
        // 每集只有 6 秒，等完提示快播完了，从头重新打开。
        await tester.pumpWidget(const SizedBox());
        await pumpPage(tester, '/video/api/play/b/1', start: Duration.zero);
        await pumpUntil(tester, playing, reason: '提示消失后重新打开');
      }
      expect(subtitlePrefs.values[sourceId], const SubtitleLabel('简体中文（GBK）'));

      // HLS 流自带的字幕轨：不交给 libmpv，由字幕层经代理会话取分片（#84）。这里是播放中途才选中：
      // 之前 libmpv 的路径下不再出现任何字幕。标签为 EXT-X-MEDIA 的 NAME。
      const hlsCues = {'HLS subtitle 1', 'HLS subtitle 2', 'HLS subtitle 3'};
      final seen = <String>{};
      bool sawHlsCue() {
        final t = subtitleText(tester);
        if (t.isNotEmpty) seen.add(t);
        return hlsCues.contains(t);
      }

      // 每集只有 6 秒，设备慢时前面几步就快播完了：重新打开一集，
      // 免得字幕还没取完就自动切到下一集，这次选择随之作废。
      await reopenFromStart(tester, '/video/api/play/b/1');
      await pumpUntil(tester, playing, reason: '选 HLS 字幕前重新打开');
      // 流自带的字幕轨比开始播放稍晚进菜单。
      const hlsLabel = 'HLS Chinese（内嵌）';
      await pumpUntil(
        tester,
        () => subtitleItems(tester).any((i) => i.label == hlsLabel),
        reason: '菜单里有 HLS 字幕轨',
      );
      await chooseSubtitle(tester, hlsLabel);
      // 菜单收起后才换：在那之前仍显示按记录自动选上的 GBK 字幕，不算进 seen。
      await pumpUntil(
        tester,
        () =>
            subtitleItems(tester).any((i) => i.selected && i.label == hlsLabel),
        reason: '已选中 HLS 字幕轨',
      );
      await pumpUntil(tester, sawHlsCue, reason: '中途选中 HLS 字幕轨后显示');
      expect(
        seen,
        everyElement(isIn(hlsCues)),
        reason: '文字不带下一分片的 WEBVTT / X-TIMESTAMP-MAP 行',
      );
      // 字幕边取边显示：看到第一条时其余分片可能还没取，全部取完后才记住选择。
      await pumpUntil(
        tester,
        () =>
            subtitlePrefs.values[sourceId] ==
            const SubtitleLabel('HLS Chinese'),
        reason: 'HLS 字幕轨取完并记住',
      );
      final paths = (await server.requests()).map((r) => r.path).toList();
      expect(paths, contains('/video/media/hls/sub.m3u8'));
      expect(paths, contains('/video/media/hls/sub0.vtt'));
      expect(
        subtitlePrefs.values[sourceId],
        const SubtitleLabel('HLS Chinese'),
      );

      // 播完自动下一集：按记住的标签自动选上新流的字幕轨，三条按顺序、各在自己的时间出现（#84 之前只出现第 3 条）。
      await pumpUntil(
        tester,
        () => currentEpisode(tester) == '第 2 集',
        reason: '自动下一集',
      );
      await pumpUntil(tester, playing, reason: '第 2 集开始播放');
      // 对齐：第 2 条在播放位置约 2 s 出现（忽略 X-TIMESTAMP-MAP 时提前 1.4 s）。
      // 不用秒表：慢的机器上看到「开始播放」时已经播了一段。
      final order = <String>[];
      final shownAt = <String, Duration>{};
      await pumpUntil(tester, () {
        final t = subtitleText(tester);
        if (t.isNotEmpty && (order.isEmpty || order.last != t)) {
          order.add(t);
          shownAt[t] = position(tester);
        }
        return t == 'HLS subtitle 3';
      }, reason: '下一集依次显示三条');
      expect(order, ['HLS subtitle 1', 'HLS subtitle 2', 'HLS subtitle 3']);
      debugPrint('字幕出现时的播放位置 $shownAt');
      expect(
        shownAt['HLS subtitle 2']!.inMilliseconds,
        inInclusiveRange(1900, 3000),
        reason: '$shownAt',
      );

      // 每集只有 6 秒，第三条出现时快播完了：重新打开一集，
      // 免得换字幕与清晰度的途中自动切到下一集，把打开的菜单关掉。
      await reopenFromStart(tester, '/video/api/play/b/1');
      await pumpUntil(tester, playing, reason: '重新打开后开始播放');

      // ASS：覆盖标签与绘图指令被去掉。
      await chooseSubtitle(tester, '日本語');
      await pumpUntil(
        tester,
        () => const {
          '一つ目, comma kept\nnext line',
          '二つ目 です',
          '三つ目',
        }.contains(subtitleText(tester)),
        reason: 'ASS 字幕',
      );
      expect(subtitleText(tester), isNot(contains('{')));
      expect(subtitleText(tester), isNot(contains('m 0 0')));

      // 换清晰度：外挂字幕保持。同样先重新打开，留够开菜单的时间。
      await reopenFromStart(tester, '/video/api/play/b/1');
      await pumpUntil(tester, playing, reason: '换清晰度前重新打开');
      await chooseSubtitle(tester, 'English');
      await chooseQuality(tester, '360p');
      await pumpUntil(tester, playing, reason: '360p 开始播放');
      await pumpUntil(
        tester,
        () => const {
          'Color bars & a tone',
          'Second part still',
          'Last part <end>',
        }.contains(subtitleText(tester)),
        reason: '换清晰度后仍显示 English',
      );
      expect(subtitlePrefs.values[sourceId], const SubtitleLabel('English'));
      await tester.pumpWidget(const SizedBox());

      // 重新打开另一集：按记住的标签选择。
      // 线路 A：需要 Referer 与 Cookie 的 AES-128 HLS。等到第二条字幕出现，确认确实在播放
      // （位置停在 0 时第一条字幕也会显示）。
      await pumpPage(tester, '/video/api/play/a/2');
      await pumpUntil(tester, playing, reason: '另一集开始播放');
      await pumpUntil(
        tester,
        () => subtitleText(tester) == 'Second part still',
        reason: '按记录选 English，且在播放',
      );
      expect(find.textContaining('播放出错'), findsNothing);

      // 页面内换集：仍按记录选 English。
      await tester.tap(find.text('第 3 集').last);
      await tester.pump();
      await pumpUntil(
        tester,
        () => currentEpisode(tester) == '第 3 集',
        reason: '换到第 3 集',
      );
      await pumpUntil(tester, playing, reason: '第 3 集开始播放');
      await pumpUntil(
        tester,
        () => subtitleText(tester) == 'Second part still',
        reason: '换集后仍显示 English，且在播放',
      );

      // 关闭字幕：不再显示，并记住。
      await chooseSubtitle(tester, '关闭');
      expect(subtitlePrefs.values[sourceId], const SubtitleOff());
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(subtitleText(tester), '', reason: '关闭后不显示字幕');
      }
      await tester.pumpWidget(const SizedBox());

      // 再次打开：按记录保持关闭。
      await pumpPage(tester, '/video/api/play/b/2');
      await pumpUntil(tester, playing, reason: '再次打开开始播放');
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(subtitleText(tester), '', reason: '记录为关闭');
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('字幕：声明式源的 content.subtitles（#53）', (tester) async {
      await pumpPage(
        tester,
        '/video/show/1/ep/1',
        source: declarativeId,
        item: '/video/show/1',
      );
      await pumpUntil(tester, playing, reason: '开始播放');

      // 没有记录：显示第一条外挂字幕（/video/protected/，需要清单的默认 Referer）。
      await pumpUntil(
        tester,
        () => subtitleText(tester).startsWith('第'),
        reason: '外挂字幕（简体中文）',
      );
      await chooseSubtitle(tester, 'English');
      await pumpUntil(
        tester,
        () => const {
          'Color bars & a tone',
          'Second part still',
          'Last part <end>',
        }.contains(subtitleText(tester)),
        reason: 'English',
      );
      expect(
        subtitlePrefs.values[declarativeId],
        const SubtitleLabel('English'),
      );
      await tester.pumpWidget(const SizedBox());
    });
  });
}
