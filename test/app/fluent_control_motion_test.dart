import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/sidebar.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/video/player/fluent_video_controls.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../features/app_harness.dart';
import '../features/video/video_touch_controls_test.dart' show FakePlayback;
import '../sources/runtime/runtime_support.dart';

const _frameDir = String.fromEnvironment('CONTROL_MOTION_FRAMES');

Widget _host(Widget child, {bool reduce = false}) => AppPlatformStyleScope(
  style: AppPlatformStyle.fluent,
  child: f.FluentApp(
    theme: buildFluentTheme(Brightness.light, null, false),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
      child: Theme(
        data: fluentBridge(f.FluentTheme.of(context), false),
        child: child!,
      ),
    ),
    home: f.ScaffoldPage(content: child),
  ),
);

Future<void> _ms(WidgetTester tester, int milliseconds) =>
    tester.pump(Duration(milliseconds: milliseconds));

Future<void> _pumpControl(WidgetTester tester, Widget child) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 600);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(child);
}

double _opacity(WidgetTester tester, Finder finder) {
  RenderObject? node = tester.renderObject(finder);
  var opacity = 1.0;
  while (node != null) {
    if (node is RenderOpacity) opacity *= node.opacity;
    if (node is RenderAnimatedOpacity) opacity *= node.opacity.value;
    node = node.parent;
  }
  return opacity;
}

double _scale(WidgetTester tester, Finder finder) =>
    tester.renderObject(finder).getTransformTo(null).entry(0, 0);

