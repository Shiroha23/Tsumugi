import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';

/// 取值见 docs/design/windows.md §4，出处为 WinUI 3 各控件的 themeresources.xaml。
void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    f.FluentApp(
      theme: buildFluentTheme(Brightness.light, null, false),
      home: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [child]),
      ),
    ),
  );

  testWidgets('下拉框：文字左 12、箭头右 14；下拉项行距 36、没有对勾', (tester) async {
    await pump(
      tester,
      SizedBox(
        width: 200,
        child: f.ComboBox<int>(
          isExpanded: true,
          value: 1,
          onChanged: (_) {},
          items: [
            for (var i = 0; i < 3; i++)
              f.ComboBoxItem(value: i, child: Text('选项 $i')),
          ],
        ),
      ),
    );
    final control = tester.getRect(find.byType(f.ComboBox<int>));
    expect(control.height, 32);
    expect(tester.getRect(find.text('选项 1')).left - control.left, 12);
    final glyph = tester.getRect(
      find.descendant(
        of: find.byType(f.ComboBox<int>),
        matching: find.byType(f.WindowsIcon),
      ),
    );
    expect(glyph.size, const Size(12, 12));
    expect(control.right - glyph.right, 14);

    await tester.tap(find.byType(f.ComboBox<int>));
    await tester.pumpAndSettle();
    final first = tester.getRect(find.text('选项 0'));
    final third = tester.getRect(find.text('选项 2'));
    expect(third.top - first.top, 72);
    final pill = find.byKey(const ValueKey('combo-box-selection-indicator'));
    expect(tester.getSize(pill), const Size(3, 16));
    expect(first.left - tester.getRect(pill).left, 11);
    expect(find.byIcon(f.WindowsIcons.check_mark), findsNothing);
  });

  testWidgets('对话框只有一个按钮时占右半边', (tester) async {
    await pump(
      tester,
      f.ContentDialog(
        title: const Text('标题'),
        content: const Text('说明'),
        actions: [f.Button(onPressed: () {}, child: const Text('关闭'))],
      ),
    );
    final dialog = tester.getRect(
      find
          .ancestor(of: find.text('标题'), matching: find.byType(Container))
          .first,
    );
    final button = tester.getRect(find.byType(f.Button));
    expect(button.left, closeTo(dialog.center.dx + 4, .5));
  });

  testWidgets('滑块控件 32 高，滑块 18', (tester) async {
    await pump(
      tester,
      SizedBox(width: 200, child: f.Slider(value: 50, onChanged: (_) {})),
    );
    final theme = f.SliderTheme.of(tester.element(find.byType(f.Slider)));
    expect(theme.thumbRadius!.resolve({}), 9);
  });

  test('列表行底色：选中后悬停变浅，按下恢复', () {
    final colors = buildFluentTheme(Brightness.light, null, false).resources;
    Color fill(Set<WidgetState> s, bool selected) =>
        fluentListItemFill(colors, s, selected: selected);
    expect(fill({}, false), colors.subtleFillColorTransparent);
    expect(fill({WidgetState.hovered}, false), colors.subtleFillColorSecondary);
    expect(fill({WidgetState.pressed}, false), colors.subtleFillColorTertiary);
    expect(fill({}, true), colors.subtleFillColorSecondary);
    expect(fill({WidgetState.hovered}, true), colors.subtleFillColorTertiary);
    expect(fill({WidgetState.pressed}, true), colors.subtleFillColorSecondary);
  });
}
