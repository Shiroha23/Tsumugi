import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/theme/cupertino_tokens.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/bold_text.dart';
import 'package:tsumugi/shared/ui/cupertino_grouped_page.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/ui/system_symbols.dart';
import 'package:tsumugi/shared/widgets/empty_state.dart';

/// 非空时写成 PNG，供人工查看；字体参数同 cupertino_large_title_test。
const _shotDir = String.fromEnvironment('SHOT_DIR');
const _shotFont = String.fromEnvironment('SHOT_FONT');
const _shotIcons = String.fromEnvironment('SHOT_ICONS');

/// 系统「粗体文字」（docs/design/ios.md §1.3）。
void main() {
  setUpAll(() async {
    if (_shotFont.isEmpty) return;
    for (final (family, path) in [
      ('Roboto', _shotFont),
      (appleSystemFont, _shotFont),
      (Icons.close.fontFamily!, _shotIcons),
    ]) {
      final bytes = File(path).readAsBytesSync();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
  });

  Future<void> pump(
    WidgetTester tester, {
    required bool bold,
    AppPlatformStyle style = AppPlatformStyle.cupertino,
    Widget? home,
  }) async {
    tester.view.physicalSize = const Size(780, 1200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(
            Brightness.light,
            style: style,
            boldText: bold && !systemBoldsFonts,
          ),
          builder: (context, child) => AppPlatformStyleScope(
            style: style,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(boldText: bold),
              child: style == AppPlatformStyle.cupertino
                  ? SystemBoldText(child: child!)
                  : child!,
            ),
          ),
          home:
              home ??
              CupertinoGroupedPage.slivers(
                title: '搜索',
                root: true,
                slivers: [
                  SliverList.list(
                    children: [
                      const CupertinoSearchField(hintText: '搜索收藏和所有源'),
                      const CupertinoSectionHeader(title: '收藏中'),
                      CupertinoGroupRow(
                        title: const Text('第三方许可证'),
                        disclosure: true,
                        onTap: () {},
                      ),
                      const SizedBox(
                        height: 260,
                        child: CupertinoStatusView(
                          icon: Icons.search_rounded,
                          title: '没有找到结果',
                          description: '换个关键词再试。',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (_shotDir.isNotEmpty) {
      await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('shot')),
        );
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shotDir/bold-${style.name}-$bold.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(data!.buffer.asUint8List());
      });
    }
  }

  TextStyle style(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(find.text(text).first).text.style!;

  testWidgets('文字交给 iOS 按原来的字重加粗，图标自己加粗', (tester) async {
    final weights = <bool, List<FontWeight?>>{};
    for (final bold in [false, true]) {
      await pump(tester, bold: bold);
      final styles = [
        for (final text in [
          '搜索',
          '收藏中',
          '没有找到结果',
          '第三方许可证',
          '换个关键词再试。',
          '搜索收藏和所有源',
        ])
          style(tester, text),
      ];
      // 不是这个字体名时，iOS 只加粗英文与数字。
      for (final style in styles) {
        expect(style.fontFamily, appleSystemFont);
      }
      weights[bold] = [for (final style in styles) style.fontWeight];
      for (final icon in [Icons.search_rounded, Icons.chevron_right_rounded]) {
        expect(
          tester.widget<Icon>(find.byIcon(icon).first).shadows,
          bold ? hasLength(8) : isNull,
        );
      }
    }
    expect(weights[true], weights[false]);
    // 大标题、区块标题（20 Semibold）、空状态标题（22 Semibold）。
    expect(weights[true]!.take(3), [
      FontWeight.w700,
      FontWeight.w600,
      FontWeight.w600,
    ]);
    expect(weights[true]!.skip(3), [
      FontWeight.w400,
      FontWeight.w500,
      // 搜索框照苹果 UI Kit 用 Medium（docs/design/ios.md §4.5）。
      FontWeight.w500,
    ]);
  });

  testWidgets('iOS 上画系统给的 SF Symbols，粗体文字换成粗的一套；系统没有的用原图标', (tester) async {
    SystemSymbols.debugAvailable = true;
    addTearDown(SystemSymbols.debugReset);
    final asked = <Object?>[];
    final png = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawPaint(Paint()..color = Colors.black);
      final image = await recorder.endRecording().toImage(108, 54);
      return (await image.toByteData(format: ui.ImageByteFormat.png))!;
    }))!;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel(SystemSymbols.channelName),
      (call) async {
        final args = call.arguments as Map;
        asked.add(args['bold']);
        expect(args['names'], containsAll(['magnifyingglass', 'xmark']));
        return {'magnifyingglass': png.buffer.asUint8List()};
      },
    );
    await tester.runAsync(SystemSymbols.load);
    await pump(tester, bold: false);
    expect(find.byIcon(Icons.search_rounded), findsNothing);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    // 格子 48：字号 36，图形宽 1 em。
    final painted = find.descendant(
      of: find.byType(CupertinoStatusView),
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.size == Size.zero && w.painter != null,
      ),
    );
    expect(
      painted,
      paints..drawImageRect(
        source: const Rect.fromLTWH(0, 0, 108, 54),
        destination: const Rect.fromLTWH(6, 15, 36, 18),
      ),
    );
    await tester.runAsync(() async {
      await pump(tester, bold: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(asked, [false, true]);
    expect(find.byIcon(Icons.search_rounded), findsNothing);
  });

  testWidgets('字距照 HIG：英文界面用原值，中文取一半，不带 Material 的 0.25', (tester) async {
    for (final (locale, factor) in [('en', 1.0), ('zh', .5)]) {
      await pump(
        tester,
        bold: false,
        home: Builder(
          builder: (context) => Localizations.override(
            context: context,
            locale: Locale(locale),
            child: const Column(
              children: [
                CupertinoGroupRow(title: Text('行'), subtitle: Text('副')),
                CupertinoSectionHeader(title: '区块'),
                Text('默认'),
              ],
            ),
          ),
        ),
      );
      double? spacing(String text) => style(tester, text).letterSpacing;
      expect(spacing('行'), -.43 * factor);
      expect(spacing('副'), -.23 * factor);
      expect(spacing('区块'), -.45 * factor);
      expect(spacing('默认') ?? 0, 0);
    }
  });

  testWidgets('彩色图标块里的图形不随粗体文字变粗，也不被图标块撑大', (tester) async {
    const tile = CupertinoIconTile(
      icon: Icons.history_rounded,
      color: Colors.blue,
    );
    const home = Center(
      child: Row(
        children: [
          tile,
          AppIcon(Icons.history_rounded, key: ValueKey('plain')),
        ],
      ),
    );
    // 没有取到系统图形时画字体图标。
    await pump(tester, bold: true, home: home);
    final icons = tester.widgetList<Icon>(find.byType(Icon)).toList();
    expect(icons.first.shadows, isNull);
    expect(icons.last.shadows, hasLength(8));

    // 不清掉的话，const 的图标不会按新的状态重建。
    await tester.pumpWidget(const SizedBox());
    SystemSymbols.debugAvailable = true;
    addTearDown(SystemSymbols.debugReset);
    // 平时的图形宽 108、粗的宽 54，以此区分画的是哪一套。
    final png = <bool, Uint8List>{};
    await tester.runAsync(() async {
      for (final bold in [false, true]) {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawPaint(Paint()..color = Colors.black);
        final image = await recorder.endRecording().toImage(
          bold ? 54 : 108,
          108,
        );
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        png[bold] = data!.buffer.asUint8List();
      }
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel(SystemSymbols.channelName),
      (call) async => {'clock': png[(call.arguments as Map)['bold']]!},
    );
    await tester.runAsync(() async {
      await SystemSymbols.load();
      await SystemSymbols.load(bold: true);
    });
    await pump(tester, bold: true, home: home);
    Finder symbol(Finder of) => find.descendant(
      of: of,
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter != null,
      ),
    );
    // 图标块 30，图形字号 22.5 × 0.75 = 16.875，居中。
    expect(
      symbol(find.byType(CupertinoIconTile)),
      paints..something((method, arguments) {
        if (method != #drawImageRect) return false;
        expect(arguments[1], const Rect.fromLTWH(0, 0, 108, 108));
        expect(
          arguments[2],
          rectMoreOrLessEquals(
            const Rect.fromLTWH(6.5625, 6.5625, 16.875, 16.875),
            epsilon: .001,
          ),
        );
        return true;
      }),
    );
    expect(
      symbol(find.byKey(const ValueKey('plain'))),
      paints..drawImageRect(source: const Rect.fromLTWH(0, 0, 54, 108)),
    );
  });

  testWidgets('控件库写死字体名的弹窗仍强制加粗', (tester) async {
    await pump(
      tester,
      bold: true,
      home: const ForcedBoldText(child: Text('标题')),
    );
    expect(style(tester, '标题').fontWeight, FontWeight.w700);
  });

  testWidgets('Android 仍按系统默认加粗', (tester) async {
    late BuildContext context;
    await pump(
      tester,
      bold: true,
      style: AppPlatformStyle.material,
      home: Builder(
        builder: (value) {
          context = value;
          return const Text('标题');
        },
      ),
    );
    expect(style(tester, '标题').fontWeight, FontWeight.w700);
    expect(
      boldAwareStyle(context, const TextStyle()).fontWeight,
      FontWeight.w700,
    );
    expect(SystemBoldText.of(context), isFalse);
  });

  testWidgets('iOS 27 起自己换字重，标题仍比正文粗', (tester) async {
    debugSystemBoldsFonts = false;
    addTearDown(() => debugSystemBoldsFonts = null);
    await pump(tester, bold: true);
    expect(style(tester, '搜索').fontWeight, FontWeight.w900);
    for (final text in ['收藏中', '没有找到结果']) {
      expect(style(tester, text).fontWeight, FontWeight.w800, reason: text);
    }
    expect(style(tester, '换个关键词再试。').fontWeight, FontWeight.w700);
    expect(style(tester, '第三方许可证').fontWeight, FontWeight.w600);
    expect(style(tester, '搜索收藏和所有源').fontWeight, FontWeight.w700);
  });

  testWidgets('有底的按钮用 Semibold，纯文字按钮不加粗', (tester) async {
    debugSystemBoldsFonts = false;
    addTearDown(() => debugSystemBoldsFonts = null);
    for (final bold in [false, true]) {
      await pump(
        tester,
        bold: bold,
        home: Column(
          children: [
            for (final value in CupertinoActionStyle.values)
              CupertinoActionButton(
                label: value.name,
                style: value,
                onPressed: () {},
              ),
            CupertinoBottomAction(
              child: CupertinoActionButton(
                label: '底部',
                style: CupertinoActionStyle.prominent,
                onPressed: () {},
              ),
            ),
          ],
        ),
      );
      final add = bold ? 200 : 0;
      for (final label in ['prominent', 'filled', 'tinted', '底部']) {
        expect(style(tester, label).fontWeight?.value, 600 + add);
      }
      expect(style(tester, 'plain').fontWeight?.value, 400 + add);
    }
  });

  testWidgets('「我的」页的行标题：iOS 27 起只有中文用 800', (tester) async {
    addTearDown(() => debugSystemBoldsFonts = null);
    Future<Map<String, FontWeight?>> weights({
      required bool bold,
      required bool systemBolds,
    }) async {
      debugSystemBoldsFonts = systemBolds;
      await tester.pumpWidget(const SizedBox());
      await pump(
        tester,
        bold: bold,
        home: CupertinoGroupedPage(
          title: '我的',
          root: true,
          children: [
            CupertinoGroup(
              children: [
                CupertinoGroupRow(
                  title: const SettingsRowTitle('关于 Tsumugi'),
                  value: '关',
                  disclosure: true,
                  onTap: () {},
                ),
              ],
            ),
          ],
        ),
      );
      final result = <String, FontWeight?>{
        'value': style(tester, '关').fontWeight,
      };
      void visit(InlineSpan span, TextStyle? parent) {
        if (span is! TextSpan) return;
        final merged = parent?.merge(span.style) ?? span.style;
        if (span.text case final text?) result[text] = merged?.fontWeight;
        span.children?.forEach((child) => visit(child, merged));
      }

      visit(
        tester.renderObject<RenderParagraph>(find.text('关于 Tsumugi')).text,
        null,
      );
      return result;
    }

    expect(await weights(bold: true, systemBolds: false), {
      '关于': FontWeight.w800,
      ' Tsumugi': FontWeight.w600,
      'value': FontWeight.w600,
    });
    for (final (bold, systemBolds) in [(false, false), (true, true)]) {
      expect(await weights(bold: bold, systemBolds: systemBolds), {
        '关于 Tsumugi': FontWeight.w400,
        'value': FontWeight.w400,
      });
    }
  });

  testWidgets('iOS 27 起没开粗体时字重不变', (tester) async {
    debugSystemBoldsFonts = false;
    addTearDown(() => debugSystemBoldsFonts = null);
    await pump(tester, bold: false);
    expect(style(tester, '搜索').fontWeight, FontWeight.w700);
    expect(style(tester, '第三方许可证').fontWeight, FontWeight.w400);
  });
}
