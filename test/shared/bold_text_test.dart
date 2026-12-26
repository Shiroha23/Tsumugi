import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/bold_text.dart';
import 'package:tsumugi/shared/ui/cupertino_grouped_page.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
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
      ('CupertinoSystemText', _shotFont),
      ('CupertinoSystemDisplay', _shotFont),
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
          theme: buildTheme(Brightness.light, style: style),
          builder: (context, child) => AppPlatformStyleScope(
            style: style,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(boldText: bold),
              child: child!,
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

  FontWeight? weight(WidgetTester tester, Finder finder) =>
      tester.renderObject<RenderParagraph>(finder.first).text.style?.fontWeight;
  Finder glyph(IconData icon) =>
      find.descendant(of: find.byIcon(icon), matching: find.byType(RichText));

  testWidgets('标题比正文更粗，图标一起加粗', (tester) async {
    await pump(tester, bold: false);
    for (final title in ['搜索', '收藏中', '没有找到结果']) {
      expect(weight(tester, find.text(title)), FontWeight.w700, reason: title);
    }
    expect(weight(tester, find.text('第三方许可证')), isNot(FontWeight.w700));
    expect(weight(tester, glyph(Icons.search_rounded)), isNull);

    await pump(tester, bold: true);
    for (final title in ['搜索', '收藏中', '没有找到结果']) {
      expect(weight(tester, find.text(title)), FontWeight.w800, reason: title);
    }
    for (final text in ['第三方许可证', '换个关键词再试。', '搜索收藏和所有源']) {
      expect(weight(tester, find.text(text)), FontWeight.w700, reason: text);
    }
    for (final icon in [Icons.search_rounded, Icons.chevron_right_rounded]) {
      expect(weight(tester, glyph(icon)), FontWeight.w700);
    }
  });

  testWidgets('Android 仍按系统默认加粗', (tester) async {
    const style = TextStyle(fontWeight: FontWeight.w600);
    late BuildContext context;
    await pump(
      tester,
      bold: true,
      style: AppPlatformStyle.material,
      home: Builder(
        builder: (value) {
          context = value;
          return const HeadingText('标题', style: style);
        },
      ),
    );
    expect(weight(tester, find.text('标题')), FontWeight.w700);
    expect(boldAwareStyle(context, style).fontWeight, FontWeight.w700);
    expect(boldIconWeight(context), isNull);
  });
}
