// Windows 画中画小窗（docs/design/windows.md §5.9「画中画小窗」）：控件、动画，以及与播放页的切换。
// ignore_for_file: invalid_use_of_protected_member
import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:fluentui_system_icons/fluentui_system_icons.dart' as fsi;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/core/subtitle/subtitle_parser.dart';
import 'package:tsumugi/core/text/app_text.dart';
import 'package:tsumugi/features/search/search_page.dart';
import 'package:tsumugi/features/video/player/fluent_pip_controls.dart';
import 'package:tsumugi/features/video/player/fluent_video_controls.dart';
import 'package:tsumugi/features/video/player/video_episode_panel.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_subtitles.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/l10n/l10n.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/ui/window_fullscreen.dart';
import 'package:tsumugi/shared/ui/window_pip.dart';
import 'package:tsumugi/sources/model/content.dart';
import 'package:tsumugi/sources/source.dart';

import '../../app/android_test_host.dart' show shot;
import '../../shot_fonts.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';
import 'video_page_app.dart';
import 'video_page_host.dart';
import 'video_touch_controls_test.dart' show FakePlayback;

const _small = Size(420, 236);

void main() {
  setUpAll(loadShotFonts);

  group('小窗控件', () {
    late FakePlayback playback;
    late List<String> events;

    Future<void> pump(
      WidgetTester tester, {
      Size size = _small,
      Brightness brightness = Brightness.light,
      Locale locale = const Locale('zh'),
      bool playing = true,
      bool loading = false,
      bool reduce = false,
      bool contrast = false,
      PipNotice? notice,
    }) async {
      events = [];
      playback = FakePlayback(
        VideoPlaybackState(
          duration: const Duration(minutes: 10),
          position: const Duration(minutes: 1),
          playing: playing,
        ),
      );
      final cues = ValueNotifier([
        const SubtitleCue(Duration.zero, Duration(minutes: 1), '「到山顶就能看见海了。」'),
      ]);
      addTearDown(cues.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        f.FluentApp(
          debugShowCheckedModeBanner: false,
          theme: buildFluentTheme(brightness, null, contrast, locale),
          localizationsDelegates: appLocalizations,
          supportedLocales: appLocales,
          locale: locale,
          builder: (context, child) => RepaintBoundary(
            key: videoShotBoundary,
            child: AppPlatformStyleScope(
              style: AppPlatformStyle.fluent,
              child: MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(highContrast: contrast, disableAnimations: reduce),
                child: Theme(
                  data: buildTheme(brightness, style: AppPlatformStyle.fluent),
                  child: child!,
                ),
              ),
            ),
          ),
          home: ColoredBox(
            // 最亮的画面：看压暗后按钮是否清楚。
            color: Colors.white,
            child: Stack(
              fit: StackFit.expand,
              children: [
                VideoSubtitleOverlay(cues: cues, compact: true),
                FluentPipControls(
                  playback: playback,
                  onPlayPause: () {},
                  onRestore: () => events.add('restore'),
                  onClose: () => events.add('close'),
                  onDrag: () => events.add('drag'),
                  onVolume: (v) => events.add('volume $v'),
                  volume: 50,
                  volumeChanges: const Stream.empty(),
                  loading: loading,
                  notice: notice,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Finder button(String label) =>
        find.byWidgetPredicate((w) => w is AppIconButton && w.label == label);
    double opacity(WidgetTester tester, Finder child) => tester
        .widget<Opacity>(
          find.ancestor(of: child, matching: find.byType(Opacity)).first,
        )
        .opacity;
    final scrim = find.byKey(const ValueKey('pip-scrim'));
    Future<TestGesture> hover(WidgetTester tester) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(60, 120));
      addTearDown(mouse.removePointer);
      await tester.pump();
      return mouse;
    }

    for (final (name, size) in [
      ('默认', _small),
      ('最小', const Size(267, 150)),
      ('竖屏视频', const Size(236, 420)),
      ('竖屏最小', const Size(150, 267)),
    ]) {
      testWidgets('$name：平时只有画面，移上去才有三个按钮', (tester) async {
        await pump(tester, size: size);
        await shot(tester, find.byKey(videoShotBoundary), 'pip-$name-idle');
        expect(opacity(tester, button('暂停')), 0);
        expect(opacity(tester, scrim), 0);
        for (final label in ['暂停', '回到原窗口', '关闭']) {
          expect(button(label).hitTestable(), findsNothing);
        }

        await hover(tester);
        await tester.pump(const Duration(milliseconds: 300));
        await shot(tester, find.byKey(videoShotBoundary), 'pip-$name-hover');
        expect(opacity(tester, scrim), 1);
        expect(tester.getRect(scrim), Offset.zero & size);
        expect(
          tester.getRect(button('暂停')),
          Rect.fromCenter(
            center: size.center(Offset.zero),
            width: 48,
            height: 48,
          ),
        );
        expect(
          tester.getRect(button('关闭')),
          Rect.fromLTWH(size.width - 48, 8, 40, 40),
        );
        expect(
          tester.getRect(button('回到原窗口')),
          Rect.fromLTWH(size.width - 88, 8, 40, 40),
        );
        expect(
          tester.getSize(find.byIcon(fsi.FluentIcons.pause_24_filled)).width,
          24,
        );
        // 字幕离下边 8。
        expect(
          size.height -
              tester
                  .getRect(find.byKey(const ValueKey('video-subtitle-text')))
                  .bottom,
          8,
        );
        await tester.pumpWidget(const SizedBox());
      });
    }

    for (final reduce in [false, true]) {
      testWidgets('出现与隐藏逐帧：只变透明度，减弱动态 $reduce', (tester) async {
        await pump(tester, reduce: reduce);
        final mouse = await hover(tester);
        final play = button('暂停');
        final at = tester.getRect(play);
        Future<void> film(String name, List<(int, double)> frames) async {
          var now = 0;
          for (final (ms, value) in frames) {
            await tester.pump(Duration(milliseconds: ms - now));
            now = ms;
            await shot(
              tester,
              find.byKey(videoShotBoundary),
              'pip-$name-${reduce ? 'reduce-' : ''}$ms',
            );
            for (final part in [play, scrim]) {
              expect(
                opacity(tester, part),
                closeTo(value, .01),
                reason: '$name $ms ms',
              );
            }
            expect(tester.getRect(play), at);
          }
        }

        await film(
          'in',
          reduce
              ? const [(0, 0), (42, .506), (83, 1)]
              : const [(0, 0), (75, .25), (150, .5), (225, .75), (300, 1)],
        );
        await mouse.moveTo(const Offset(-10, -10));
        await tester.pump();
        await film(
          'out',
          reduce
              ? const [(0, 1), (42, .494), (83, 0)]
              : const [(0, 1), (175, .75), (350, .5), (525, .25), (700, 0)],
        );
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('静止 3 秒后按钮与光标一起隐藏；暂停时也一样', (tester) async {
      await pump(tester, playing: false);
      final mouse = await hover(tester);
      MouseCursor? cursor() =>
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
      await tester.pump(const Duration(milliseconds: 2900));
      expect(opacity(tester, button('播放')), 1);
      expect(cursor(), isNot(SystemMouseCursors.none));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(opacity(tester, button('播放')), 0);
      expect(cursor(), SystemMouseCursors.none);
      await mouse.moveTo(const Offset(80, 120));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(opacity(tester, button('播放')), 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('按钮、单击、双击与拖动', (tester) async {
      await pump(tester);
      final mouse = await hover(tester);
      await tester.pump(const Duration(milliseconds: 300));
      Future<void> click(Offset at) async {
        await mouse.moveTo(at);
        await tester.tapAt(at, kind: PointerDeviceKind.mouse);
        await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
      }

      await click(tester.getCenter(button('暂停')));
      expect(playback.calls, ['pause']);
      await click(tester.getCenter(button('播放')));
      expect(playback.calls, ['pause', 'play']);
      await click(tester.getCenter(button('回到原窗口')));
      await click(tester.getCenter(button('关闭')));
      expect(events, ['restore', 'close']);

      // 画面：单击暂停，双击回到原窗口。
      const picture = Offset(60, 180);
      await click(picture);
      expect(playback.calls.last, 'pause');
      playback.calls.clear();
      await tester.tapAt(picture, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(picture, kind: PointerDeviceKind.mouse);
      await tester.pump(kDoubleTapTimeout);
      expect(events.last, 'restore');
      expect(playback.calls, isEmpty);

      // 按住画面拖动：交给系统移动窗口，只通知一次，不算单击。
      events.clear();
      await tester.dragFrom(
        picture,
        const Offset(60, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(events, ['drag']);
      expect(playback.calls, isEmpty);

      // 从按钮上拖不动窗口。
      final play = tester.getCenter(
        button('播放').evaluate().isEmpty ? button('暂停') : button('播放'),
      );
      await mouse.moveTo(play);
      await tester.dragFrom(
        play,
        const Offset(60, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(events, ['drag']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('触摸：先显示按钮，再点才暂停', (tester) async {
      await pump(tester);
      await tester.tapAt(const Offset(60, 180));
      await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 300));
      expect(opacity(tester, button('暂停')), 1);
      expect(playback.calls, isEmpty);
      await tester.tapAt(const Offset(60, 180));
      await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
      expect(playback.calls, ['pause']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('键盘：与播放页相同，Esc、F、F11 回到原窗口，Tab 走到按钮', (tester) async {
      await pump(tester);
      await tester.pump();
      for (final key in [
        LogicalKeyboardKey.escape,
        LogicalKeyboardKey.keyF,
        LogicalKeyboardKey.f11,
      ]) {
        await tester.sendKeyEvent(key);
      }
      expect(events, ['restore', 'restore', 'restore']);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(playback.calls, ['pause', 'seek']);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      expect(events.skip(3), ['volume 55.0', 'volume 60.0']);
      // 这些键不让按钮出来，Tab 才会。
      await tester.pump(const Duration(milliseconds: 300));
      expect(opacity(tester, button('播放')), 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(opacity(tester, button('播放')), 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<AppIconButton>(),
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('换集：黑底和 32 的进度环，移上去没有播放键', (tester) async {
      await pump(tester, loading: true);
      expect(tester.getSize(find.byType(AppProgressRing)), const Size(32, 32));
      await hover(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await shot(tester, find.byKey(videoShotBoundary), 'pip-loading');
      expect(button('暂停'), findsNothing);
      expect(button('关闭').hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(playback.calls, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    for (final (locale, texts) in [
      (const Locale('zh'), ('播放出错', '重试', '回到原窗口')),
      (
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
        ('播放發生錯誤', '重試', '回到原視窗'),
      ),
      (const Locale('en'), ('Playback error', 'Retry', 'Back to window')),
    ]) {
      for (final size in [_small, const Size(150, 267)]) {
        testWidgets('$locale $size 出错：一直显示说明与按钮，放得下', (tester) async {
          var retries = 0;
          await pump(tester, size: size, locale: locale);
          final l10n = tester.element(find.byType(FluentPipControls)).l10n;
          await pump(
            tester,
            size: size,
            locale: locale,
            notice: (text: l10n.playbackError, onRetry: () => retries++),
          );
          await shot(
            tester,
            find.byKey(videoShotBoundary),
            'pip-error-$locale-${size.width.round()}',
          );
          expect(l10n.retry, texts.$2);
          expect(l10n.backToWindow, texts.$3);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text(l10n.retry));
          await tester.tap(find.text(l10n.backToWindow));
          expect(retries, 1);
          expect(events, ['restore']);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pumpWidget(const SizedBox());
        });
      }
    }

    testWidgets('高对比度：不压暗，按钮下面是系统窗口色的实底', (tester) async {
      await pump(tester, contrast: true);
      await hover(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await shot(tester, find.byKey(videoShotBoundary), 'pip-contrast');
      expect(scrim, findsNothing);
      final resources = f.FluentTheme.of(tester.element(button('关闭')))
          .resources;
      for (final label in ['暂停', '关闭']) {
        expect(
          tester
              .widget<ColoredBox>(
                find
                    .ancestor(
                      of: button(label),
                      matching: find.byType(ColoredBox),
                    )
                    .first,
              )
              .color,
          resources.solidBackgroundFillColorBase,
        );
      }
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('播放页', () {
    const channel = MethodChannel('tsumugi/window');
    const fullscreen = MethodChannel('com.alexmercerind/media_kit_video');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    var supported = true;
    setUp(() {
      calls.clear();
      supported = true;
      messenger.setMockMethodCallHandler(fullscreen, (_) async => null);
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (!call.method.contains('Pip')) return null;
        calls.add(
          call.arguments is double
              ? '${call.method} ${(call.arguments as double).toStringAsFixed(3)}'
              : call.method,
        );
        return supported;
      });
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(fullscreen, null);
      windowPip.value = false;
      windowFullscreen.value = false;
    });

    Future<(AppHarness, FakeVideoPlayer)> open(
      WidgetTester tester, {
      Future<MediaContent> Function(String)? onContent,
    }) async {
      final (app, players) = await videoApp(
        tester,
        style: AppPlatformStyle.fluent,
        size: const Size(1280, 800),
        videoControls: true,
        onContent: onContent,
        app: styledVideoApp(AppPlatformStyle.fluent, Brightness.light, 1),
      );
      app.router.push(VideoRoutes.play(videoSource, videoItem)).ignore();
      await pumpFrames(tester, 60);
      return (app, players.last);
    }

    Future<void> enter(WidgetTester tester) async {
      tester
          .widget<FluentVideoControls>(find.byType(FluentVideoControls).last)
          .onPip!();
      await pumpFrames(tester, 4);
    }

    FluentPipControls pip(WidgetTester tester) =>
        tester.widget(find.byType(FluentPipControls));

    testWidgets('按钮在全屏左边；缩小后只有画面，回来后播放不中断', (tester) async {
      final (app, player) = await open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(200, 200));
      addTearDown(mouse.removePointer);
      await pumpFrames(tester, 10);
      await shot(tester, find.byKey(videoShotBoundary), 'pip-button');
      final at = tester.getRect(findTooltip('画中画'));
      final full = tester.getRect(findTooltip('全屏'));
      expect(at.center.dy, full.center.dy);
      expect(full.center.dx - at.center.dx, 40);
      await tester.tap(findTooltip('画中画'));
      await pumpFrames(tester, 4);
      expect(calls, ['enterPip 1.778']);
      expect(windowPip.value, isTrue);
      expect(find.byType(VideoEpisodePanel), findsNothing);
      expect(find.byType(FluentVideoControls), findsNothing);
      expect(
        tester.getSize(find.byType(FluentPipControls)),
        const Size(1280, 800),
      );
      expect(
        tester
            .widget<VideoSubtitleOverlay>(find.byType(VideoSubtitleOverlay))
            .compact,
        isTrue,
      );
      // 焦点跟过去，快捷键仍可用。
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(player.state.playing, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(player.state.playing, isTrue);

      // 返回（Alt+←、鼠标侧键）先回到原窗口，不离开播放页。
      await tester.binding.handlePopRoute();
      await pumpFrames(tester, 4);
      expect(calls, ['enterPip 1.778', 'exitPip']);
      expect(windowPip.value, isFalse);
      expect(find.byType(VideoEpisodePanel), findsOneWidget);
      expect(player.state.playing, isTrue);
      expect(player.starts, hasLength(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(player.state.playing, isFalse);
      await closeVideoApp(tester, app);
    });

    testWidgets('关闭：暂停并回到原窗口', (tester) async {
      final (app, player) = await open(tester);
      await enter(tester);
      pip(tester).onClose();
      await pumpFrames(tester, 4);
      expect(calls.last, 'exitPip');
      expect(player.state.playing, isFalse);
      expect(player.disposed, isFalse);
      expect(find.byType(FluentVideoControls), findsOneWidget);
      await closeVideoApp(tester, app);
    });

    testWidgets('窗口不支持时留在原处', (tester) async {
      supported = false;
      final (app, _) = await open(tester);
      await enter(tester);
      expect(windowPip.value, isFalse);
      expect(find.byType(FluentVideoControls), findsOneWidget);
      await closeVideoApp(tester, app);
    });

    testWidgets('全屏时先退出全屏再缩小，回来后不是全屏', (tester) async {
      final (app, _) = await open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.f11);
      await pumpFrames(tester, 10);
      expect(windowFullscreen.value, isTrue);
      bool? fullscreenAtPip;
      void record() => fullscreenAtPip ??= windowFullscreen.value;
      windowPip.addListener(record);
      addTearDown(() => windowPip.removeListener(record));
      await enter(tester);
      await pumpFrames(tester, 10);
      expect(fullscreenAtPip, isFalse);
      expect(calls, ['enterPip 1.778']);
      expect(windowFullscreen.value, isFalse);
      expect(find.byType(FluentPipControls), findsOneWidget);
      pip(tester).onRestore();
      await pumpFrames(tester, 4);
      expect(windowFullscreen.value, isFalse);
      expect(find.byType(VideoEpisodePanel), findsOneWidget);
      await closeVideoApp(tester, app);
    });

    testWidgets('自动下一集时小窗不变；比例变了只通知窗口一次', (tester) async {
      final (app, player) = await open(tester);
      await enter(tester);
      player.completedController.add(true);
      await pumpFrames(tester, 10);
      expect(player.starts, hasLength(2));
      expect(find.byType(FluentPipControls), findsOneWidget);
      expect(calls, ['enterPip 1.778']);
      player.state = player.state.copyWith(width: 720, height: 1280);
      player.widthController.add(720);
      player.heightController.add(1280);
      await pumpFrames(tester, 2);
      expect(calls, ['enterPip 1.778', 'setPipAspect 0.563']);
      // 回到原窗口后不再管比例。
      pip(tester).onRestore();
      await pumpFrames(tester, 2);
      player.widthController.add(640);
      await pumpFrames(tester, 2);
      expect(calls.last, 'exitPip');
      await closeVideoApp(tester, app);
    });

    for (final (code, text, retry) in [
      (SourceErrorCode.network, '播放出错', true),
      (SourceErrorCode.challenge, '需要验证', false),
    ]) {
      testWidgets('小窗里换集失败（${code.name}）：显示「$text」', (tester) async {
        var fail = false;
        final (app, player) = await open(
          tester,
          onContent: (_) async => fail
              ? throw SourceException(
                  code,
                  const AppText(AppTextId.errNotVideo),
                )
              : videoContent,
        );
        await enter(tester);
        fail = true;
        pip(tester).onNext!();
        await pumpFrames(tester, 6);
        expect(find.text(text), findsOneWidget);
        expect(find.text('重试'), retry ? findsOneWidget : findsNothing);
        expect(calls, ['enterPip 1.778']);
        if (retry) {
          fail = false;
          await tester.tap(find.text('重试'));
          await pumpFrames(tester, 10);
          expect(find.text(text), findsNothing);
          expect(player.starts, hasLength(2));
          expect(find.byType(FluentPipControls), findsOneWidget);
        } else {
          await tester.tap(find.text('回到原窗口'));
          await pumpFrames(tester, 6);
          expect(find.text('打开验证页'), findsOneWidget);
        }
        await closeVideoApp(tester, app);
      });
    }

    testWidgets('播放中途出错：画面还在，显示说明', (tester) async {
      final (app, player) = await open(tester);
      await enter(tester);
      player.errorController.add('decode failed');
      await pumpFrames(tester, 4);
      expect(find.text('播放出错'), findsOneWidget);
      expect(find.byKey(const ValueKey('pip-notice-scrim')), findsOneWidget);
      await closeVideoApp(tester, app);
    });

    testWidgets('小窗里 Ctrl+K 不打开搜索；离开播放页时恢复窗口', (tester) async {
      final (app, player) = await open(tester);
      await enter(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await pumpFrames(tester, 10);
      expect(find.byType(SearchPage), findsNothing);
      app.router.pop();
      await pumpFrames(tester, 30);
      expect(tester.takeException(), isNull);
      expect(calls, ['enterPip 1.778', 'exitPip']);
      expect(windowPip.value, isFalse);
      expect(player.disposed, isTrue);
      await closeVideoApp(tester, app);
    });
  });
}
