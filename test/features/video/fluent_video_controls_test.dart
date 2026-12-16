import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:fluentui_system_icons/fluentui_system_icons.dart' as fsi;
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
    List<Widget> options = const [],
    bool? fullscreen,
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
            options: options,
            fullscreen: fullscreen,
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

  testWidgets('控件卡片照画板：内边距 10/16/8，按钮为无边框的 subtle 按钮', (tester) async {
    final volumes = StreamController<double>.broadcast();
    addTearDown(volumes.close);
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpControls(
      tester,
      volumes,
      options: [
        AppMenuButton<double>(
          tooltip: '倍速',
          onSelected: (_) {},
          items: const [AppMenuItem(value: 1.0, selected: true, label: '1.0×')],
          child: const Text('1.0×'),
        ),
      ],
    );
    final surface = tester.widget<Padding>(
      find.byKey(const ValueKey('fluent-video-controls-surface')),
    );
    expect(surface.padding, const EdgeInsets.fromLTRB(16, 10, 16, 8));

    // 倍速是文字按钮：静止时透明、无边框，高 32、左右内边距 10。
    final rate = find.ancestor(
      of: find.text('1.0×'),
      matching: find.byType(f.Button),
    );
    final rateStyle = f.ButtonTheme.of(tester.element(rate))
        .defaultButtonStyle!;
    expect(rateStyle.backgroundColor!.resolve({})!.a, 0);
    final rateShape = rateStyle.shape!.resolve({})! as RoundedRectangleBorder;
    expect(rateShape.side, BorderSide.none);
    expect(tester.getSize(rate).height, closeTo(32, 1));
    expect(
      tester.getRect(find.text('1.0×')).left - tester.getRect(rate).left,
      10,
    );

    // 图标按钮宽 40、高 32，图标是 Segoe Fluent 字形（同 MediaTransportControls）。
    for (final icon in [
      fsi.FluentIcons.previous_16_filled,
      fsi.FluentIcons.next_16_filled,
      f.WindowsIcons.volume3,
      f.WindowsIcons.full_screen,
    ]) {
      final button = find.ancestor(
        of: find.byIcon(icon),
        matching: find.byType(f.IconButton),
      );
      expect(tester.getSize(button), const Size(40, 32));
    }
  });

  testWidgets('全屏时全屏按钮换成退出全屏（BackToWindow）', (tester) async {
    final volumes = StreamController<double>.broadcast();
    addTearDown(volumes.close);
    await pumpControls(tester, volumes, fullscreen: true);
    expect(find.byIcon(f.WindowsIcons.back_to_window), findsOneWidget);
    expect(find.byIcon(f.WindowsIcons.full_screen), findsNothing);
    expect(
      find.byWidgetPredicate((w) => w is AppIconButton && w.label == '退出全屏'),
      findsOneWidget,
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
    // 照 WinUI MediaTransportControls 的音量浮出层：只包住滑块，不拉满高度。
    final flyout = tester.getRect(find.byType(f.FlyoutContent));
    expect(flyout.height, lessThan(80));

    await tester.pumpWidget(const SizedBox());
  });
}
