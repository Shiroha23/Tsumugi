import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/features/novel/reader/novel_reader_page.dart';
import 'package:tsumugi/features/novel/reader/novel_reader_preferences.dart';
import 'package:tsumugi/features/novel/reader/novel_reader_providers.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/content.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/source.dart';

import '../../sources/runtime/runtime_support.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';

const _sourceId = 'com.example.novel';
const _itemId = '/novel/book/1';

/// 第 i 段：`第i段` + 若干“字”，每段长度不同。
String _para(int i) => '第$i段${'字' * (30 + i % 5 * 9)}';

final _c1Text = [for (var i = 0; i < 60; i++) _para(i)].join('\n');

/// 第 [i] 段在 c1 中的起始偏移。
int _offsetOf(int i) {
  var offset = 0;
  for (var k = 0; k < i; k++) {
    offset += _para(k).length + 1;
  }
  return offset;
}

const _detail = Detail(
  id: _itemId,
  title: '青石巷的钟表匠',
  units: [
    Unit(id: 'c1', title: '第一章 倒走的怀表'),
    Unit(id: 'c2', title: '第二章 雨季'),
  ],
);

class _Reader {
  _Reader(this.app);

  final AppHarness app;
  final progress = <NovelReadingProgress>[];
  final fetched = <String>[];

  NovelReadingProgress get last => progress.last;
}

