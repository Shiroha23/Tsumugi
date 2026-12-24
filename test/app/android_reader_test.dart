// 安卓阅读器的控件条与面板（docs/design/android.md §5.10，画板 A1-22 至 A1-24）。
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/common/material_reader.dart';
import 'package:tsumugi/features/novel/reader/novel_reader_preferences.dart';
import 'package:tsumugi/features/novel/reader/novel_reader_sheet.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../tooltip_finder.dart';
import 'android_test_host.dart';

const _boundary = ValueKey('boundary');

void main() {
  group('控件条', () {
    final focusNode = FocusNode();
    tearDownAll(focusNode.dispose);
    Future<List<double>> pump(
      WidgetTester tester, {
      double textScale = 1,
      double max = 19,
      double systemBar = 0,
      Brightness brightness = Brightness.light,
      VoidCallback? onPrevious,
      bool visible = true,
      bool badge = true,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final seeks = <double>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: androidTheme(brightness),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: EdgeInsets.only(bottom: systemBar),
                textScaler: TextScaler.linear(textScale),
              ),
              child: MaterialReaderFrame(
                background: Colors.black,
                pageTheme: androidTheme(Brightness.dark),
                focusNode: focusNode,
                onKeyEvent: (_, _) => KeyEventResult.ignored,
                body: const SizedBox.expand(),
                showControls: visible,
                badge: badge ? const Text('9/20') : null,
                title: '星之栖处',
                subtitle: '第 12 话',
                onContents: () {},
                onSettings: () {},
                controls: ReaderControlBar(
                  value: max <= 0 ? 0 : 8,
                  max: max,
                  divisions: max > 0 ? max.round() : null,
                  sliderLabel: '漫画页码',
                  caption: '9 / 20',
                  captionOf: (v) => '${v.round() + 1} / 20',
                  onSeek: seeks.add,
                  onPrevious: onPrevious ?? () {},
                  onNext: () {},
                ),
              ),
            ),
          ),
        ),
      );
      return seeks;
    }

    testWidgets('高 76；滑块与两侧按钮同一中线；页码在滑块正下方居中', (tester) async {
      await pump(tester);
      final bar = tester.getRect(find.byType(ReaderControlBar));
      expect(bar, const Rect.fromLTRB(0, 844 - 76, 390, 844));
      final previous = tester.getRect(
        find.widgetWithIcon(IconButton, Icons.skip_previous),
      );
      final next = tester.getRect(
        find.widgetWithIcon(IconButton, Icons.skip_next),
      );
      final slider = tester.getRect(find.byType(AppSlider));
      final caption = tester.getRect(find.text('9 / 20'));
      expect(previous, Rect.fromLTWH(16, bar.top + 8, 48, 48));
      expect(next, Rect.fromLTWH(390 - 64, bar.top + 8, 48, 48));
      expect(slider.center.dy, previous.center.dy);
      expect(slider.left, previous.right + 8);
      expect(slider.right, next.left - 8);
      expect(caption.height, 14);
      expect(caption.center.dx, slider.center.dx);
      expect(caption.top, slider.center.dy + 22, reason: '紧接高 44 的手柄');
      expect(caption.bottom, bar.bottom - 8);
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(ReaderControlBar),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, schemeOf(tester).surfaceContainerHigh);
    });

    testWidgets('显示与隐藏逐帧按 Default Effects 淡入淡出，淡出后从树上移除', (tester) async {
      await pump(tester, visible: false);
      final bar = find.byType(ReaderControlBar);
      final badge = find.text('9/20');
      double opacity(Finder finder) => tester
          .widget<Opacity>(
            find.ancestor(of: finder, matching: find.byType(Opacity)).first,
          )
          .opacity;
      expect(bar, findsNothing);
      expect(opacity(badge), 1);

      Future<void> check(double from, double to) async {
        await tester.pump();
        for (final ms in [16, 32, 64]) {
          await tester.pump(Duration(milliseconds: ms == 64 ? 32 : 16));
          final value = springAt(
            Springs.expressiveDefaultEffects,
            from,
            to,
            ms,
          );
          expect(opacity(bar), moreOrLessEquals(value, epsilon: 0.01));
          expect(opacity(badge), moreOrLessEquals(1 - value, epsilon: 0.01));
        }
        await tester.pumpAndSettle();
      }

      await pump(tester);
      await check(0, 1);
      expect(opacity(bar), 1);
      expect(badge, findsNothing);
      await pump(tester, visible: false);
      expect(bar.hitTestable(), findsNothing);
      await check(1, 0);
      expect(bar, findsNothing);
    });

    testWidgets('控件隐藏时换章：页码消失与出现都不带出顶栏', (tester) async {
      await pump(tester, visible: false);
      for (final badge in [false, true]) {
        await pump(tester, visible: false, badge: badge);
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text('星之栖处'), findsNothing);
        expect(find.byType(ReaderControlBar), findsNothing);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('系统手势条的留白加在下方', (tester) async {
      await pump(tester, systemBar: 24);
      final bar = tester.getRect(find.byType(ReaderControlBar));
      expect(bar.height, 100);
      expect(tester.getRect(find.byType(AppSlider)).top, bar.top + 8);
    });

    testWidgets('拖动时只更新页码，松手才跳转', (tester) async {
      final seeks = await pump(tester);
      final slider = tester.getRect(find.byType(AppSlider));
      final gesture = await tester.startGesture(slider.center);
      await gesture.moveTo(Offset(slider.right, slider.center.dy));
      await tester.pump();
      expect(find.text('20 / 20'), findsOneWidget);
      expect(seeks, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(seeks, [19]);
      expect(find.text('9 / 20'), findsOneWidget);
    });

    testWidgets('只有一页时没有滑块，高度不变；字体 200% 时文字不重叠', (tester) async {
      await pump(tester, max: 0);
      expect(find.byType(AppSlider), findsNothing);
      expect(tester.getSize(find.byType(ReaderControlBar)).height, 76);
      await pump(tester, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.text('9 / 20')).bottom,
        tester.getRect(find.byType(ReaderControlBar)).bottom - 8,
      );
    });

    testWidgets('状态栏图标：控件显示时跟应用主题', (tester) async {
      for (final (brightness, icons) in [
        (Brightness.light, Brightness.dark),
        (Brightness.dark, Brightness.light),
      ]) {
        await pump(tester, brightness: brightness);
        await tester.pumpAndSettle();
        expect(
          SystemChrome.latestStyle?.statusBarIconBrightness,
          icons,
          reason: '$brightness',
        );
      }
    });

    testWidgets('触控区与读屏标签', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  group('小说面板', () {
    late MemoryNovelReaderPreferencesStore store;
    final offsets = <double>[];

    Future<void> pump(
      WidgetTester tester, {
      int tab = 1,
      int current = 19,
      double textScale = 1,
      Size size = const Size(390, 844),
      Brightness brightness = Brightness.light,
      bool reduceMotion = false,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      store = MemoryNovelReaderPreferencesStore(
        NovelReaderPreferences.initial(platform: TargetPlatform.android),
      );
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            novelReaderPreferencesStoreProvider.overrideWithValue(store),
          ],
          child: RepaintBoundary(
            key: _boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: androidTheme(brightness),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(textScale),
                  disableAnimations: reduceMotion,
                ),
                child: child!,
              ),
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showAppSheet<Unit>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => NovelReaderSheet(
                        chapters: [
                          for (var i = 1; i <= 40; i++)
                            Unit(id: '$i', title: '第 $i 章'),
                        ],
                        current: current,
                        initialTab: tab,
                      ),
                    ),
                    child: const Text('打开'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      offsets.clear();
      await tester.pump();
      // 面板打开过程中目录每一帧的位置。
      while (tester.hasRunningAnimations) {
        for (final list in tester.stateList<ScrollableState>(
          find.descendant(
            of: find.byType(ReaderContentsList),
            matching: find.byType(Scrollable),
          ),
        )) {
          offsets.add(list.position.pixels);
        }
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    testWidgets('滑块行高 52；色块 48、间距 12；字体芯片同一行靠右；按钮组高 40', (tester) async {
      await pump(tester);
      final sliders = find.byType(AppSlider);
      expect(sliders, findsNWidgets(4));
      for (var i = 1; i < 4; i++) {
        expect(
          tester.getCenter(sliders.at(i)).dy -
              tester.getCenter(sliders.at(i - 1)).dy,
          52,
        );
      }
      final swatches = [
        for (final label in ['白色', '米黄', '浅绿', '深色'])
          tester.getRect(findTooltip(label)),
      ];
      expect(swatches.first.left, 20);
      for (final (i, rect) in swatches.indexed) {
        expect(rect.size, const Size.square(48));
        if (i > 0) expect(rect.left, swatches[i - 1].right + 12);
      }
      final chip = tester.getRect(find.byType(AppMenuChip<NovelFont>));
      expect(chip.right, 370);
      expect(chip.center.dy, swatches.first.center.dy);
      expect(find.text('宋体'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('左右翻页')).dx,
        lessThan(tester.getTopLeft(find.text('上下滚动')).dx),
      );
    });

    testWidgets('选纸张：圆角 24 → 16 与外框 0 → 3 逐帧符合弹簧', (tester) async {
      await pump(tester);
      BoxDecoration decoration() =>
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: findTooltip('米黄'),
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration;
      expect(decoration().borderRadius, BorderRadius.circular(24));
      expect(decoration().boxShadow, isEmpty);
      await tester.tap(findTooltip('米黄'));
      await tester.pump();
      await tester.pump();
      for (var ms = 0; ms <= 160; ms += 16) {
        final t = springAt(Springs.expressiveFastSpatial, 0, 1, ms);
        final radius = decoration().borderRadius! as BorderRadius;
        expect(radius.topLeft.x, closeTo(24 - 8 * t, 0.05), reason: '$ms ms');
        if (t > 0) {
          expect(
            decoration().boxShadow!.single.spreadRadius,
            closeTo(3 * t, 0.05),
            reason: '$ms ms',
          );
        }
        await shot(tester, find.byKey(_boundary), 'swatch-$ms');
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(decoration().borderRadius, BorderRadius.circular(16));
      expect(store.value.theme, NovelReaderTheme.sepia);
    });

    testWidgets('减弱动态效果时面板高度直接切换', (tester) async {
      await pump(tester, reduceMotion: true);
      final before = tester.getTopLeft(find.byType(TabBar)).dy;
      await tester.tap(find.text('目录（40）'));
      await tester.pump();
      await tester.pump();
      final top = tester.getTopLeft(find.byType(TabBar)).dy;
      expect(top, isNot(before));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(TabBar)).dy, top);
    });

    testWidgets('目录：滚到当前章节附近，标出当前章节，选中后带回', (tester) async {
      await pump(tester, tab: 0);
      expect(find.text('第 20 章'), findsOneWidget);
      expect(find.text('第 1 章'), findsNothing);
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
      await tester.tap(find.text('第 21 章'));
      await tester.pumpAndSettle();
      expect(find.byType(NovelReaderSheet), findsNothing);
    });

    testWidgets('目录：当前是最后一章时直接停在末尾', (tester) async {
      await pump(tester, tab: 0, current: 39);
      final position = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(ReaderContentsList),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      expect(position.pixels, position.maxScrollExtent);
      expect(offsets, isNotEmpty);
      expect(offsets, everyElement(position.maxScrollExtent));
    });

    testWidgets('换字体与翻页方式', (tester) async {
      await pump(tester);
      await tester.tap(find.byType(AppMenuChip<NovelFont>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('黑体 / 无衬线'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('左右翻页'));
      await tester.pumpAndSettle();
      expect(store.value.font, NovelFont.sans);
      expect(store.value.mode, NovelReaderMode.paged);
    });

    for (final (size, scale) in const [
      (Size(360, 640), 1.0),
      (Size(390, 844), 2.0),
      (Size(844, 390), 1.0),
      (Size(800, 1280), 1.3),
    ]) {
      testWidgets('$size 字体 $scale 倍不溢出，触控区够大', (tester) async {
        final handle = tester.ensureSemantics();
        await pump(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  });

  test('未保存过设置时的默认值按平台不同', () {
    final android = NovelReaderPreferences.initial(
      platform: TargetPlatform.android,
    );
    expect(android.font, NovelFont.serif);
    expect(android.margin, 24);
    // iOS 按 ios.md §5.22 的正文规格。
    final ios = NovelReaderPreferences.initial(platform: TargetPlatform.iOS);
    expect(
      (ios.fontSize, ios.lineHeight, ios.margin, ios.font),
      (19, 1.85, 24, NovelFont.serif),
    );
    expect(ios.paragraphSpacing * ios.fontSize, closeTo(14, .5));
    expect(
      NovelReaderPreferences.initial(platform: TargetPlatform.windows),
      const NovelReaderPreferences(),
    );
  });
}