Future<void> _frame(WidgetTester tester, String name, Rect crop) async {
  if (_frameDir.isEmpty) return;
  await tester.runAsync(() async {
    final folder = await Directory(_frameDir).create(recursive: true);
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(crop);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File('${folder.path}/$name.png')
          .writeAsBytes(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Future<int> _accentRun(WidgetTester tester, Color accent, Offset origin) async {
  final argb = accent.toARGB32();
  final rgba = await tester.runAsync<Uint8List>(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(origin & const Size(1, 620));
    try {
      return (await image.toByteData())!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });
  var count = 0;
  for (var i = 0; i < rgba!.length; i += 4) {
    if (rgba[i] == (argb >> 16 & 255) &&
        rgba[i + 1] == (argb >> 8 & 255) &&
        rgba[i + 2] == (argb & 255)) {
      count++;
    }
  }
  return count;
}

Future<int> _pixel(WidgetTester tester, Offset point) async {
  final rgba = await tester.runAsync<Uint8List>(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(point & const Size(1, 1));
    try {
      return (await image.toByteData())!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });
  return rgba![0] << 16 | rgba[1] << 8 | rgba[2];
}

void main() {
  testWidgets('可滚动菜单按可见高度的一半移动', (tester) async {
    await _pumpControl(
      tester,
      _host(
        Center(
          child: AppMenuButton(
            tooltip: '更多',
            items: [
              for (var i = 0; i < 30; i++)
                AppMenuItem(value: i, label: '第 $i 条'),
            ],
            onSelected: (_) {},
            child: const Text('长菜单'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('长菜单'));
    final menu = find.byType(f.MenuFlyout);
    for (var frame = 0; frame < 6 && menu.evaluate().isEmpty; frame++) {
      await tester.pump();
    }
    final item = find.text('第 15 条');
    final start = tester.getTopLeft(item).dy;
    final visibleHeight = tester.getSize(menu).height;
    await _ms(tester, 250);
    expect(
      (tester.getTopLeft(item).dy - start).abs(),
      closeTo(visibleHeight / 2, .001),
    );
  });

  for (final reduce in [false, true]) {
    testWidgets('导航竖条从列表到页脚，减弱动效 $reduce', (tester) async {
      final app = AppHarness(
        FakeFactory(FakeSource.new),
        style: AppPlatformStyle.fluent,
      );
      final location = ValueNotifier('/library');
      addTearDown(location.dispose);
      await app.pump(
        tester,
        size: const Size(1100, 620),
        app: _host(
          ValueListenableBuilder(
            valueListenable: location,
            builder: (_, path, _) => AppSidebar(location: path),
          ),
          reduce: reduce,
        ),
      );
      final view = find.byType(f.NavigationView);
      final accent = f.FluentTheme.of(tester.element(view)).accentColor
          .defaultBrushFor(Brightness.light);
      final origin = tester.getTopLeft(view);
      final crop = origin & const Size(320, 620);
      Future<int> length() =>
          _accentRun(tester, accent, origin + const Offset(5, 0));
      expect(await length(), closeTo(16, 1));
      await _frame(tester, 'indicator-$reduce-000', crop);
      final library = tester.getRect(
        find.byKey(const ValueKey('sidebar-library')),
      );
      final oldBar = Offset(origin.dx + 5, library.center.dy);
      location.value = '/me';
      await tester.pump();
      final oldBarFrames = <int>[];
      if (!reduce) {
        await _ms(tester, 100);
        expect(await length(), greaterThan(16));
        await _frame(tester, 'indicator-false-100', crop);
        await _ms(tester, 100);
        expect(await length(), greaterThan(400));
        await _frame(tester, 'indicator-false-200', crop);
        // 收缩阶段旧项原位不留正在淡出的竖条。
        for (var i = 0; i < 4; i++) {
          await _ms(tester, 100);
          oldBarFrames.add(await _pixel(tester, oldBar));
          if (i == 1) await _frame(tester, 'indicator-false-400', crop);
        }
        for (final argb in oldBarFrames) {
          // 背景是中性灰；混入强调色（蓝）就说明旧竖条还在。
          expect((argb & 255) - (argb >> 16 & 255), lessThan(16));
        }
      }
      expect(await length(), closeTo(16, 1));
      // Inspect the footer itself so the old 16px bar cannot satisfy the test.
      final footer = tester.getRect(
        find.byKey(const ValueKey('sidebar-settings')),
      );
      final footerPixels = await _accentRun(
        tester,
        accent,
        Offset(origin.dx + 5, footer.center.dy - 8),
      );
      expect(footerPixels, closeTo(16, 1));
      await _frame(tester, 'indicator-$reduce-600', crop);
      await app.dispose(tester);
    });

    testWidgets('选择栏的新短条原位放大，减弱动效 $reduce', (tester) async {
      final selected = ValueNotifier(1);
      addTearDown(selected.dispose);
      await _pumpControl(
        tester,
        _host(
          Center(
            child: ValueListenableBuilder(
              valueListenable: selected,
              builder: (_, selection, _) => AppSegmented(
                segments: const [
                  AppSegment(value: 1, label: Text('漫画')),
                  AppSegment(value: 2, label: Text('小说')),
                ],
                selected: selection,
                onChanged: (value) => selected.value = value,
              ),
            ),
          ),
          reduce: reduce,
        ),
      );
      await tester.pumpAndSettle();
      final bar = find.byType(FluentSelectorBar<int>);
      final theme = f.FluentTheme.of(tester.element(bar));
      final accent = theme.accentColor.defaultBrushFor(theme.brightness);
      final indicator = find.descendant(
        of: bar,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color == accent,
        ),
      );
      final crop = tester.getRect(bar).inflate(12);
      final first = tester.getCenter(indicator);
      await tester.tap(find.text('小说'));
      await tester.pump();
      expect(tester.getCenter(indicator).dx, greaterThan(first.dx + 24));
      final center = tester.getCenter(indicator);
      expect(tester.getRect(indicator).width, closeTo(reduce ? 16 : 4, .001));
      expect(_opacity(tester, indicator), reduce ? 1 : 0);
      await _frame(tester, 'selector-$reduce-000', crop);
      if (!reduce) {
        await _ms(tester, 83);
        final phase = const Cubic(0, 0, 0, 1).transform(83 / 167);
        expect(tester.getRect(indicator).width, closeTo(4 + 12 * phase, .001));
        expect(tester.getCenter(indicator), center);
        expect(_opacity(tester, indicator), closeTo(phase, .001));
        await _frame(tester, 'selector-false-083', crop);
        await _ms(tester, 84);
        expect(tester.getRect(indicator).width, closeTo(16, .001));
        await _frame(tester, 'selector-false-167', crop);
      }
      await tester.pumpAndSettle();
    });

    testWidgets('对话框的进入与退出各有时长，减弱动效 $reduce', (tester) async {
      await _pumpControl(
        tester,
        _host(
          Builder(
            builder: (context) => Center(
              child: f.Button(
                onPressed: () => showAppDialog<void>(
                  context: context,
                  title: const Text('确认'),
                  content: const Text('对话框内容'),
                  actions: const [],
                ),
                child: const Text('打开对话框'),
              ),
            ),
          ),
          reduce: reduce,
        ),
      );
      final dialog = find.byType(f.ContentDialog);
      await tester.tap(find.text('打开对话框'));
      await tester.pump();
      expect(_scale(tester, dialog), closeTo(reduce ? 1 : 1.05, .001));
      expect(_opacity(tester, dialog), 0);
      const crop = Rect.fromLTWH(150, 175, 500, 250);
      await _frame(tester, 'dialog-$reduce-open-000', crop);
      await _ms(tester, 41);
      expect(_opacity(tester, dialog), closeTo(41 / 83, .001));
      await _frame(tester, 'dialog-$reduce-open-041', crop);
      await _ms(tester, 42);
      expect(_opacity(tester, dialog), 1);
      if (!reduce) {
        expect(_scale(tester, dialog), greaterThan(1));
        await _ms(tester, 167);
      }
      expect(_scale(tester, dialog), 1);
      await _frame(tester, 'dialog-$reduce-open-end', crop);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await _ms(tester, 41);
      expect(_opacity(tester, dialog), closeTo(1 - 41 / 83, .001));
      final closeScale = 1 + .05 * const Cubic(0, 0, 0, 1).transform(41 / 167);
      expect(_scale(tester, dialog), closeTo(reduce ? 1 : closeScale, .001));
      await _frame(tester, 'dialog-$reduce-close-041', crop);
      await _ms(tester, 42);
      if (!reduce) {
        expect(_opacity(tester, dialog), 0);
        await _ms(tester, 83);
        expect(dialog, findsOneWidget);
        await _ms(tester, 1);
      }
      await _ms(tester, 1);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
    });

    testWidgets('菜单裁剪展开、关闭淡出，减弱动效 $reduce', (tester) async {
      int? result;
      await _pumpControl(
        tester,
        _host(
          Align(
            alignment: Alignment.topCenter,
            child: AppMenuButton(
              tooltip: '更多',
              items: const [
                AppMenuItem(value: 1, label: '编辑'),
                AppMenuItem(value: 2, label: '删除'),
                AppMenuItem(value: 3, label: '查看'),
              ],
              onSelected: (selected) => result = selected,
              child: const Text('操作'),
            ),
          ),
          reduce: reduce,
        ),
      );
      await tester.tap(find.text('操作'));
      final menu = find.byType(f.MenuFlyout);
      for (var frame = 0; frame < 6 && menu.evaluate().isEmpty; frame++) {
        await tester.pump();
      }
      expect(menu, findsOneWidget);
      final item = find.text('查看');
      expect(_opacity(tester, item), reduce ? 0 : 1);
      final border = find
          .ancestor(of: menu, matching: find.byType(PhysicalShape))
          .first;
      final box = tester.getSize(border);
      Rect bounds() =>
          tester.widget<PhysicalShape>(border).clipper.getClip(box).getBounds();
      final crop = tester.getRect(border).inflate(35);
      final start = tester.getTopLeft(item);
      final direction = bounds().top == 0 ? 1 : -1;
      expect(bounds().height, closeTo(box.height * (reduce ? 1 : .5), .001));
      await _frame(tester, 'menu-$reduce-open-000', crop);
      if (reduce) {
        await _ms(tester, 41);
        expect(_opacity(tester, item), closeTo(41 / 83, .001));
        expect(tester.getTopLeft(item), start);
        await _ms(tester, 42);
      } else {
        await _ms(tester, 83);
        final phase = const Cubic(0, 0, 0, 1).transform(83 / 250);
        expect(_opacity(tester, item), 1);
        expect(bounds().height, closeTo(box.height * (.5 + .5 * phase), .001));
        expect(
          tester.getTopLeft(item).dy - start.dy,
          closeTo(direction * box.height * .5 * phase, .001),
        );
        await _frame(tester, 'menu-false-open-083', crop);
        await _ms(tester, 167);
      }
      expect(bounds().height, closeTo(box.height, .001));
      expect(_opacity(tester, item), 1);
      await _frame(tester, 'menu-$reduce-open-end', crop);
      final opened = tester.getTopLeft(item);
      await tester.tap(item);
      await tester.pump();
      expect(result, 3);
      await _ms(tester, 41);
      expect(tester.getTopLeft(item), opened);
      expect(_opacity(tester, item), closeTo(1 - 41 / 83, .001));
      await _frame(tester, 'menu-$reduce-close-041', crop);
      await _ms(tester, 43);
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
    });

    testWidgets('开关拇指悬停与减弱动效 $reduce', (tester) async {
      final focus = FocusManager.instance;
      final strategy = focus.highlightStrategy;
      focus.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => focus.highlightStrategy = strategy);
      final value = ValueNotifier(false);
      addTearDown(value.dispose);
      await _pumpControl(
        tester,
        _host(
          Center(
            child: ValueListenableBuilder(
              valueListenable: value,
              builder: (_, checked, _) => AppSwitch(
                value: checked,
                onChanged: (next) => value.value = next,
              ),
            ),
          ),
          reduce: reduce,
        ),
      );
      final toggle = find.byType(f.ToggleSwitch);
      final knob = find.byType(f.DefaultToggleSwitchKnob);
      final thumb = find
          .descendant(of: knob, matching: find.byType(ConstrainedBox))
          .first;
      final crop = tester.getRect(toggle).inflate(20);
      expect(tester.getSize(thumb).width, 12);
      final mouse = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
      );
      await mouse.addPointer();
      await mouse.moveTo(tester.getCenter(toggle));
      await tester.pump();
      await _frame(tester, 'switch-$reduce-000', crop);
      await _ms(tester, 41);
      final expected = 12 + 2 * const Cubic(0, 0, 0, 1).transform(41 / 83);
      expect(
        tester.getSize(thumb).width,
        closeTo(reduce ? 14 : expected, .001),
      );
      await _frame(tester, 'switch-$reduce-041', crop);
      await _ms(tester, 42);
      expect(tester.getSize(thumb).width, 14);
      await _frame(tester, 'switch-$reduce-083', crop);
      if (reduce) {
        final start = tester.getTopLeft(thumb);
        await tester.tap(toggle);
        await tester.pump();
        expect(_opacity(tester, thumb), 0);
        final end = tester.getTopLeft(thumb);
        expect(end.dx, greaterThan(start.dx));
        await _ms(tester, 41);
        expect(tester.getTopLeft(thumb), end);
        expect(_opacity(tester, thumb), closeTo(41 / 83, .001));
      }
      await mouse.removePointer();
      await tester.pumpAndSettle();
    });

    testWidgets('视频卡片显隐的位移与透明度，减弱动效 $reduce', (tester) async {
      final playback = FakePlayback(
        const VideoPlaybackState(duration: Duration(minutes: 2)),
      );
      addTearDown(playback.dispose);
      await _pumpControl(
        tester,
        _host(
          FluentVideoControls(
            playback: playback,
            onPlayPause: () {},
            onFullscreen: () {},
            onVolume: (_) {},
            volume: 50,
            volumeChanges: const Stream.empty(),
          ),
          reduce: reduce,
        ),
      );
      final card = find.byKey(const ValueKey('fluent-video-controls-surface'));
      final scrim = find.byKey(const ValueKey('fluent-video-controls-scrim'));
      final resting = tester.getTopLeft(card);
      final scrimRect = tester.getRect(scrim);
      final crop = tester.getRect(card).inflate(20);
      await playback.play();
      await tester.pump();
      final midFade = reduce ? 41 : 350;
      await _ms(tester, midFade);
      expect(_opacity(tester, card), closeTo(reduce ? 42 / 83 : .5, .001));
      expect(tester.getTopLeft(card), resting);
      await _frame(tester, 'video-$reduce-hide-$midFade', crop);
      await _ms(tester, reduce ? 42 : 350);
      expect(_opacity(tester, card), 0);
      await playback.pause();
      await tester.pump();
      expect(_opacity(tester, card), 0);
      expect(tester.getTopLeft(card).dy, resting.dy + (reduce ? 0 : 50));
      await _ms(tester, reduce ? 41 : 150);
      expect(_opacity(tester, card), closeTo(reduce ? 41 / 83 : .5, .001));
      expect(tester.getTopLeft(card).dy, resting.dy + (reduce ? 0 : 25));
      expect(_opacity(tester, scrim), _opacity(tester, card));
      expect(tester.getRect(scrim), scrimRect, reason: '压暗层不移动');
      await _frame(tester, 'video-$reduce-show-mid', crop);
      await _ms(tester, reduce ? 42 : 150);
      expect(_opacity(tester, card), 1);
      expect(tester.getTopLeft(card), resting);
      await _frame(tester, 'video-$reduce-show-end', crop);
    });

    for (final width in [600.0, 900.0]) {
      testWidgets('窗格 $width 展开与收起，减弱动效 $reduce', (tester) async {
        final app = AppHarness(
          FakeFactory(FakeSource.new),
          style: AppPlatformStyle.fluent,
        );
        await app.pump(
          tester,
          size: Size(width, 620),
          app: _host(const AppSidebar(location: '/library'), reduce: reduce),
        );
        final view = tester.state<f.NavigationViewState>(
          find.byType(f.NavigationView),
        );
        final search = find.byKey(const ValueKey('sidebar-search'));
        final minimal = width == 600;
        final crop = Rect.fromLTWH(0, 0, 340, 620);
        view.openPane();
        await tester.pump();
        if (reduce) {
          final target = tester.getTopLeft(search);
          expect(_opacity(tester, search), 0);
          await _ms(tester, 41);
          expect(tester.getTopLeft(search), target);
          expect(_opacity(tester, search), closeTo(41 / 83, .001));
          await _frame(tester, 'pane-$width-fade-open-041', crop);
          await _ms(tester, 42);
          expect(_opacity(tester, search), 1);
          view.closePane();
          await tester.pump();
          await _ms(tester, 41);
          expect(tester.getTopLeft(search), target);
          expect(_opacity(tester, search), closeTo(42 / 83, .001));
          await _frame(tester, 'pane-$width-fade-close-041', crop);
          await _ms(tester, 43);
          await tester.pumpAndSettle();
          expect(search, findsNothing);
        } else {
          final curve = const Cubic(0, .35, .15, 1);
          final searchBox = minimal
              ? search
              : find
                    .ancestor(
                      of: find.byKey(const ValueKey('sidebar-library')),
                      matching: find.byType(AnimatedContainer),
                    )
                    .last;
          await _ms(tester, 50);
          final mid = tester.getRect(searchBox);
          await _frame(tester, 'pane-$width-open-050', crop);
          await _ms(tester, 150);
          final opened = tester.getRect(searchBox);
          if (minimal) {
            expect(
              mid.left,
              closeTo(opened.left - 320 * (1 - curve.transform(.25)), .01),
            );
          } else {
            expect(
              mid.width,
              closeTo(48 + (320 - 48) * curve.transform(.25), .01),
            );
            expect(opened.width, 320);
          }
          await _frame(tester, 'pane-$width-open-200', crop);
          view.closePane();
          await tester.pump();
          await _ms(tester, 50);
          final closing = tester.getRect(searchBox);
          if (minimal) {
            expect(
              closing.left,
              closeTo(opened.left - 320 * curve.transform(.5), .01),
            );
          } else {
            expect(
              closing.width,
              closeTo(320 - (320 - 48) * curve.transform(.5), .01),
            );
          }
          await _frame(tester, 'pane-$width-close-050', crop);
          await _ms(tester, 50);
          expect(view.isPaneOpen, isFalse);
        }
        await app.dispose(tester);
      });
    }
  }
}