Future<_Reader> _open(
  WidgetTester tester, {
  NovelReaderPreferences prefs = const NovelReaderPreferences(),
  String unitId = 'c1',
  int position = 0,
  AppPlatformStyle? style,
  Size size = const Size(600, 800),
  Brightness appBrightness = Brightness.light,
  ThemeData? theme,
}) async {
  late _Reader reader;
  final app = AppHarness(
    FakeFactory(
      (m) => FakeSource(
        m,
        onDetail: (_) async => _detail,
        onContent: (id) async {
          reader.fetched.add(id);
          return switch (id) {
            'c1' => NovelContent(text: _c1Text, nextPageId: 'c1?p=2'),
            'c1?p=2' => const NovelContent(
              text: '<p>分页后的<b>结尾</b>。</p>',
              html: true,
            ),
            _ => const NovelContent(text: '　　雨季来的时候。\n钟表铺。'),
          };
        },
      ),
    ),
    novelPreferences: MemoryNovelReaderPreferencesStore(prefs),
  );
  reader = _Reader(app);
  await app.install(tester, [
    fakeManifestJson(_sourceId, type: MediaType.novel),
  ]);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: app.container,
      child: MaterialApp(
        theme: theme,
        localizationsDelegates: const [f.FluentLocalizations.delegate],
        home: _withStyle(
          style,
          appBrightness,
          NovelReaderPage(
            sourceId: _sourceId,
            itemId: _itemId,
            unitId: unitId,
            initialPosition: position,
            onProgress: reader.progress.add,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return reader;
}

Widget _withStyle(
  AppPlatformStyle? style,
  Brightness brightness,
  Widget child,
) => style == null
    ? child
    : AppPlatformStyleScope(
        style: style,
        child: f.FluentTheme(
          data: f.FluentThemeData(brightness: brightness),
          child: child,
        ),
      );

Finder _text(String s) => find.textContaining(s, findRichText: true);

ScrollPosition _scroll(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: find.byType(Scrollable),
      ),
    )
    .position;

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _dispose(WidgetTester tester, AppHarness app) async {
  await tester.pumpWidget(const SizedBox());
  app.container.dispose();
  await tester.pumpAndSettle();
  await tester.runAsync(app.db.close);
}

void main() {
  testWidgets('滚动模式：拼接分页、段首缩进、上报进度；读到末尾后进入下一章', (tester) async {
    final r = await _open(tester);
    expect(r.fetched, ['c1', 'c1?p=2']);
    expect(_text('第一章 倒走的怀表'), findsOneWidget);
    expect(_text('　　第0段'), findsOneWidget);
    expect(_text('分页后的结尾。'), findsOneWidget);
    expect(r.last.unitId, 'c1');
    expect(r.last.unitTitle, '第一章 倒走的怀表');
    expect(r.last.position, 0);
    expect(r.last.atEnd, isFalse);
    expect(r.last.length, _c1Text.length + 1 + '分页后的结尾。'.length);

    // 键盘向下翻屏，位置前进。
    await _key(tester, LogicalKeyboardKey.pageDown);
    expect(_scroll(tester).pixels, greaterThan(0));
    final afterPage = r.last.position;
    expect(afterPage, greaterThan(0));

    await _key(tester, LogicalKeyboardKey.end);
    expect(r.last.atEnd, isTrue);
    expect(find.text('下一章：第二章 雨季'), findsOneWidget);

    // 到底后继续向下：进入下一章，从头开始。
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(r.fetched.last, 'c2');
    expect(_text('雨季来的时候。'), findsOneWidget);
    expect(r.last.unitId, 'c2');
    expect(r.last.position, 0);

    // 回到顶部再向上：上一章，定位到末尾。
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(r.last.unitId, 'c1');
    expect(r.last.atEnd, isTrue);
    await _dispose(tester, r.app);
  });

  // docs/design/ios.md §5.22：正文连同页边距最宽 688，居中；点击仍按整页宽。
  for (final mode in NovelReaderMode.values) {
    testWidgets('iPad ${mode.name}：正文限宽居中，两侧空白仍能点', (tester) async {
      final r = await _open(
        tester,
        style: AppPlatformStyle.cupertino,
        size: const Size(1180, 820),
        prefs: NovelReaderPreferences(mode: mode, margin: 24),
      );
      final area = tester.getRect(
        find
            .ancestor(
              of: find.byType(RichText).hitTestable().at(1),
              matching: find.byType(Column),
            )
            .first,
      );
      expect((area.left, area.right), (270, 910));

      final before = r.last.position;
      await tester.tapAt(const Offset(1160, 760));
      await tester.pumpAndSettle();
      expect(r.last.position, greaterThan(before));
      await _dispose(tester, r.app);
    });
  }

  testWidgets('滚动模式：打开时恢复到记录的字符偏移', (tester) async {
    final target = _offsetOf(30) + 5;
    final r = await _open(tester, position: target);
    expect(_scroll(tester).pixels, greaterThan(400));
    expect(r.progress.first.position, target);
    // 视口顶部就在第 30 段附近。
    final top = tester.getTopLeft(_text('第30段')).dy;
    expect(top, lessThan(100));
    expect(top, greaterThan(-200));
    await _dispose(tester, r.app);
  });

  testWidgets('翻页模式：按屏分页、键盘 / 点击翻页，进度为页首偏移', (tester) async {
    final r = await _open(
      tester,
      prefs: const NovelReaderPreferences(mode: NovelReaderMode.paged),
    );
    expect(find.byType(PageView), findsOneWidget);
    final footer = find.textContaining(RegExp(r'^1 / \d+$'));
    expect(footer, findsOneWidget);
    final total = int.parse(
      tester.widget<Text>(footer).data!.split(' / ').last,
    );
    expect(total, greaterThan(3));
    expect(r.last.position, 0);

    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('2 / $total'), findsOneWidget);
    final second = r.last.position;
    expect(second, greaterThan(0));
    // 第二页的第一个字符就是上报的偏移。
    expect(r.last.atEnd, isFalse);

    // 点击右侧三分之一翻到下一页，左侧翻回。
    await tester.tapAt(const Offset(560, 400));
    await tester.pumpAndSettle();
    expect(find.text('3 / $total'), findsOneWidget);
    await tester.tapAt(const Offset(40, 400));
    await tester.pumpAndSettle();
    expect(find.text('2 / $total'), findsOneWidget);
    expect(r.last.position, second);

    await _key(tester, LogicalKeyboardKey.end);
    expect(find.text('$total / $total'), findsOneWidget);
    expect(r.last.atEnd, isTrue);
    await _dispose(tester, r.app);
  });

  for (final style in AppPlatformStyle.values) {
    testWidgets('${style.name} 2.8 倍字号：页眉与页码完整显示，正文让出位置', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.8;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final r = await _open(
        tester,
        prefs: const NovelReaderPreferences(mode: NovelReaderMode.paged),
        style: style,
        size: const Size(390, 844),
        theme: buildTheme(Brightness.light, style: style),
      );
      // 文字需要的高度不超过分到的高度，否则会被裁掉。
      void fits(Finder text) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)),
        );
        expect(
          paragraph.size.height,
          greaterThanOrEqualTo(
            paragraph.getMaxIntrinsicHeight(paragraph.size.width),
          ),
        );
        expect(paragraph.size.height, greaterThan(12 * 2.8));
      }

      final header = find.textContaining('第一章 倒走的怀表').first;
      final footer = find.textContaining(RegExp(r'^1 / \d+$'));
      fits(header);
      fits(footer);
      final body = tester.getRect(
        find
            .ancestor(of: _text('第0段').first, matching: find.byType(ClipRect))
            .first,
      );
      expect(body.top, greaterThanOrEqualTo(tester.getRect(header).bottom));
      expect(body.bottom, lessThanOrEqualTo(tester.getRect(footer).top));
      expect(tester.getRect(footer).bottom, lessThanOrEqualTo(844));

      expect(tester.takeException(), isNull);
      await _dispose(tester, r.app);
    });

    testWidgets('${style.name} 2.8 倍字号：滚动模式的章末不溢出', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.8;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final r = await _open(
        tester,
        style: style,
        size: const Size(390, 844),
        theme: buildTheme(Brightness.light, style: style),
      );
      expect(tester.takeException(), isNull);
      await _dispose(tester, r.app);
    });
  }

  testWidgets('iOS：设置里换背景、字体与页边距；从设置进目录换章', (tester) async {
    final r = await _open(
      tester,
      style: AppPlatformStyle.cupertino,
      size: const Size(390, 844),
      // 表单与菜单在页面之外，要靠主题认出 iOS。
      theme: ThemeData(platform: TargetPlatform.iOS),
    );
    // 正文开头带书名。
    expect(_text('青石巷的钟表匠 · 第一章 倒走的怀表'), findsOneWidget);
    await tester.tapAt(const Offset(195, 422));
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('阅读设置'));
    await tester.pumpAndSettle();
    // 后面压暗 20%，与 iOS 27「图书」的阅读设置相同。
    expect(
      tester
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .last
          .color
          ?.toARGB32(),
      0x33000000,
    );
    NovelReaderPreferences prefs() =>
        r.app.container.read(novelReaderSettingsProvider).value!;

    await tester.tap(find.bySemanticsLabel('浅绿'));
    await tester.pumpAndSettle();
    expect(prefs().theme, NovelReaderTheme.green);

    await tester.tap(find.text('字体'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('宋体 / 衬线'));
    await tester.pumpAndSettle();
    expect(prefs().font, NovelFont.serif);
    // 菜单选完即收起，仍在设置的第一级。
    expect(find.text('宋体 / 衬线'), findsNothing);
    expect(find.text('宋体'), findsOneWidget);

    expect(find.text('20'), findsOneWidget);
    await tester.tap(find.text('页边距'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Slider).last, const Offset(2000, 0));
    await tester.pumpAndSettle();
    expect(prefs().margin, 64);
    await tester.tap(findTooltip('返回').last);
    await tester.pumpAndSettle();

    await tester.tap(findTooltip('目录').last);
    await tester.pumpAndSettle();
    expect(find.text('目录（2）'), findsOneWidget);
    await tester.tap(find.text('第二章 雨季'));
    await tester.pumpAndSettle();
    expect(r.fetched.last, 'c2');
    await _dispose(tester, r.app);
  });

  testWidgets('iOS 深色外观：与表单同色的「深色」圆点有描边', (tester) async {
    final r = await _open(
      tester,
      style: AppPlatformStyle.cupertino,
      size: const Size(390, 844),
      theme: ThemeData(
        brightness: Brightness.dark,
        platform: TargetPlatform.iOS,
      ),
    );
    await tester.tapAt(const Offset(195, 422));
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('阅读设置'));
    await tester.pumpAndSettle();
    BoxDecoration dot(String label) =>
        tester
                .widget<Container>(
                  find.descendant(
                    of: find.bySemanticsLabel(label),
                    matching: find.byType(Container),
                  ),
                )
                .decoration!
            as BoxDecoration;
    expect(dot('深色').border, isNotNull);
    expect(dot('浅绿').border, isNull);
    await _dispose(tester, r.app);
  });

  testWidgets('Fluent 小说设置按钮和四条无刻度滑块', (tester) async {
    const readerTheme = NovelReaderTheme.sepia;
    final r = await _open(
      tester,
      style: AppPlatformStyle.fluent,
      prefs: const NovelReaderPreferences(theme: readerTheme),
    );
    final button = find.byType(WindowReadingSettingsButton);
    final subtleButton = find.widgetWithText(f.HyperlinkButton, 'Aa 阅读设置');
    final theme = f.FluentTheme.of(tester.element(button));
    f.ButtonStyle? buttonStyle() =>
        tester.widget<f.HyperlinkButton>(subtleButton).style;
    expect(buttonStyle()?.foregroundColor?.resolve({}), readerTheme.foreground);
    final detail = tester.widget<f.HyperlinkButton>(
      find.widgetWithText(f.HyperlinkButton, '详情'),
    );
    expect(detail.style?.foregroundColor?.resolve({}), readerTheme.foreground);
    expect(buttonStyle()?.backgroundColor?.resolve({}), Colors.transparent);
    final label = find.text('Aa 阅读设置');
    expect(tester.widget<Text>(label).overflow, isNull);
    expect(tester.getRect(button).contains(tester.getCenter(label)), isTrue);

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      buttonStyle()?.backgroundColor?.resolve({}),
      theme.resources.subtleFillColorSecondary,
    );
    final sliders = tester.widgetList<f.Slider>(find.byType(f.Slider)).toList();
    expect(sliders, hasLength(4));
    expect(sliders.map((slider) => slider.divisions), [28, 14, 20, 30]);
    for (final slider in sliders) {
      final materialSlider = find.descendant(
        of: find.byWidget(slider),
        matching: find.byType(Slider),
      );
      final context = tester.element(materialSlider);
      expect(
        SliderTheme.of(context).tickMarkShape,
        SliderTickMarkShape.noTickMark,
      );
      final control = tester.widget<Slider>(materialSlider);
      expect(
        control.activeColor,
        theme.accentColor.defaultBrushFor(theme.brightness),
      );
      expect(
        control.inactiveColor,
        theme.resources.controlStrongFillColorDefault,
      );
    }
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(f.Slider), findsNothing);
    expect(buttonStyle()?.backgroundColor?.resolve({}), Colors.transparent);
    await _dispose(tester, r.app);
  });

  testWidgets('Fluent 鼠标选择翻页后，方向键直接翻页', (tester) async {
    final r = await _open(tester, style: AppPlatformStyle.fluent);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    Future<void> click(Finder finder) async {
      final position = tester.getCenter(finder);
      await mouse.moveTo(position);
      await mouse.down(position);
      await mouse.up();
      await tester.pumpAndSettle();
    }

    await click(find.byType(WindowReadingSettingsButton));
    final paged = find.widgetWithText(f.RadioButton<NovelReaderMode>, '左右翻页');
    await tester.ensureVisible(paged);
    await click(paged);
    expect(r.app.novelPreferences.value.mode, NovelReaderMode.paged);
    expect(r.last.position, 0);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(r.app.novelPreferences.value.mode, NovelReaderMode.paged);
    expect(r.last.position, greaterThan(0));

    final pagedRadio = tester.widget<RawRadio<NovelReaderMode>>(
      find.descendant(
        of: paged,
        matching: find.byType(RawRadio<NovelReaderMode>),
      ),
    );
    pagedRadio.focusNode.requestFocus();
    await tester.pumpAndSettle();
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(r.app.novelPreferences.value.mode, NovelReaderMode.scroll);
    final scroll = find.widgetWithText(f.RadioButton<NovelReaderMode>, '上下滚动');
    final scrollRadio = tester.widget<RawRadio<NovelReaderMode>>(
      find.descendant(
        of: scroll,
        matching: find.byType(RawRadio<NovelReaderMode>),
      ),
    );
    expect(scrollRadio.focusNode.hasPrimaryFocus, isTrue);

    await click(paged);
    expect(r.app.novelPreferences.value.mode, NovelReaderMode.paged);
    final before = r.last.position;
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(r.app.novelPreferences.value.mode, NovelReaderMode.paged);
    expect(r.last.position, greaterThan(before));
    await _dispose(tester, r.app);
  });

  testWidgets('Fluent 深色应用 + 亮色阅读背景：章末按钮按阅读背景配色', (tester) async {
    final r = await _open(
      tester,
      style: AppPlatformStyle.fluent,
      appBrightness: Brightness.dark,
    );
    final next = find.textContaining('下一章：');
    expect(next, findsOneWidget);
    final theme = f.FluentTheme.of(tester.element(next));
    expect(theme.brightness, Brightness.light);
    await _dispose(tester, r.app);
  });

  testWidgets('Fluent 宽窗口：点击分区按阅读区自身的宽度计算', (tester) async {
    final r = await _open(
      tester,
      prefs: const NovelReaderPreferences(mode: NovelReaderMode.paged),
      style: AppPlatformStyle.fluent,
      size: const Size(1400, 800),
    );
    final area = tester.getRect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == '小说阅读区',
      ),
    );
    // 阅读区比整页窄：这两个点落在阅读区的左、右三分之一，
    // 但按整页宽度算都在中间三分之一（会被误当成切换工具栏）。
    final right = Offset(area.left + area.width * 0.8, area.center.dy);
    final left = Offset(area.left + area.width * 0.2, area.center.dy);
    expect(area.width, lessThan(1400));
    expect(right.dx, inExclusiveRange(1400 / 3, 1400 * 2 / 3));
    expect(left.dx, inExclusiveRange(1400 / 3, 1400 * 2 / 3));
    final footer = find.textContaining(RegExp(r'^1 / \d+$'));
    final total = int.parse(
      tester.widget<Text>(footer).data!.split(' / ').last,
    );
    await tester.tapAt(right);
    await tester.pumpAndSettle();
    expect(find.text('2 / $total'), findsOneWidget);
    await tester.tapAt(left);
    await tester.pumpAndSettle();
    expect(find.text('1 / $total'), findsOneWidget);
    await _dispose(tester, r.app);
  });

  testWidgets('翻页模式：恢复位置；切换到滚动模式后位置不变；偏好被记住', (tester) async {
    final target = _offsetOf(40);
    final r = await _open(
      tester,
      prefs: const NovelReaderPreferences(mode: NovelReaderMode.paged),
      position: target,
    );
    expect(r.last.position, target);
    expect(find.textContaining(RegExp(r'^1 / ')), findsNothing);
    // 包含该偏移的页显示着第 40 段的开头。
    expect(_text('第40段'), findsOneWidget);

    // 中间点击呼出工具栏，打开阅读设置。
    await tester.tapAt(const Offset(300, 400));
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('阅读设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('上下滚动'));
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('米黄'));
    await tester.pumpAndSettle();
    expect(r.app.novelPreferences.value.mode, NovelReaderMode.scroll);
    expect(r.app.novelPreferences.value.theme, NovelReaderTheme.sepia);

    // 关闭设置面板。
    await tester.tapAt(const Offset(300, 20));
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsNothing);
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(r.last.position, target);
    expect(_scroll(tester).pixels, greaterThan(400));
    await _dispose(tester, r.app);
  });

  testWidgets('滚动模式：窗口宽度变化后按字符偏移恢复位置', (tester) async {
    final target = _offsetOf(30);
    final r = await _open(tester, position: target);
    expect(r.last.position, target);
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    expect(r.last.position, target);
    final top = tester.getTopLeft(_text('第30段')).dy;
    expect(top, lessThan(100));
    expect(top, greaterThan(-200));
    await _dispose(tester, r.app);
  });

  testWidgets('改字号后重新分页，保持当前位置', (tester) async {
    final target = _offsetOf(25);
    final r = await _open(
      tester,
      prefs: const NovelReaderPreferences(mode: NovelReaderMode.paged),
      position: target,
    );
    final before = tester
        .widget<Text>(find.textContaining(RegExp(r'^\d+ / \d+$')))
        .data!;
    await r.app.container
        .read(novelReaderSettingsProvider.notifier)
        .change((p) => p.copyWith(fontSize: 30));
    await tester.pumpAndSettle();
    final after = tester
        .widget<Text>(find.textContaining(RegExp(r'^\d+ / \d+$')))
        .data!;
    expect(after, isNot(before));
    expect(
      int.parse(after.split(' / ').last),
      greaterThan(int.parse(before.split(' / ').last)),
    );
    expect(_text('第25段'), findsOneWidget);
    expect(r.app.novelPreferences.value.fontSize, 30);
    await _dispose(tester, r.app);
  });

  testWidgets('目录跳转', (tester) async {
    final r = await _open(tester);
    await tester.tapAt(const Offset(300, 400));
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('目录'));
    await tester.pumpAndSettle();
    expect(find.text('目录（2）'), findsOneWidget);
    await tester.tap(find.text('第二章 雨季').last);
    await tester.pumpAndSettle();
    expect(r.fetched.last, 'c2');
    expect(r.last.unitId, 'c2');
    expect(_text('钟表铺。'), findsOneWidget);
    await _dispose(tester, r.app);
  });

  testWidgets('正文加载失败显示错误与重试', (tester) async {
    var fail = true;
    final app = AppHarness(
      FakeFactory(
        (m) => FakeSource(
          m,
          onDetail: (_) async => _detail,
          onContent: (_) => fail
              ? Future.error(
                  const SourceException(SourceErrorCode.http, null, 500),
                )
              : Future.value(const NovelContent(text: '恢复了')),
        ),
      ),
    );
    await app.install(tester, [
      fakeManifestJson(_sourceId, type: MediaType.novel),
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: const MaterialApp(
          home: NovelReaderPage(
            sourceId: _sourceId,
            itemId: _itemId,
            unitId: 'c1',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('服务器返回错误（HTTP 500）'), findsOneWidget);
    // 正文失败时工具栏常驻：可以返回、换章、打开目录。
    expect(findTooltip('返回'), findsOneWidget);
    expect(findTooltip('目录'), findsOneWidget);
    expect(findTooltip('下一章'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(_text('恢复了'), findsOneWidget);
    await _dispose(tester, app);
  });
}
