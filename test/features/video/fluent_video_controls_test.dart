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
    StreamController<double> volumes, {
    Brightness brightness = Brightness.light,
  }) async {
    final requested = <double>[];
    final playback = FakePlayback(
      const VideoPlaybackState(duration: Duration(minutes: 10)),
    );
    await tester.pumpWidget(
      MaterialApp(
        // 浮层画在 Navigator 的 Overlay 里，主题要包在 Navigator 外面。
        builder: (context, child) => AppPlatformStyleScope(
          style: AppPlatformStyle.fluent,
          child: f.FluentTheme(
            data: f.FluentThemeData(brightness: brightness),
            child: child!,
          ),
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

  testWidgets('视频控件随 Fluent 主题使用浅色浮层或深色 Acrylic', (tester) async {
    final volumes = StreamController<double>.broadcast();
    addTearDown(volumes.close);
    await pumpControls(tester, volumes);
    final bar = find.byWidgetPredicate(
      (w) =>
          w is DecoratedBox &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color ==
              const Color.fromRGBO(249, 249, 249, .92),
    );
    final decoration =
        tester.widget<DecoratedBox>(bar).decoration as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(8));
    final shadow = decoration.boxShadow!.single;
    expect(shadow.blurRadius, 24);
    expect(shadow.offset, const Offset(0, 8));
    expect(shadow.color.a, closeTo(.25, .002));
    final bounds = tester.getRect(find.byType(FluentVideoControls));
    expect(tester.getRect(bar).left - bounds.left, 16);
    expect(bounds.right - tester.getRect(bar).right, 16);
    expect(bounds.bottom - tester.getRect(bar).bottom, 16);
    final time = find.text('10:00');
    final theme = f.FluentTheme.of(tester.element(time));
    expect(
      tester.widget<Text>(time).style?.color,
      theme.resources.textFillColorPrimary,
    );
    final play = find.byType(f.FilledButton);
    expect(tester.getSize(play), const Size.square(40));
    expect(
      tester.widget<f.FilledButton>(play).style?.shape?.resolve({}),
      const CircleBorder(),
    );

    await pumpControls(tester, volumes, brightness: Brightness.dark);
    expect(bar, findsNothing);
    expect(find.byType(f.Acrylic), findsOneWidget);
    expect(
      tester.widget<Text>(time).style?.color,
      const f.ResourceDictionary.dark().textFillColorPrimary,
    );
    await tester.pumpWidget(const SizedBox());
  });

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
