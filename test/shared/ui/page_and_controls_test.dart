import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/app_page.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../../tooltip_finder.dart';

Widget _host(Widget child, {TargetPlatform platform = TargetPlatform.iOS}) =>
    MaterialApp(
      localizationsDelegates: const [f.FluentLocalizations.delegate],
      builder: (_, child) =>
          f.FluentTheme(data: f.FluentThemeData(), child: child!),
      theme: buildTheme(
        Brightness.light,
        style: AppPlatformStyle.forPlatform(platform),
      ).copyWith(platform: platform),
      home: child,
    );

void main() {
  testWidgets('风格跟随主题平台，注入后控件使用指定风格', (tester) async {
    const control = AppIconButton(
      label: '添加',
      icon: Icon(Icons.add),
      onPressed: null,
    );
    final button = find.byType(AppIconButton);
    for (final platform in TargetPlatform.values) {
      await tester.pumpWidget(
        _host(const Scaffold(body: control), platform: platform),
      );
      await tester.pumpAndSettle();
      expect(
        AppPlatformStyle.of(tester.element(button)),
        const {
          TargetPlatform.android: AppPlatformStyle.material,
          TargetPlatform.windows: AppPlatformStyle.fluent,
          TargetPlatform.iOS: AppPlatformStyle.cupertino,
          TargetPlatform.macOS: AppPlatformStyle.material,
          TargetPlatform.linux: AppPlatformStyle.material,
          TargetPlatform.fuchsia: AppPlatformStyle.material,
        }[platform],
      );
    }
    for (final style in AppPlatformStyle.values) {
      await tester.pumpWidget(
        _host(
          AppPlatformStyleScope(
            style: style,
            child: const Scaffold(body: control),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(AppPlatformStyle.of(tester.element(button)), style);
      if (style == AppPlatformStyle.fluent) {
        expect(find.byType(f.IconButton), findsOneWidget);
      } else {
        expect(tester.getSize(button).height, 48);
      }
    }
  });

  testWidgets('下拉菜单显示选中项，切换后禁用无法打开', (tester) async {
    var selected = 1;
    await tester.pumpWidget(
      _host(
        Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AppDropdown<int>(
              semanticLabel: '范围',
              value: selected,
              items: const [
                AppDropdownItem(value: 1, label: '甲'),
                AppDropdownItem(value: 2, label: '乙'),
              ],
              onChanged: selected == 2
                  ? null
                  : (value) => setState(() => selected = value!),
            ),
          ),
        ),
      ),
    );
    expect(find.text('甲'), findsOneWidget);
    await tester.tap(find.text('甲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('乙').last);
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(find.text('乙'), findsOneWidget);
    await tester.tap(find.text('乙'));
    await tester.pumpAndSettle();
    expect(find.text('甲'), findsNothing);
  });

  testWidgets('单选组切换后禁用，保留选中项', (tester) async {
    var selected = 1;
    await tester.pumpWidget(
      _host(
        Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AppRadioGroup<int>(
              value: selected,
              options: const [
                AppRadioOption(value: 1, label: '甲'),
                AppRadioOption(value: 2, label: '乙', subtitle: '说明'),
              ],
              onChanged: selected == 2
                  ? null
                  : (value) => setState(() => selected = value!),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>)).groupValue,
      1,
    );
    await tester.tap(find.text('乙'));
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(
      tester
          .widget<RadioListTile<int>>(find.byType(RadioListTile<int>).first)
          .enabled,
      false,
    );
    await tester.tap(find.text('甲'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>)).groupValue,
      2,
    );
  });

  testWidgets('页面标题、读屏、按钮与更多操作', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(
      _host(
        AppPage(
          title: '标题',
          body: const Text('正文'),
          actions: [
            AppPageAction(
              icon: Icons.add,
              label: '添加',
              onPressed: () => calls.add('添加'),
            ),
            AppPageAction(
              icon: Icons.edit,
              label: '编辑',
              overflow: true,
              onPressed: () => calls.add('编辑'),
            ),
          ],
        ),
      ),
    );
    expect(find.text('标题'), findsOneWidget);
    expect(find.bySemanticsLabel('添加'), findsOneWidget);
    await tester.tap(findTooltip('添加'));
    expect(find.text('编辑'), findsNothing);
    await tester.tap(findTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(calls, ['添加', '编辑']);
  });

  testWidgets('滚动模式固定标题栏', (tester) async {
    await tester.pumpWidget(
      _host(
        const AppPage.sliver(
          title: '详情',
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(height: 1200, child: Text('正文')),
            ),
          ],
        ),
      ),
    );
    expect(find.text('正文'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('详情').hitTestable(), findsOneWidget);
  });
}
