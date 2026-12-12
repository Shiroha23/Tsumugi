import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/adaptive/apple_native.dart';

Widget _host(AppPlatformStyle style, Widget child) => MaterialApp(
  theme: buildTheme(Brightness.light)
      .copyWith(platform: TargetPlatform.windows),
  home: Scaffold(
    body: AppPlatformStyleScope(
      style: style,
      child: Center(child: SizedBox(width: 300, child: child)),
    ),
  ),
);

Widget _open(Future<void> Function(BuildContext) callback) => Builder(
  builder: (context) =>
      TextButton(onPressed: () => callback(context), child: const Text('打开')),
);

void main() {
  testWidgets('style follows the theme platform and can be overridden', (
    tester,
  ) async {
    for (final platform in TargetPlatform.values) {
      late AppPlatformStyle resolved;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          themeAnimationDuration: Duration.zero,
          home: Builder(
            builder: (context) {
              resolved = AppPlatformStyle.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(resolved, switch (platform) {
        TargetPlatform.iOS ||
        TargetPlatform.macOS => AppPlatformStyle.cupertino,
        _ => AppPlatformStyle.tsumugi,
      });
    }
    await tester.pumpWidget(
      _host(
        AppPlatformStyle.cupertino,
        Builder(
          builder: (context) {
            expect(AppPlatformStyle.of(context), AppPlatformStyle.cupertino);
            return const SizedBox();
          },
        ),
      ),
    );
  });

  test('iOS glass starts at version 26', () {
    for (final version in [15, 25, 26, 27]) {
      expect(
        AppPlatformStyle.resolve(TargetPlatform.iOS, iosMajor: version),
        version >= 26
            ? AppPlatformStyle.cupertinoGlass
            : AppPlatformStyle.cupertino,
      );
    }
    expect(
      AppPlatformStyle.resolve(TargetPlatform.macOS),
      AppPlatformStyle.cupertino,
    );
    expect(
      AppPlatformStyle.resolve(TargetPlatform.android, iosMajor: 26),
      AppPlatformStyle.tsumugi,
    );
    expect(
      AppPlatformStyle.resolve(TargetPlatform.windows, iosMajor: 26),
      AppPlatformStyle.tsumugi,
    );
  });

  testWidgets('glass controls build with the package widget-test fallback', (
    tester,
  ) async {
    PlatformVersion.debugForceFallbacks = true;
    addTearDown(PlatformVersion.reset);
    await tester.pumpWidget(
      _host(
        AppPlatformStyle.cupertinoGlass,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppSwitch(value: true, onChanged: null),
            const AppSwitchTile(
              title: Text('播放'),
              value: false,
              onChanged: null,
            ),
            const AppSwitch(
              value: false,
              onChanged: null,
              inScrollingList: true,
            ),
            const AppSlider(value: 0.5, onChanged: null),
            const AppSegmented<int>(
              selected: 0,
              onChanged: null,
              segments: [
                AppSegment(value: 0, label: Text('系统')),
                AppSegment(value: 1, label: Text('深色')),
              ],
            ),
            const AppButton(onPressed: null, child: Text('应用')),
            AppIconButton(
              label: '关闭',
              icon: const Icon(Icons.close),
              onPressed: () {},
            ),
            AppMenuButton<int>(
              tooltip: '操作',
              items: const [AppMenuItem(value: 1, label: '删除')],
              onSelected: (_) {},
            ),
            const AppTextField(labelText: '名称'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CNSwitch), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byWidgetPredicate((w) => w is AppSwitch && w.inScrollingList),
        matching: find.byType(CupertinoSwitch),
      ),
      findsOneWidget,
    );
    expect(find.byType(CNSlider), findsOneWidget);
    expect(find.byType(CNSegmentedControl), findsOneWidget);
    expect(find.byType(CNButton), findsNWidgets(2));
    expect(find.byType(CNPopupMenuButton), findsOneWidget);
    expect(find.byType(CupertinoTextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('glass action sheet and alert return the selected action', (
    tester,
  ) async {
    for (final sheet in [true, false]) {
      int? selection;
      await tester.pumpWidget(
        _host(
          AppPlatformStyle.cupertinoGlass,
          _open((context) async {
            final actions = [AppDialogAction(label: '确定', onPressed: () => 7)];
            selection = sheet
                ? await showAppActionSheet(context: context, actions: actions)
                : await showAppDialog(
                    context: context,
                    title: const Text('操作'),
                    content: const Text('继续执行？'),
                    actions: actions,
                    barrierDismissible: false,
                  );
          }),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(
        find.byType(sheet ? CupertinoActionSheet : CupertinoAlertDialog),
        findsOneWidget,
      );
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(selection, 7);
    }
  });

  for (final style in [AppPlatformStyle.cupertino, AppPlatformStyle.tsumugi]) {
    final cupertino = style == AppPlatformStyle.cupertino;

    testWidgets('$style 菜单保留操作结果，取消不触发操作', (tester) async {
      final selected = <int>[];
      await tester.pumpWidget(
        _host(
          style,
          AppMenuButton<int>(
            tooltip: '操作菜单',
            items: const [
              AppMenuItem(value: 1, label: '删除', isDestructive: true),
            ],
            onSelected: selected.add,
          ),
        ),
      );
      await tester.tap(find.byTooltip('操作菜单'));
      await tester.pumpAndSettle();
      if (cupertino) {
        expect(find.byType(CupertinoActionSheet), findsOneWidget);
        await tester.tap(find.text('取消'));
      } else {
        final item = tester.widget<PopupMenuItem<int>>(
          find.byType(PopupMenuItem<int>),
        );
        expect(item.value, 1);
        await tester.tapAt(const Offset(5, 5));
      }
      await tester.pumpAndSettle();
      expect(selected, isEmpty);
      await tester.tap(find.byTooltip('操作菜单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(selected, [1]);
    });

    testWidgets('$style 输入框提交并显示错误文字', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      String? submitted;
      await tester.pumpWidget(
        _host(
          style,
          AppTextField(
            labelText: '密码',
            hintText: '请输入密码',
            controller: controller,
            obscureText: true,
            errorText: '密码不能为空',
            textInputAction: TextInputAction.done,
            onSubmitted: (value) => submitted = value,
          ),
        ),
      );
      expect(
        cupertino ? find.byType(CupertinoTextField) : find.byType(TextField),
        findsOneWidget,
      );
      expect(find.text('密码'), findsOneWidget);
      expect(find.text('密码不能为空'), findsOneWidget);
      await tester.enterText(find.byType(AppTextField), '测试密码');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      expect(submitted, '测试密码');
      expect(controller.text, '测试密码');
    });

    testWidgets('$style switch toggles and exposes its state', (tester) async {
      var value = false;
      await tester.pumpWidget(
        _host(
          style,
          StatefulBuilder(
            builder: (context, setState) => Center(
              child: AppSwitch(
                semanticLabel: '自动同步',
                value: value,
                onChanged: (next) => setState(() => value = next),
              ),
            ),
          ),
        ),
      );
      expect(
        find.byType(cupertino ? CupertinoSwitch : TextButton),
        findsOneWidget,
      );
      final toggle = find.bySemanticsLabel('自动同步');
      expect(
        tester.getSemantics(toggle),
        isSemantics(isToggled: false, hasTapAction: true),
      );
      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();
      expect(value, isTrue);
      expect(tester.getSemantics(toggle), isSemantics(isToggled: true));
    });

    testWidgets(
      '$style switch tile works from its title and announces the row',
      (tester) async {
        var value = true;
        await tester.pumpWidget(
          _host(
            style,
            StatefulBuilder(
              builder: (context, setState) => AppSwitchTile(
                title: const Text('后台播放'),
                subtitle: const Text('锁屏后继续'),
                value: value,
                onChanged: (next) => setState(() => value = next),
              ),
            ),
          ),
        );
        expect(
          find.byType(cupertino ? CupertinoSwitch : TextButton),
          findsOneWidget,
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(RegExp('后台播放'))),
          isSemantics(isToggled: true, hasTapAction: true),
        );
        await tester.tap(find.text('后台播放'));
        await tester.pumpAndSettle();
        expect(value, isFalse);
      },
    );

    testWidgets('$style slider announces its value and commits a drag', (
      tester,
    ) async {
      var value = 0.5;
      double? committed;
      await tester.pumpWidget(
        _host(
          style,
          StatefulBuilder(
            builder: (context, setState) => AppSlider(
              semanticLabel: '章节进度',
              value: value,
              divisions: 10,
              onChanged: (next) => setState(() => value = next),
              onChangeEnd: (next) => committed = next,
            ),
          ),
        ),
      );
      final slider = find.byType(cupertino ? CupertinoSlider : Slider);
      expect(slider, findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('章节进度')),
        isSemantics(value: '50%', isSlider: true, hasIncreaseAction: true),
      );
      await tester.drag(slider, const Offset(95, 0));
      await tester.pumpAndSettle();
      expect(value, greaterThan(0.5));
      expect(committed, value);
      final node = tester.getSemantics(find.bySemanticsLabel('章节进度'));
      final afterDrag = value;
      node.owner!.performAction(node.id, SemanticsAction.decrease);
      await tester.pumpAndSettle();
      expect(value, lessThan(afterDrag));
      expect(committed, value);
    });

    testWidgets('$style slider announces values from the formatter', (
      tester,
    ) async {
      var value = 4.0;
      await tester.pumpWidget(
        _host(
          style,
          StatefulBuilder(
            builder: (context, setState) => AppSlider(
              semanticLabel: '页码',
              value: value,
              min: 1,
              max: 9,
              divisions: 8,
              semanticFormatterCallback: (v) => '第 ${v.round()} 页',
              onChanged: (next) => setState(() => value = next),
            ),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('页码')),
        isSemantics(
          value: '第 4 页',
          increasedValue: '第 5 页',
          decreasedValue: '第 3 页',
          isSlider: true,
        ),
      );
      final node = tester.getSemantics(find.bySemanticsLabel('页码'));
      node.owner!.performAction(node.id, SemanticsAction.increase);
      await tester.pumpAndSettle();
      expect(value, 5);
    });

    testWidgets('$style dialog content can hold Material controls', (
      tester,
    ) async {
      var checked = false;
      await tester.pumpWidget(
        _host(
          style,
          _open(
            (context) => showAppDialog<bool>(
              context: context,
              title: const Text('删除源'),
              content: StatefulBuilder(
                builder: (context, setState) => CheckboxListTile(
                  value: checked,
                  onChanged: (v) => setState(() => checked = v ?? false),
                  title: const Text('同时删除该源的下载'),
                ),
              ),
              actions: [AppDialogAction(label: '取消', onPressed: () => false)],
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('同时删除该源的下载'));
      await tester.pumpAndSettle();
      expect(checked, isTrue);
    });

    testWidgets('$style segmented control selects and announces one option', (
      tester,
    ) async {
      var selected = 1;
      await tester.pumpWidget(
        _host(
          style,
          StatefulBuilder(
            builder: (context, setState) => AppSegmented<int>(
              segments: const [
                AppSegment(value: 1, label: Text('浅色')),
                AppSegment(value: 2, label: Text('深色')),
              ],
              selected: selected,
              onChanged: (next) => setState(() => selected = next),
            ),
          ),
        ),
      );
      expect(
        find.byType(CupertinoSlidingSegmentedControl<int>),
        cupertino ? findsOneWidget : findsNothing,
      );
      expect(
        find.byType(TextButton),
        cupertino ? findsNothing : findsNWidgets(2),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('浅色')),
        isSemantics(isSelected: true),
      );
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(selected, 2);
      expect(
        tester.getSemantics(find.bySemanticsLabel('深色')),
        isSemantics(isSelected: true),
      );
    });

    testWidgets('$style dialog returns the activated action', (tester) async {
      bool? result;
      await tester.pumpWidget(
        _host(
          style,
          _open((context) async {
            result = await showAppDialog<bool>(
              context: context,
              title: const Text('删除下载'),
              content: const Text('确定删除吗？'),
              actions: [
                AppDialogAction(label: '取消', onPressed: () => false),
                AppDialogAction(
                  label: '确定',
                  onPressed: () => true,
                  isDestructive: true,
                ),
              ],
            );
          }),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final dialog = find.byType(
        cupertino ? CupertinoAlertDialog : AlertDialog,
      );
      expect(dialog, findsOneWidget);
      final confirm = find.descendant(
        of: dialog,
        matching: find.bySemanticsLabel('确定'),
      );
      expect(
        tester.getSemantics(confirm),
        isSemantics(isButton: true, hasTapAction: true),
      );
      if (!cupertino) {
        final surface = tester.widget<Dialog>(find.byType(Dialog));
        expect(surface.elevation, 0);
        expect(surface.shadowColor, Colors.transparent);
        final button = tester.widget<TextButton>(
          find.widgetWithText(TextButton, '确定'),
        );
        expect(
          button.style!.backgroundColor!.resolve({}),
          const Color(0xFFE5484D),
        );
        expect(button.style!.foregroundColor!.resolve({}), Colors.white);
      }
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(dialog, findsNothing);
    });

    testWidgets('$style action sheet dispatches an action and can cancel', (
      tester,
    ) async {
      String? result;
      await tester.pumpWidget(
        _host(
          style,
          _open((context) async {
            result = await showAppActionSheet<String>(
              context: context,
              title: const Text('源操作'),
              actions: [
                AppDialogAction(
                  label: '删除',
                  onPressed: () => '已删除',
                  isDestructive: true,
                ),
              ],
            );
          }),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(
        find.byType(cupertino ? CupertinoActionSheet : BottomSheet),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('删除')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      if (!cupertino) {
        final button = tester.widget<TextButton>(
          find.widgetWithText(TextButton, '删除'),
        );
        expect(
          button.style!.foregroundColor!.resolve({}),
          const Color(0xFFE5484D),
        );
      }
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(result, '已删除');
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(result, isNull);
    });

    testWidgets('$style bottom sheet preserves style and returns a value', (
      tester,
    ) async {
      int? result;
      await tester.pumpWidget(
        _host(
          style,
          _open((context) async {
            result = await showAppSheet<int>(
              context: context,
              builder: (context) {
                expect(AppPlatformStyle.of(context), style);
                return TextButton(
                  onPressed: () => Navigator.of(context).pop(7),
                  child: const Text('应用'),
                );
              },
            );
          }),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(
        ModalRoute.of(tester.element(find.text('应用'))),
        cupertino
            ? isA<CupertinoModalPopupRoute<int>>()
            : isA<ModalBottomSheetRoute<int>>(),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('应用')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      if (!cupertino) {
        final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
        expect(sheet.elevation, 0);
        expect(sheet.showDragHandle, isTrue);
      }
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(result, 7);
    });
  }

  testWidgets(
    'Tsumugi switch responds to keyboard and exposes a focus outline',
    (tester) async {
      var value = false;
      await tester.pumpWidget(
        _host(
          AppPlatformStyle.tsumugi,
          AppSwitch(value: value, onChanged: (next) => value = next),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<TextButton>(),
        isNotNull,
      );
      final button = tester.widget<TextButton>(find.byType(TextButton));
      expect(button.style!.side!.resolve({WidgetState.focused})!.width, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(value, isTrue);
    },
  );

  testWidgets(
    'Tsumugi disabled controls keep their state at large text sizes',
    (tester) async {
      await tester.pumpWidget(
        _host(
          AppPlatformStyle.tsumugi,
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppSwitchTile(
                    title: Text('后台继续播放'),
                    subtitle: Text('锁屏后继续播放'),
                    value: true,
                    onChanged: null,
                  ),
                  AppSlider(semanticLabel: '播放进度', value: 0.3, onChanged: null),
                  AppSegmented<int>(
                    segments: [
                      AppSegment(value: 1, label: Text('跟随系统')),
                      AppSegment(value: 2, label: Text('浅色')),
                      AppSegment(value: 3, label: Text('深色')),
                    ],
                    selected: 1,
                    onChanged: null,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('后台继续播放'))),
        isSemantics(isToggled: true, isEnabled: false, hasTapAction: false),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('播放进度')),
        isSemantics(
          value: '30%',
          isSlider: true,
          isEnabled: false,
          hasIncreaseAction: false,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('跟随系统')),
        isSemantics(isSelected: true, isEnabled: false, hasTapAction: false),
      );
    },
  );
}
