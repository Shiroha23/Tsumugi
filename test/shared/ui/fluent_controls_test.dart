import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/ui/app_page.dart';

Widget _host(Widget child) => AppPlatformStyleScope(
  style: AppPlatformStyle.fluent,
  child: f.FluentApp(
    theme: buildFluentTheme(Brightness.light, null, false),
    builder: (context, child) => Theme(
      data: fluentBridge(f.FluentTheme.of(context), false),
      child: child!,
    ),
    home: Center(child: SizedBox(width: 360, child: child)),
  ),
);

void main() {
  testWidgets('命令栏次要操作只在更多菜单中显示并执行', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _host(
        AppPage(
          title: '示例',
          actions: [
            AppPageAction(icon: Icons.add, label: '新增', onPressed: () {}),
            AppPageAction(
              icon: Icons.refresh,
              label: '重新加载',
              overflow: true,
              onPressed: () => calls++,
            ),
          ],
          body: const SizedBox(),
        ),
      ),
    );
    final bar = tester.widget<f.CommandBar>(find.byType(f.CommandBar));
    expect(bar.primaryItems.single, isA<f.CommandBarButton>());
    expect(bar.secondaryItems.single, isA<f.CommandBarButton>());
    expect(find.text('重新加载'), findsNothing);
    await tester.tap(find.byIcon(f.FluentIcons.more));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重新加载'));
    await tester.pumpAndSettle();
    expect(calls, 1);
  });
  testWidgets('Fluent inputs dispatch selections and preserve progress units', (
    tester,
  ) async {
    var enabled = false;
    var choice = 1;
    var segment = 1;
    var text = '';
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setState) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSwitch(
                value: enabled,
                onChanged: (v) => setState(() => enabled = v),
              ),
              AppSlider(value: .5, onChanged: (_) {}),
              AppDropdown<int>(
                value: 1,
                items: const [AppDropdownItem(value: 1, label: '唯一')],
                onChanged: null,
              ),
              AppRadioGroup<int>(
                value: choice,
                options: const [
                  AppRadioOption(value: 1, label: '甲'),
                  AppRadioOption(value: 2, label: '乙'),
                ],
                onChanged: (v) => setState(() => choice = v!),
              ),
              AppSegmented<int>(
                selected: segment,
                segments: const [
                  AppSegment(value: 1, label: Text('浅色')),
                  AppSegment(value: 2, label: Text('深色')),
                ],
                onChanged: (v) => setState(() => segment = v),
              ),
              AppTextField(onChanged: (value) => text = value),
              const AppProgressRing(value: .25),
              const AppProgressBar(value: .75),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(f.Slider), findsOneWidget);
    expect(find.byType(f.ComboBox<int>), findsOneWidget);
    expect(find.byType(f.RadioButton<int>), findsNWidgets(2));
    expect(find.byType(FluentSelectorBar<int>), findsOneWidget);
    expect(find.byType(f.ToggleButton), findsNothing);
    expect(
      tester.widget<f.ProgressRing>(find.byType(f.ProgressRing)).value,
      25,
    );
    expect(tester.widget<f.ProgressBar>(find.byType(f.ProgressBar)).value, 75);
    await tester.tap(find.byType(f.ToggleSwitch));
    await tester.pumpAndSettle();
    expect(enabled, isTrue);
    await tester.tap(find.text('乙'));
    await tester.pumpAndSettle();
    expect(choice, 2);
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(segment, 2);
    await tester.enterText(find.byType(f.TextBox), '示例');
    expect(text, '示例');
  });
  testWidgets('Fluent dialog and flyout return the selected value', (
    tester,
  ) async {
    int? result;
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppButton(
                onPressed: () async {
                  result = await showAppDialog<int>(
                    context: context,
                    title: const Text('确认'),
                    content: const Text('内容'),
                    actions: [AppDialogAction(label: '继续', onPressed: () => 1)],
                  );
                },
                child: const Text('打开'),
              ),
              AppMenuButton<int>(
                tooltip: '选项',
                items: const [AppMenuItem(value: 2, label: '选择')],
                onSelected: (v) => result = v,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(f.FilledButton), findsOneWidget);
    expect(find.byType(f.IconButton), findsOneWidget);
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.byType(f.ContentDialog), findsOneWidget);
    await tester.tap(find.text('继续'));
    await tester.pumpAndSettle();
    expect(result, 1);
    await tester.tap(find.byType(f.IconButton));
    await tester.pumpAndSettle();
    expect(find.byType(f.MenuFlyout), findsOneWidget);
    await tester.tap(find.text('选择'));
    await tester.pumpAndSettle();
    expect(result, 2);
  });
}
