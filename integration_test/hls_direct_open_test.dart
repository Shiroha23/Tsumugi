// #49 的观察：不经 openVideo 的“暂停打开 → 等视频输出 → 重新打开”，直接 player.open(HLS) 时是否跳到结尾
// （Android 上 media_kit 的视频输出初始化与 HLS 解复用器初始化冲突，6 s 的素材约 0.4 s 就“播放完成”；
// architecture §6.4.2、§6.4.6 第 2 项）。只记录现象（每次的用时与开始位置打印到日志），断言只要求播放能完成，
// 现象变化不使测试失败；播放页仍走 openVideo。
//
//   flutter test integration_test/hls_direct_open_test.dart -d <设备 / 模拟器> --dart-define=TSUMUGI_MOCK_SERVER=127.0.0.1:8081

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/network/media/media_proxy.dart';
import 'package:tsumugi/core/network/source_http_client.dart';
import 'package:tsumugi/shared/video/player_options.dart';

import 'test_mock.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  for (final (name, path) in [
    ('master', '/video/media/hls/master.m3u8'),
    ('index', '/video/media/hls/index.m3u8'),
  ]) {
    testWidgets('直接打开 HLS（不重新打开）：$name', (tester) async {
      final server = await TestMock.start();
      final client = DioSourceHttpClient(
        SourceNetworkConfig(
          sourceId: 'com.example.video',
          baseUrl: Uri.parse('http://video.example.com'),
          timeout: const Duration(seconds: 5),
        ),
        adapter: server.adapter(),
      );
      final proxy = await MediaProxy.start(log: (m) {});
      final results = <String>[];
      try {
        for (var i = 1; i <= 3; i++) {
          final player = createVideoPlayer();
          final controller = createVideoController(player);
          try {
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(body: Video(controller: controller)),
              ),
            );
            await hardenVideoPlayer(player);
            final session = proxy.open(
              client: client,
              url: Uri.parse('http://video.example.com$path'),
            );
            final completed = player.stream.completed.firstWhere((c) => c);
            final watch = Stopwatch()..start();
            await player.open(Media(session.url.toString()));
            await completed.timeout(const Duration(seconds: 30));
            watch.stop();
            final line =
                '#$i elapsed=${watch.elapsedMilliseconds}ms '
                'duration=${player.state.duration.inMilliseconds}ms '
                'videoId=${controller.id.value}';
            results.add(line);
            debugPrint('[#49 $name] $line');
            session.close();
          } finally {
            await player.dispose();
            await tester.pumpWidget(const SizedBox());
          }
        }
      } finally {
        await proxy.close();
        client.close();
        await server.close();
      }
      // 汇总一行，便于在 CI 日志中查找。
      debugPrint('[#49 $name] ${results.join(' | ')}');
      expect(results, hasLength(3));
    });
  }
}
