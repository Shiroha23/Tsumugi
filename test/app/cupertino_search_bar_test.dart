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

/// 筛选本页列表的搜索框（docs/design/ios.md §4.5）：iPhone 浮在标签栏上方。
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

  const tabBar = 104.0;
  final field = find.byType(CupertinoSearchBar);
  final text = TextEditingController();
  tearDownAll(text.dispose);

  Future<List<String>> pump(
    WidgetTester tester, {
    bool native = true,
    bool bar = true,
  }) async {
    text.clear();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(top: 54, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 54, bottom: 34);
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
              // 与外壳相同：页面在标签栏所在的 Scaffold 里。
              home: Scaffold(
                extendBody: true,
                bottomNavigationBar: bar
                    ? const SizedBox(height: tabBar)
                    : null,
                body: CupertinoGroupedPage.slivers(
                  title: '第三方许可证',
                  gap: 12,
                  listSearch: CupertinoListSearch(
                    hintText: '搜索包名',
                    controller: text,
                    onChanged: changes.add,
                  ),
                  slivers: [
                    const SliverToBoxAdapter(child: Text('按包名排序。')),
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
      ),
    );
    await tester.pumpAndSettle();
    return changes;
  }

  testWidgets('浮在标签栏上方，一直是玻璃；滚动时不动，列表末尾不被挡住', (tester) async {
    await pump(tester);
    const rest = Rect.fromLTRB(16, 844 - tabBar - 48, 374, 844 - tabBar);
    expect(tester.getRect(field), rest);
    expect(glass, findsOneWidget);
    expect(tester.widget<CupertinoSearchField>(input).fill, 0);
    await shot(tester, 'rest');

    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -4000),
      9000,
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(field), rest);
    expect(tester.getRect(find.text('package_39')).bottom, lessThan(rest.top));
    await shot(tester, 'end');
  });

  testWidgets('键盘弹出时停在键盘上方 8；收起后回到标签栏上方', (tester) async {
    await pump(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final row = tester.getTopLeft(find.text('package_12')).dy;
    await tester.tap(input);
    // 键盘逐帧升起，搜索框跟着移动，不跳。
    var last = tester.getRect(field).bottom;
    for (var height = 0.0; height <= 336; height += 12) {
      tester.view.padding = FakeViewPadding(
        top: 54,
        bottom: height > 34 ? 0 : 34 - height,
      );
      tester.view.viewInsets = FakeViewPadding(bottom: height);
      await tester.pump(const Duration(milliseconds: 16));
      final bottom = tester.getRect(field).bottom;
      expect(bottom, lessThanOrEqualTo(last));
      expect(last - bottom, lessThan(20));
      expect(bottom, lessThanOrEqualTo(844 - height));
      last = bottom;
    }
    await tester.pumpAndSettle();
    expect(tester.getRect(field).bottom, 844 - 336 - 8);
    expect(tester.getTopLeft(find.text('package_12')).dy, row);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    await shot(tester, 'keyboard');

    tester.view.viewInsets = FakeViewPadding.zero;
    tester.view.padding = const FakeViewPadding(top: 54, bottom: 34);
    await tester.pumpAndSettle();
    expect(tester.getRect(field).bottom, 844 - tabBar);
  });

  testWidgets('没有标签栏时离屏幕左、右、下边 28；键盘升起时过渡到页边距', (tester) async {
    await pump(tester, bar: false);
    const rest = Rect.fromLTRB(28, 844 - 28 - 48, 390 - 28, 844 - 28);
    expect(tester.getRect(field), rest);
    await shot(tester, 'rest-no-bar');
    await tester.tap(input);
    var last = rest;
    for (var height = 0.0; height <= 336; height += 12) {
      tester.view.padding = FakeViewPadding(
        top: 54,
        bottom: height > 34 ? 0 : 34 - height,
      );
      tester.view.viewInsets = FakeViewPadding(bottom: height);
      await tester.pump(const Duration(milliseconds: 16));
      final rect = tester.getRect(field);
      expect(rect.bottom, lessThanOrEqualTo(last.bottom));
      expect(rect.left, lessThanOrEqualTo(last.left));
      expect(rect.bottom, lessThanOrEqualTo(844 - height));
      last = rect;
    }
    await tester.pumpAndSettle();
    expect(tester.getRect(field).bottom, 844 - 336 - 8);
    expect(tester.getRect(field).left, 16);
    await shot(tester, 'keyboard-no-bar');

    tester.view.viewInsets = FakeViewPadding.zero;
    tester.view.padding = const FakeViewPadding(top: 54, bottom: 34);
    await tester.pumpAndSettle();
    expect(tester.getRect(field).bottom, rest.bottom);
  });

  testWidgets('点开出现 ✕；有文字时收起键盘仍保留；点 ✕ 清空', (tester) async {
    final changes = await pump(tester);
    await tester.tap(input);
    await tester.pumpAndSettle();
    final cancel = find.byType(CupertinoSearchCancel);
    expect(
      tester.getRect(find.bySemanticsLabel('取消')).center.dx,
      closeTo(374 - 24, .5),
    );
    expect(tester.getRect(input).right, closeTo(374 - 58, .5));

    await tester.enterText(find.byType(EditableText), 'abc');
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    expect(cancel, findsOneWidget);

    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(changes, ['abc', '']);
    expect(cancel, findsNothing);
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

  testWidgets('iOS 26 以前是灰底，后面是页面底色，右侧是文字「取消」', (tester) async {
    await pump(tester, native: false);
    expect(tester.getRect(field).bottom, 844 - tabBar - 8);
    await tester.tap(input);
    await tester.pumpAndSettle();
    expect(glass, findsNothing);
    expect(tester.widget<CupertinoSearchField>(input).fill, 1);
    expect(find.text('取消'), findsOneWidget);
    await shot(tester, 'old');
  });
}
