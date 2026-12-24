import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../../tooltip_finder.dart';

Widget _host(
  Widget child, {
  TargetPlatform platform = TargetPlatform.iOS,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  theme: buildTheme(
    brightness,
    style: AppPlatformStyle.forPlatform(platform),
  ).copyWith(platform: platform),
  home: Scaffold(
    body: Center(child: SizedBox(width: 300, child: child)),
  ),
);

Widget _open(Future<void> Function(BuildContext) callback) => Builder(
  builder: (context) =>
      TextButton(onPressed: () => callback(context), child: const Text('打开')),
);

void main() {
  testWidgets('iOS uses the system switch, Tsumugi segments and dialog', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        platform: TargetPlatform.iOS,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSwitch(value: true, onChanged: (_) {}),
            AppSegmented<int>(
              segments: const [
                AppSegment(value: 1, label: Text('浅色')),
                AppSegment(value: 2, label: Text('深色')),
              ],
              selected: 1,
              onChanged: (_) {},
            ),
            _open(
              (context) => showAppDialog<void>(
                context: context,
                title: const Text('外观'),
                content: const Text('确认更改'),
                actions: [AppDialogAction(label: '关闭', onPressed: () {})],
              ),
            ),
          ],
        ),
      ),
    );
    final toggle = find.byType(AppSwitch);
    final segments = find.byType(AppSegmented<int>);
    expect(
      find.descendant(of: toggle, matching: find.byType(CupertinoSwitch)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: segments, matching: find.byType(AnimatedAlign)),
      findsOneWidget,
    );
    expect(tester.getSize(segments).height, greaterThanOrEqualTo(48));

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AppDialog<void>);
    expect(
      find.descendant(of: dialog, matching: find.byType(AlertDialog)),
      findsOneWidget,
    );
    for (final control in [segments, dialog]) {
      expect(
        find.descendant(
          of: control,
          matching: find.byWidgetPredicate((widget) {
            final type = widget.runtimeType.toString();
            // Flutter's Material Theme also provides inherited theme data.
            return type.contains('Cupertino') &&
                type != 'CupertinoTheme' &&
                type != 'InheritedCupertinoTheme';
          }),
        ),
        findsNothing,
      );
    }
  });

  testWidgets('iOS text selection opens the Tsumugi editing menu', (
    tester,
  ) async {
    final controller = TextEditingController(text: '示例文字');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(AppTextField(controller: controller), platform: TargetPlatform.iOS),
    );
    final field = find.byType(EditableText);
    await tester.tap(field);
    await tester.pump();
    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 4);
    await tester.pump();
    tester.state<EditableTextState>(field).showToolbar();
    await tester.pumpAndSettle();
    final menu = find.byType(TextSelectionToolbar);
    expect(menu, findsOneWidget);
    expect(
      find.descendant(of: menu, matching: find.byType(AppButton)),
      findsWidgets,
    );
  });

  testWidgets('菜单保留操作结果，取消不触发操作', (tester) async {
    final selected = <int>[];
    await tester.pumpWidget(
      _host(
        AppMenuButton<int>(
          tooltip: '操作菜单',
          items: const [
            AppMenuItem(value: 1, label: '删除', isDestructive: true),
          ],
          onSelected: selected.add,
        ),
      ),
    );
    await tester.tap(findTooltip('操作菜单'));
    await tester.pumpAndSettle();
    final item = tester.widget<PopupMenuItem<int>>(
      find.byType(PopupMenuItem<int>),
    );
    expect(item.value, 1);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(selected, isEmpty);
    await tester.tap(findTooltip('操作菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(selected, [1]);
  });

  testWidgets('iOS 分类标签高 34，选中为系统蓝底白字，触控区 44', (tester) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        _host(
          brightness: brightness,
          Wrap(
            children: [
              AppChoiceChip(
                label: const Text('全部'),
                selected: true,
                onSelected: (_) {},
              ),
              AppChoiceChip(
                label: const Text('漫画'),
                selected: false,
                onSelected: (_) {},
              ),
              AppFilterChip(
                label: const Text('隐藏 NSFW'),
                selected: true,
                onSelected: (_) {},
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder capsule(String label) => find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container && widget.decoration is ShapeDecoration,
        ),
      );
      Color? background(String label) =>
          (tester.widget<Container>(capsule(label)).decoration!
                  as ShapeDecoration)
              .color;
      TextStyle style(String label) =>
          DefaultTextStyle.of(tester.element(find.text(label))).style;
      final colors = AppColors.of(tester.element(find.text('全部')));
      for (final label in ['全部', '隐藏 NSFW']) {
        expect(background(label), colors.accent);
        expect(style(label).color, colors.onAccent);
        expect(style(label).fontWeight, FontWeight.w600);
      }
      expect(background('漫画'), colors.card);
      expect(style('漫画').color, colors.text);
      // Container 的外边距算在尺寸里：34 + 上下各 5。
      expect(tester.getSize(capsule('漫画')).height, 44);
    }
  });

  testWidgets('输入框提交并显示错误文字', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    String? submitted;
    await tester.pumpWidget(
      _host(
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
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('密码'), findsOneWidget);
    expect(find.text('密码不能为空'), findsOneWidget);
    await tester.enterText(find.byType(AppTextField), '测试密码');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(submitted, '测试密码');
    expect(controller.text, '测试密码');
  });

  testWidgets('switch toggles and exposes its state', (tester) async {
    var value = false;
    await tester.pumpWidget(
      _host(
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
    expect(find.byType(CupertinoSwitch), findsOneWidget);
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

  testWidgets('switch tile works from its title and announces the row', (
    tester,
  ) async {
    var value = true;
    await tester.pumpWidget(
      _host(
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
    expect(find.byType(CupertinoSwitch), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('后台播放'))),
      isSemantics(isToggled: true, hasTapAction: true),
    );
    await tester.tap(find.text('后台播放'));
    await tester.pumpAndSettle();
    expect(value, isFalse);
    // 键盘只停在行上，空格切换；开关自己不再是一个停留点。
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final focused = FocusManager.instance.primaryFocus;
    expect(
      focused!.context!.findAncestorWidgetOfExactType<CupertinoSwitch>(),
      isNull,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(value, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, focused);
  });

  testWidgets('slider announces its value and commits a drag', (tester) async {
    var value = 0.5;
    double? committed;
    await tester.pumpWidget(
      _host(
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
    final slider = find.byType(Slider);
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

  testWidgets('slider announces values from the formatter', (tester) async {
    var value = 4.0;
    await tester.pumpWidget(
      _host(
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

  testWidgets('dialog content can hold an AppSwitchTile', (tester) async {
    var checked = false;
    await tester.pumpWidget(
      _host(
        _open(
          (context) => showAppDialog<bool>(
            context: context,
            title: const Text('删除源'),
            content: StatefulBuilder(
              builder: (context, setState) => AppSwitchTile(
                value: checked,
                onChanged: (v) => setState(() => checked = v),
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

  testWidgets('segmented control selects and announces one option', (
    tester,
  ) async {
    var selected = 1;
    await tester.pumpWidget(
      _host(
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
    expect(find.byType(TextButton), findsNWidgets(2));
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

  testWidgets('dialog returns the activated action', (tester) async {
    bool? result;
    await tester.pumpWidget(
      _host(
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
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    final confirm = find.descendant(
      of: dialog,
      matching: find.bySemanticsLabel('确定'),
    );
    expect(
      tester.getSemantics(confirm),
      isSemantics(isButton: true, hasTapAction: true),
    );
    final surface = tester.widget<Dialog>(find.byType(Dialog));
    expect(surface.elevation, 0);
    expect(surface.shadowColor, Colors.transparent);
    final button = tester.widget<TextButton>(
      find.widgetWithText(TextButton, '确定'),
    );
    expect(button.style!.backgroundColor!.resolve({}), const Color(0xFFE5484D));
    expect(button.style!.foregroundColor!.resolve({}), Colors.white);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(dialog, findsNothing);
  });

  testWidgets('action sheet dispatches an action and can cancel', (
    tester,
  ) async {
    String? result;
    await tester.pumpWidget(
      _host(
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
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('删除')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    final button = tester.widget<TextButton>(
      find.widgetWithText(TextButton, '删除'),
    );
    expect(button.style!.foregroundColor!.resolve({}), const Color(0xFFE5484D));
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(result, '已删除');
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('bottom sheet shows a drag handle and returns a value', (
    tester,
  ) async {
    int? result;
    await tester.pumpWidget(
      _host(
        _open((context) async {
          result = await showAppSheet<int>(
            context: context,
            builder: (context) {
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
      isA<ModalBottomSheetRoute<int>>(),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('应用')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(sheet.elevation, 0);
    expect(sheet.showDragHandle, isTrue);
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(result, 7);
  });

  testWidgets('iOS switch responds to keyboard', (tester) async {
    var value = false;
    await tester.pumpWidget(
      _host(AppSwitch(value: value, onChanged: (next) => value = next)),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<CupertinoSwitch>(),
      isNotNull,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(value, isTrue);
  });

  testWidgets(
    'Tsumugi disabled controls keep their state at large text sizes',
    (tester) async {
      await tester.pumpWidget(
        _host(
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
