import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';

import '../../tooltip_finder.dart';

class FakePlayback extends ValueNotifier<VideoPlaybackState>
    implements VideoPlayback {
  FakePlayback(super.value);

  final calls = <String>[];
  final seeks = <Duration>[];

  @override
  Future<void> play() async {
    calls.add('play');
    value = value.copyWith(playing: true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    value = value.copyWith(playing: false);
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek');
    seeks.add(position);
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setRate(double rate) async {
    calls.add('rate $rate');
    value = value.copyWith(rate: rate);
  }
}

void main() {
  const area = ValueKey('video-gesture-area');

  Future<(FakePlayback, List<String>)> pump(
    WidgetTester tester, {
    bool playing = true,
    Duration position = const Duration(minutes: 1),
    Duration duration = const Duration(minutes: 10),
    bool loading = false,
    bool fullscreen = false,
  }) async {
    // 安卓的外观见 test/app/android_video_test.dart。
    final playback = FakePlayback(
      VideoPlaybackState(
        position: position,
        duration: duration,
        playing: playing,
      ),
    );
    final events = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Center(
          child: SizedBox(
            width: 800,
            height: 450,
            child: VideoTouchControls(
              playback: playback,
              loading: loading,
              fullscreen: fullscreen,
              title: '第 1 集',
              onToggleFullscreen: () => events.add('fullscreen'),
              onBack: () => events.add('back'),
            ),
          ),
        ),
      ),
    );
    return (playback, events);
  }

  /// 控件显示时能点到；隐藏时点不到（淡入淡出见 cupertino_media_test.dart）。
  bool shown(WidgetTester tester, String label) =>
      findTooltip(label).hitTestable().evaluate().isNotEmpty;

  /// 画面上空着的地方：中央是播放键。
  Offset empty(WidgetTester tester) =>
      tester.getTopLeft(find.byKey(area)) + const Offset(40, 100);

  /// 单击：等过双击判定时间。
  Future<void> tap(WidgetTester tester) async {
    await tester.tapAt(empty(tester));
    await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 50));
  }

  Future<void> doubleTap(WidgetTester tester) async {
    await tester.tapAt(empty(tester));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(empty(tester));
    await tester.pumpAndSettle();
  }

  test('formatVideoTime', () {
    expect(formatVideoTime(Duration.zero), '0:00');
    expect(formatVideoTime(const Duration(seconds: 65)), '1:05');
    expect(formatVideoTime(const Duration(hours: 1, seconds: 5)), '1:00:05');
    expect(formatVideoTime(const Duration(seconds: -3)), '0:00');
  });

  testWidgets('单击显示 / 隐藏控件；播放中 3 s 后自动隐藏', (tester) async {
    await pump(tester);
    expect(shown(tester, '全屏'), isTrue);

    await tap(tester);
    expect(shown(tester, '全屏'), isFalse);

    await tap(tester);
    expect(shown(tester, '全屏'), isTrue);

    await tester.pump(const Duration(seconds: 3));
    expect(shown(tester, '全屏'), isFalse);
  });

  testWidgets('暂停时控件不自动隐藏', (tester) async {
    await pump(tester, playing: false);
    await tester.pump(const Duration(seconds: 5));
    expect(shown(tester, '全屏'), isTrue);
  });

  testWidgets('双击播放 / 暂停，不切换控件显示', (tester) async {
    final (playback, _) = await pump(tester);
    await doubleTap(tester);
    expect(playback.calls, ['pause']);
    expect(shown(tester, '全屏'), isTrue);

    await doubleTap(tester);
    expect(playback.calls, ['pause', 'play']);
  });

  testWidgets('横向拖动显示目标时间，松手才定位', (tester) async {
    final (playback, _) = await pump(tester);
    final g = await tester.startGesture(empty(tester));
    await g.moveBy(const Offset(30, 0)); // 越过拖动判定
    await tester.pump();
    await g.moveBy(const Offset(400, 0)); // 半个宽度 = 45 s
    await tester.pump();

    final indicator = find.byKey(const ValueKey('video-seek-indicator'));
    expect(indicator, findsOneWidget);
    final text = tester
        .widget<Text>(
          find.descendant(of: indicator, matching: find.byType(Text)),
        )
        .data!;
    expect(text, endsWith(' / 10:00'));
    expect(playback.seeks, isEmpty);

    await g.up();
    await tester.pump();
    expect(indicator, findsNothing);
    expect(playback.seeks, hasLength(1));
    final target = playback.seeks.single;
    // 1:00 + 约 45 s（越过判定的那段可能不计入）。
    expect(target, greaterThan(const Duration(seconds: 100)));
    expect(target, lessThanOrEqualTo(const Duration(seconds: 108)));
    expect(text, startsWith(formatVideoTime(target)));
    await tester.pumpAndSettle();
  });

  testWidgets('横向拖动不超出 [0, 时长]', (tester) async {
    final (playback, _) = await pump(
      tester,
      position: const Duration(seconds: 50),
      duration: const Duration(minutes: 1),
    );
    await tester.dragFrom(empty(tester), const Offset(2000, 0));
    await tester.pump();
    expect(playback.seeks.single, const Duration(minutes: 1));

    await tester.dragFrom(empty(tester), const Offset(-2000, 0));
    await tester.pump();
    expect(playback.seeks.last, Duration.zero);
    await tester.pumpAndSettle();
  });

  testWidgets('没有时长（直播）时横向拖动不定位', (tester) async {
    final (playback, _) = await pump(tester, duration: Duration.zero);
    await tester.dragFrom(empty(tester), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(playback.seeks, isEmpty);
    expect(find.byKey(const ValueKey('video-seek-indicator')), findsNothing);
  });

  testWidgets('长按临时 2 倍速，松手恢复', (tester) async {
    final (playback, _) = await pump(tester);
    final g = await tester.startGesture(empty(tester));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    expect(playback.value.rate, 2);
    expect(find.text('2x 倍速中'), findsOneWidget);

    await g.up();
    await tester.pump();
    expect(playback.value.rate, 1);
    expect(find.text('2x 倍速中'), findsNothing);
    expect(playback.calls, ['rate 2.0', 'rate 1.0']);
  });

  testWidgets('暂停时长按不改倍速', (tester) async {
    final (playback, _) = await pump(tester, playing: false);
    await tester.longPressAt(empty(tester));
    await tester.pump();
    expect(playback.calls, isEmpty);
  });

  testWidgets('底栏：播放 / 暂停、全屏按钮', (tester) async {
    final (playback, events) = await pump(tester);
    expect(find.text('1:00'), findsOneWidget);
    expect(find.text('-9:00'), findsOneWidget, reason: '剩余时间');

    await tester.tap(findTooltip('暂停'));
    await tester.pump();
    expect(playback.calls, ['pause']);
    expect(findTooltip('播放'), findsOneWidget);

    await tester.tap(findTooltip('全屏'));
    await tester.pump();
    expect(events, ['fullscreen']);
    // 非全屏时没有顶栏。
    expect(find.text('第 1 集'), findsNothing);
  });

  testWidgets('全屏：左上角关闭退出，控件条里没有全屏按钮', (tester) async {
    final (_, events) = await pump(tester, fullscreen: true);
    expect(find.text('第 1 集'), findsOneWidget);
    expect(findTooltip('全屏'), findsNothing);
    await tester.tap(findTooltip('退出全屏'));
    await tester.pump();
    expect(events, ['back']);
  });

  testWidgets('加载中不响应手势、不显示底栏；全屏时仍可返回', (tester) async {
    final (playback, events) = await pump(
      tester,
      loading: true,
      fullscreen: true,
    );
    expect(findTooltip('全屏'), findsNothing);
    expect(findTooltip('退出全屏'), findsOneWidget); // 顶栏返回

    await doubleTap(tester);
    await tester.dragFrom(empty(tester), const Offset(300, 0));
    await tester.longPressAt(empty(tester));
    await tester.pump();
    expect(playback.calls, isEmpty);

    await tester.tap(findTooltip('退出全屏'));
    expect(events, ['back']);
  });
}
