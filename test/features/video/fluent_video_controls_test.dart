import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/player/fluent_video_controls.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import 'video_touch_controls_test.dart' show FakePlayback;

void main() {
  testWidgets('音量快捷键以最新音量为基准累加', (tester) async {
    final volumes = StreamController<double>.broadcast();
    addTearDown(volumes.close);
    final requested = <double>[];
    final playback = FakePlayback(
      const VideoPlaybackState(duration: Duration(minutes: 10)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AppPlatformStyleScope(
          style: AppPlatformStyle.fluent,
          child: f.FluentTheme(
            data: f.FluentThemeData(),
            child: Scaffold(
              body: FluentVideoControls(
                playback: playback,
                onPlayPause: () {},
                onFullscreen: () {},
                // 播放器异步回报音量，这里不立即回传，模拟连续按键。
                onVolume: requested.add,
                volume: 50,
                volumeChanges: volumes.stream,
                options: const [],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(requested, [55, 60]);

    // 用滑块等其他方式改了音量后，快捷键从新值继续，而不是跳回构建时的 50。
    volumes.add(20);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(requested.last, 15);

    await tester.pumpWidget(const SizedBox());
  });
}
