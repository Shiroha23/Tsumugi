import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/player/fluent_video_controls.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import 'video_touch_controls_test.dart' show FakePlayback;

void main() {
  Future<List<double>> pumpControls(
    WidgetTester tester,
    StreamController<double> volumes,
  ) async {
    final requested = <double>[];
    final playback = FakePlayback(
      const VideoPlaybackState(duration: Duration(minutes: 10)),
    );
    await tester.pumpWidget(
      MaterialApp(
        // 浮层画在 Navigator 的 Overlay 里，主题要包在 Navigator 外面。
        builder: (context, child) => AppPlatformStyleScope(
          style: AppPlatformStyle.fluent,
          child: f.FluentTheme(data: f.FluentThemeData(), child: child!),
        ),
        home: Scaffold(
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
    );
    await tester.pump();
    return requested;
  }

  testWidgets('音量快捷键以最新音量为基准累加', (tester) async {
    final volumes = StreamController<double>.broadcast();
    addTearDown(volumes.close);
    final requested = await pumpControls(tester, volumes);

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

  testWidgets('音量浮层打开时显示最新音量', (tester) async {
    final volumes = StreamController<double>.broadcast();
    addTearDown(volumes.close);
    await pumpControls(tester, volumes);

    // 浮层关闭时用键盘调过音量，播放器还没回报。
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.tap(
      find.byWidgetPredicate((w) => w is AppIconButton && w.label == '音量'),
    );
    await tester.pumpAndSettle();
    final slider = find.byWidgetPredicate(
      (w) => w is AppSlider && w.semanticLabel == '音量',
    );
    expect(tester.widget<AppSlider>(slider).value, 55);

    await tester.pumpWidget(const SizedBox());
  });
}
