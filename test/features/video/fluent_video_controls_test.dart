import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:fluentui_system_icons/fluentui_system_icons.dart' as fsi;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/video/player/fluent_video_controls.dart';
import 'package:tsumugi/features/video/player/video_menu.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import 'video_touch_controls_test.dart' show FakePlayback;

void main() {
  Future<List<double>> pumpControls(
    WidgetTester tester,
    StreamController<double> volumes, {
    Brightness brightness = Brightness.light,
    List<VideoMenu> menus = const [],
    bool highContrast = false,
    bool? fullscreen,
    bool playing = false,
  }) async {
    final requested = <double>[];
    final playback = FakePlayback(
      VideoPlaybackState(
        duration: const Duration(minutes: 10),
        playing: playing,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        // 浮层画在 Navigator 的 Overlay 里，主题要包在 Navigator 外面。
        builder: (context, child) => AppPlatformStyleScope(
          style: AppPlatformStyle.fluent,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(highContrast: highContrast),
            child: f.FluentTheme(
              data: buildFluentTheme(brightness, null, highContrast),
              child: child!,
            ),
          ),
        ),
        home: Scaffold(
          body: RepaintBoundary(
            key: const ValueKey('controls-on-white'),
            child: ColoredBox(
              color: Colors.white,
              child: FluentVideoControls(
                playback: playback,
                onPlayPause: () {},
                onFullscreen: () {},
                // 播放器异步回报音量，这里不立即回传，模拟连续按键。
                onVolume: requested.add,
                volume: 50,
                volumeChanges: volumes.stream,
                menus: menus,
                fullscreen: fullscreen,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return requested;
  }

  Finder icon(IconData data) =>
      find.ancestor(of: find.byIcon(data), matching: find.byType(f.IconButton));
  final scrim = find.byKey(const ValueKey('fluent-video-controls-scrim'));

  testWidgets('压暗从下往上平滑淡出，没有硬边', (tester) async {
    final volumes = StreamController<double>.broadcast();
    addTearDown(volumes.close);
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpControls(tester, volumes);
    // 亮的画面上才看得出边界。最左一列没有按钮和进度条。
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('controls-on-white')),
    );
    final column = (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData();
      final values = [
        for (var y = 0; y < image.height; y++)
          data!.getUint8((y * image.width + 2) * 4),
      ];
      image.dispose();
      return values;
    }))!;
    expect(column[800 - 165], 255);
    expect(column[800 - 80], closeTo(255 * .45, 3));
    expect(column[799], closeTo(255 * .25, 3));
    for (var y = 800 - 165; y < 799; y++) {
      expect((column[y] - column[y + 1]).abs(), lessThanOrEqualTo(4));
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('${brightness.name}：贴底、没有卡片，用深色主题', (tester) async {
      final volumes = StreamController<double>.broadcast();
      addTearDown(volumes.close);
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpControls(
        tester,
        volumes,
        brightness: brightness,
        menus: [
          VideoMenu(
            label: '倍速',
            text: '1.0×',
            items: [AppMenuItem(value: () {}, label: '1.0×', selected: true)],
          ),
        ],
      );
      expect(
        tester.getRect(scrim),
        const Rect.fromLTWH(0, 800 - 160, 1200, 160),
      );
      final gradient =
          (tester.widget<DecoratedBox>(scrim).decoration as BoxDecoration)
                  .gradient!
              as LinearGradient;
      expect(gradient.stops, [0, .5, 1]);
      expect(gradient.colors.map((c) => c.a), [
        closeTo(.75, .003),
        closeTo(.55, .003),
        0,
      ]);
      expect(find.byType(f.Acrylic), findsNothing);

      // 进度条控件高 32，轨道离画面边 20。
      final slider = find.byType(AppSlider);
      expect(tester.getSize(slider).height, 32);
      final track = tester.getRect(find.byType(Slider));
      expect((track.left + 10, track.right - 10), (20, 1180));

      // 按钮 40，左右 12、下 8；播放图标 20，其余 16。
      final play = tester.getRect(icon(fsi.FluentIcons.play_20_filled));
      expect(play, const Rect.fromLTWH(12, 800 - 8 - 40, 40, 40));
      expect(
        tester.getSize(find.byIcon(fsi.FluentIcons.play_20_filled)).width,
        20,
      );
      var left = play.right;
      for (final data in [
        fsi.FluentIcons.previous_16_filled,
        fsi.FluentIcons.next_16_filled,
        f.WindowsIcons.volume3,
      ]) {
        final rect = tester.getRect(icon(data));
        expect((rect.left, rect.size), (left, const Size.square(40)));
        expect(tester.getSize(find.byIcon(data)), const Size.square(16));
        left = rect.right;
      }
      final full = tester.getRect(icon(f.WindowsIcons.full_screen));
      expect((full.right, full.size), (1188, const Size.square(40)));

      final time = find.text('0:00 / 10:00');
      expect(
        tester.widget<Text>(time).style?.color,
        const f.ResourceDictionary.dark().textFillColorPrimary,
      );

      // 倍速是文字按钮：静止时透明、无边框，高 40、左右内边距 10。
      final rate = find.ancestor(
        of: find.text('1.0×'),
        matching: find.byType(f.Button),
      );
      final style = f.ButtonTheme.of(tester.element(rate)).defaultButtonStyle!;
      expect(style.backgroundColor!.resolve({})!.a, 0);
      expect(
        (style.shape!.resolve({})! as RoundedRectangleBorder).side,
        BorderSide.none,
      );
      expect(tester.getSize(rate).height, 40);
      expect(
        tester.getRect(find.text('1.0×')).left - tester.getRect(rate).left,
        10,
      );
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('高对比度：控件后面是系统窗口色的实底', (tester) async {
    final volumes = StreamController<double>.broadcast();
    addTearDown(volumes.close);
    await pumpControls(tester, volumes, highContrast: true);
    expect(
      (tester.widget<DecoratedBox>(scrim).decoration as BoxDecoration).color,
      Colors.white,
    );
    expect(
      tester.getRect(scrim),
      tester.getRect(
        find.byKey(const ValueKey('fluent-video-controls-surface')),
      ),
    );
    expect(tester.getSize(scrim).height, FluentVideoControls.height);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('画面窄于 640：字幕、清晰度、倍速收进「更多」', (tester) async {
    final volumes = StreamController<double>.broadcast();
    addTearDown(volumes.close);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final picked = <String>[];
    final menus = [
      for (final (label, text) in [('清晰度', '720P'), ('倍速', '1.0×')])
        VideoMenu(
          label: label,
          text: text,
          items: [
            for (final choice in ['甲', '乙'])
              AppMenuItem(
                value: () => picked.add('$label$choice'),
                label: choice,
              ),
          ],
        ),
    ];
    await tester.binding.setSurfaceSize(const Size(640, 480));
    await pumpControls(tester, volumes, menus: menus);
    expect(find.text('720P'), findsOneWidget);
    expect(icon(f.WindowsIcons.more), findsNothing);
    await tester.binding.setSurfaceSize(const Size(639, 480));
    await tester.pumpAndSettle();
    expect(find.text('720P'), findsNothing);
    await tester.tap(icon(f.WindowsIcons.more));
    await tester.pumpAndSettle();
    expect(find.text('清晰度 · 720P'), findsOneWidget);
    await tester.tap(find.text('倍速 · 1.0×'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('乙'));
    await tester.pumpAndSettle();
    expect(picked, ['倍速乙']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('浅色模式下菜单与音量也是深色', (tester) async {
    final volumes = StreamController<double>.broadcast();
    addTearDown(volumes.close);
    await pumpControls(
      tester,
      volumes,
      menus: [
        VideoMenu(
          label: '倍速',
          text: '1.0×',
          items: [AppMenuItem(value: () {}, label: '1.5×')],
        ),
      ],
    );
    Brightness brightnessOf(Finder finder) =>
        f.FluentTheme.of(tester.element(finder)).brightness;
    await tester.tap(find.text('1.0×'));
    await tester.pumpAndSettle();
    expect(brightnessOf(find.text('1.5×')), Brightness.dark);
    await tester.tap(find.text('1.5×'));
    await tester.pumpAndSettle();
    await tester.tap(icon(f.WindowsIcons.volume3));
    await tester.pumpAndSettle();
    expect(brightnessOf(find.byType(f.FlyoutContent)), Brightness.dark);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (label, current, choice, data) in [
    ('清晰度', '720P', '1080P', null),
    ('倍速', '1.0×', '1.5×', null),
    ('字幕', '中文', '关闭', Icons.subtitles),
  ]) {
    testWidgets('播放时$label菜单打开超过 3 秒，控件和鼠标仍可用', (tester) async {
      final volumes = StreamController<double>.broadcast();
      addTearDown(volumes.close);
      String? selected;
      await pumpControls(
        tester,
        volumes,
        playing: true,
        menus: [
          VideoMenu(
            label: label,
            icon: data,
            text: current,
            items: [AppMenuItem(value: () => selected = choice, label: choice)],
          ),
        ],
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      final video = tester.getCenter(find.byType(FluentVideoControls));
      await mouse.addPointer(location: video);
      addTearDown(mouse.removePointer);
      await tester.pumpAndSettle();

      Future<void> click(Offset position) async {
        await mouse.moveTo(position);
        await tester.pump();
        await mouse.down(position);
        await mouse.up();
        await tester.pumpAndSettle();
      }

      final pause = icon(fsi.FluentIcons.pause_20_filled);
      final play = pause.hitTestable();
      MouseCursor? cursor() =>
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
      final trigger = find
          .byWidgetPredicate(
            (w) => w is AppMenuButton<VoidCallback> && w.tooltip == label,
          )
          .hitTestable();
      expect(trigger, findsOneWidget);
      await click(tester.getCenter(trigger));
      final item = find.text(choice);
      expect(item, findsOneWidget);
      await mouse.moveTo(tester.getCenter(item));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      final region = find
          .descendant(
            of: find.byType(FluentVideoControls),
            matching: find.byType(MouseRegion),
          )
          .first;
      expect(tester.widget<MouseRegion>(region).cursor, MouseCursor.defer);
      expect(cursor(), isNot(SystemMouseCursors.none));
      final pointerGate = find
          .ancestor(of: pause, matching: find.byType(IgnorePointer))
          .first;
      expect(tester.widget<IgnorePointer>(pointerGate).ignoring, isFalse);
      final card = find
          .ancestor(
            of: find.byKey(const ValueKey('fluent-video-controls-surface')),
            matching: find.byType(Opacity),
          )
          .first;
      expect(tester.widget<Opacity>(card).opacity, 1);

      await click(tester.getCenter(item));
      expect(selected, choice);
      expect(play, findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(play, findsNothing);
      expect(cursor(), SystemMouseCursors.none);
      await tester.pumpWidget(const SizedBox());
    });
  }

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
