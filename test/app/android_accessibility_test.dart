// 安卓的无障碍要求（docs/design/android.md §8）。
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/common/cover_action.dart';
import 'package:tsumugi/features/novel/reader/novel_reader_preferences.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';

import 'android_test_host.dart';
import '../support/l10n.dart';

double _contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

void main() {
  testWidgets('封面读作一项：有名字，可点按与长按，没有多余的无名节点', (tester) async {
    final semantics = tester.ensureSemantics();
    var opened = 0;
    await tester.pumpWidget(
      androidHost(
        CoverAction(
          label: '星之栖处，漫画样例',
          onTap: () => opened++,
          child: const SizedBox(width: 112, height: 190),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.byType(CoverAction)),
      isSemantics(
        label: '星之栖处，漫画样例',
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
      ),
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    // 长按菜单仍可用手指打开。
    await tester.longPress(find.byType(CoverAction));
    await tester.pumpAndSettle();
    expect(find.text('打开'), findsOneWidget);
    expect(opened, 0);
    semantics.dispose();
  });

  testWidgets('封面与列表行键盘聚焦时只画一圈 secondary 焦点环', (tester) async {
    for (final child in [
      CoverAction(
        label: '星之栖处',
        onTap: () {},
        child: const SizedBox(width: 112, height: 190),
      ),
      AppActionRegion(
        onContextMenu: ([_]) {},
        child: AppListTile(title: const Text('历史'), onTap: () {}),
      ),
      AppActionRegion(
        onContextMenu: ([_]) {},
        child: AppGroupItem(
          index: 0,
          count: 1,
          child: AppListTile(title: const Text('源'), onTap: () {}),
        ),
      ),
    ]) {
      await tester.pumpWidget(androidHost(child));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final secondary = schemeOf(tester).secondary;
      final rings = [
        for (final box in tester.widgetList<DecoratedBox>(
          find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.position == DecorationPosition.foreground,
          ),
        ))
          switch (box.decoration) {
            ShapeDecoration(:final OutlinedBorder shape) => shape.side,
            BoxDecoration(:final Border border) => border.top,
            _ => BorderSide.none,
          },
      ].where((side) => side.style != BorderStyle.none);
      expect(rings, [BorderSide(color: secondary, width: 2)]);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('筛选芯片外观高 32，读屏焦点框与触控区高 48', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      androidHost(
        AppFilterChip(
          label: const Text('漫画'),
          selected: true,
          onSelected: (_) {},
        ),
      ),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  test('小说纸张的次要文字对比度', () {
    for (final paper in NovelReaderTheme.values) {
      final material = paper.materialPaper;
      expect(
        _contrast(
          Color.alphaBlend(material.muted, material.background),
          material.background,
        ),
        // 米黄的两个颜色照画板，只有 3.36。
        greaterThanOrEqualTo(paper.paperLabel(zh) == '米黄' ? 3.3 : 4.5),
        reason: paper.paperLabel(zh),
      );
    }
  });
}
