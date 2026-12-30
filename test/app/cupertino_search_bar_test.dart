import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/cupertino_grouped_page.dart';
import 'package:tsumugi/shared/ui/cupertino_search_bar.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

/// 非空时写成 PNG，供人工查看；参数同 cupertino_large_title_test。
const _shotDir = String.fromEnvironment('SHOT_DIR');
const _shotFont = String.fromEnvironment('SHOT_FONT');
const _shotIcons = String.fromEnvironment('SHOT_ICONS');

/// 分组页面里停在导航栏下缘的搜索框（docs/design/ios.md §4.5）。
void main() {
  setUpAll(() async {
    if (_shotFont.isEmpty) return;
    for (final (family, path) in [
      ('.AppleSystemUIFont', _shotFont),
      ('CupertinoSystemText', _shotFont),
      ('CupertinoSystemDisplay', _shotFont),
      (Icons.close.fontFamily!, _shotIcons),
    ]) {
      final bytes = File(path).readAsBytesSync();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  final shotKey = GlobalKey();
  final glass = find.byKey(const ValueKey('search-glass'));
  final input = find.byKey(const ValueKey('search-input'));

  Future<void> shot(WidgetTester tester, String name) async {
    if (_shotDir.isEmpty) return;
    final boundary =
        shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$_shotDir/$name.png');
      await file.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
    });
  }

  Future<List<String>> pump(WidgetTester tester, {bool native = true}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final changes = <String>[];
    await tester.pumpWidget(
      RepaintBoundary(
        key: shotKey,
        child: AppPlatformStyleScope(
          style: AppPlatformStyle.cupertino,
          child: AppNativeControlsScope(
            enabled: native,
            child: MaterialApp(
              theme: buildTheme(
                Brightness.light,
                style: AppPlatformStyle.cupertino,
              ),
              home: CupertinoGroupedPage.slivers(
                title: '第三方许可证',
                gap: 12,
                slivers: [
                  const SliverToBoxAdapter(child: Text('按包名排序。')),
                  CupertinoPinnedSearch(
                    hintText: '搜索包名',
                    onChanged: changes.add,
                  ),
                  CupertinoSliverGroup(
                    itemCount: 40,
                    itemBuilder: (_, i) => CupertinoGroupRow(
                      title: Text('package_$i'),
                      value: '1 条',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return changes;
  }

  testWidgets('滚动时停在导航栏下缘并变成玻璃，滚回顶部恢复灰底', (tester) async {
    await pump(tester);
    final view = tester.getRect(find.byType(CustomScrollView));
    expect(glass, findsNothing);
    expect(tester.widget<CupertinoSearchField>(input).fill, 1);
    expect(tester.getTopLeft(input).dy, greaterThan(kToolbarHeight + 16));
    await shot(tester, 'top');

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // 灰底在玻璃上面淡出，玻璃一直完整。
    expect(glass, findsOneWidget);
    expect(tester.widget<CupertinoSearchField>(input).fill, closeTo(.5, .15));
    await tester.pumpAndSettle();
    expect(view.top, 0, reason: '内容从导航栏下面滚过');
    expect(tester.getTopLeft(input).dy, kToolbarHeight);
    expect(tester.widget<CupertinoSearchField>(input).fill, 0);
    expect(tester.getSize(glass), const Size(358, 44));
    await shot(tester, 'pinned');

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(glass, findsNothing);
  });

  testWidgets('点开变成玻璃并出现 ✕；有文字时收起键盘仍保留；点 ✕ 清空', (tester) async {
    final changes = await pump(tester);
    await tester.tap(input);
    await tester.pumpAndSettle();
    final cancel = find.byType(CupertinoSearchCancel);
    expect(glass, findsOneWidget);
    expect(
      tester.getRect(find.bySemanticsLabel('取消')).center.dx,
      closeTo(374 - 22, .5),
    );
    expect(tester.getRect(input).right, closeTo(374 - 54, .5));

    await tester.enterText(find.byType(EditableText), 'abc');
    await shot(tester, 'searching');
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    expect(cancel, findsOneWidget);

    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(changes, ['abc', '']);
    expect(cancel, findsNothing);
    expect(glass, findsNothing);
    expect(tester.getRect(input).right, 374);
  });

  testWidgets('没有文字时点别处就退出', (tester) async {
    await pump(tester);
    await tester.tap(input);
    await tester.pumpAndSettle();
    await tester.tap(find.text('package_3'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoSearchCancel), findsNothing);
  });

  testWidgets('滚动后点开，位置不跳、焦点还在', (tester) async {
    await pump(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final row = tester.getTopLeft(find.text('package_10')).dy;
    await tester.tap(input);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('package_10')).dy, row);
    expect(find.byType(CupertinoSearchCancel), findsOneWidget);
  });

  testWidgets('iOS 26 以前一直是灰底，右侧是文字「取消」', (tester) async {
    await pump(tester, native: false);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(input);
    await tester.pumpAndSettle();
    expect(glass, findsNothing);
    expect(tester.widget<CupertinoSearchField>(input).fill, 1);
    expect(find.text('取消'), findsOneWidget);
  });
}
