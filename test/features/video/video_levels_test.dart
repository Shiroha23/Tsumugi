import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/player/video_levels.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../../shot_fonts.dart';
import '../../tooltip_finder.dart';
import 'video_touch_controls_test.dart' show FakePlayback;

const _shotDir = String.fromEnvironment('SHOT_DIR');

class _FakeLevels implements VideoLevels {
  final values = <VideoLevel, double?>{
    VideoLevel.brightness: 0.5,
    VideoLevel.volume: 0.5,
  };
  final writes = <(VideoLevel, double)>[];

  @override
  Future<double?> read(VideoLevel level) async => values[level];

  @override
  Future<void> write(VideoLevel level, double value) async {
    writes.add((level, value));
    values[level] = value;
  }

  @override
  Future<void> reset() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadShotFonts);
  const indicator = ValueKey('video-level-indicator');
  const size = Size(800, 400);

  Future<(FakePlayback, _FakeLevels)> pump(
    WidgetTester tester, {
    bool fullscreen = true,
    bool loading = false,
    AppPlatformStyle style = AppPlatformStyle.material,
    FakePlayback? playback,
    _FakeLevels? levels,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    playback ??= FakePlayback(
      const VideoPlaybackState(
        position: Duration(minutes: 1),
        duration: Duration(minutes: 10),
        playing: true,
      ),
    );
    levels ??= _FakeLevels();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: AppPlatformStyleScope(
          style: style,
          child: ColoredBox(
            color: const Color(0xFF5B7C99),
            child: VideoTouchControls(
              playback: playback,
              levels: levels,
              loading: loading,
              fullscreen: fullscreen,
              title: '作品',
              onToggleFullscreen: () {},
              onBack: () {},
            ),
          ),
        ),
      ),
    );
    return (playback, levels);
  }

  /// 按下并越过判定距离；返回时起始值已读到。
  Future<TestGesture> start(WidgetTester tester, Offset at) async {
    final gesture = await tester.startGesture(at);
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    await tester.pump();
    return gesture;
  }

  testWidgets('左半边调亮度、右半边调音量，按画面高度换算并停在 0–100%', (tester) async {
    final (playback, levels) = await pump(tester);
    for (final (x, level) in [
      (200.0, VideoLevel.brightness),
      (600.0, VideoLevel.volume),
    ]) {
      levels.writes.clear();
      final gesture = await start(tester, Offset(x, 200));
      await gesture.moveBy(const Offset(0, -100));
      await tester.pump();
      expect(find.byKey(indicator), findsOneWidget);
      expect(levels.writes.last, (level, 0.75));

      // 到顶后往回滑立刻变小。
      await gesture.moveBy(const Offset(0, -900));
      expect(levels.writes.last, (level, 1.0));
      await gesture.moveBy(const Offset(0, 40));
      expect(levels.writes.last, (level, 0.9));
      await gesture.moveBy(const Offset(0, 900));
      expect(levels.writes.last, (level, 0.0));

      // 不到 1% 的移动不重复发。
      final count = levels.writes.length;
      await gesture.moveBy(const Offset(0, -1));
      expect(levels.writes, hasLength(count));

      await gesture.up();
      await tester.pump();
      expect(find.byKey(indicator), findsNothing);
    }
    expect(playback.calls, isEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('不全屏、加载中、从上下边缘开始、设备不能调时都不起作用', (tester) async {
    Future<void> expectIgnored(_FakeLevels levels, Offset at) async {
      final gesture = await start(tester, at);
      await gesture.moveBy(const Offset(0, -60));
      await tester.pump();
      expect(find.byKey(indicator), findsNothing);
      expect(levels.writes, isEmpty);
      await gesture.up();
      await tester.pump(const Duration(seconds: 1));
    }

    const middle = Offset(200, 200);
    var (_, levels) = await pump(tester, fullscreen: false);
    await expectIgnored(levels, middle);
    (_, levels) = await pump(tester, loading: true);
    await expectIgnored(levels, middle);
    (_, levels) = await pump(tester);
    await expectIgnored(levels, const Offset(200, 20));
    await expectIgnored(levels, const Offset(200, 380));
    levels.values[VideoLevel.brightness] = null;
    await expectIgnored(levels, middle);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('横向拖动仍是定位；调节中退出全屏时提示消失', (tester) async {
    final (playback, levels) = await pump(tester);
    final seek = await tester.startGesture(const Offset(200, 200));
    await seek.moveBy(const Offset(30, 0));
    await seek.moveBy(const Offset(80, 60));
    await seek.up();
    await tester.pump();
    expect(playback.seeks, hasLength(1));
    expect(levels.writes, isEmpty);

    final gesture = await start(tester, const Offset(200, 200));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(find.byKey(indicator), findsOneWidget);
    await pump(tester, fullscreen: false, playback: playback, levels: levels);
    expect(find.byKey(indicator), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  for (final style in [AppPlatformStyle.material, AppPlatformStyle.cupertino]) {
    testWidgets('调节时控件让开，松手后恢复（${style.name}）', (tester) async {
      await pump(tester, style: style);
      await tester.pumpAndSettle();
      bool shown() => findTooltip('暂停').hitTestable().evaluate().isNotEmpty;
      expect(shown(), isTrue);
      final cupertino = style == AppPlatformStyle.cupertino;
      final gesture = await start(tester, Offset(cupertino ? 200 : 600, 250));
      await gesture.moveBy(const Offset(0, -60));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(shown(), isFalse);
      if (_shotDir.isNotEmpty) {
        await tester.runAsync(() async {
          final layer =
              tester.binding.renderViews.first.debugLayer! as OffsetLayer;
          final image = await layer.toImage(Offset.zero & size);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$_shotDir/${style.name}.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(shown(), isTrue);
      await tester.pumpAndSettle(const Duration(seconds: 4));
    });
  }

  test('原生通道的参数；没有实现或出错时不抛出', () async {
    const channel = MethodChannel('io.github.tsumugi/video_levels');
    const levels = PlatformVideoLevels();
    expect(await levels.read(VideoLevel.volume), isNull);
    await levels.write(VideoLevel.volume, 1);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final calls = <(String, Object?)>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add((call.method, call.arguments));
      return call.method == 'read' ? 0.4 : null;
    });
    expect(await levels.read(VideoLevel.brightness), 0.4);
    await levels.write(VideoLevel.volume, 0.6);
    await levels.reset();
    expect(calls[0], ('read', 'brightness'));
    expect(calls[1].$1, 'write');
    expect(calls[1].$2, {'level': 'volume', 'value': 0.6});
    expect(calls[2], ('reset', null));

    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'x'),
    );
    expect(await levels.read(VideoLevel.volume), isNull);
    await levels.write(VideoLevel.volume, 1);
    await levels.reset();
  });
}
