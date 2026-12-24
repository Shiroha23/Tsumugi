import 'package:fluent_ui/fluent_ui.dart' as f;

import 'dart:ui' as ui show ImageByteFormat;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/common/search_item_grid.dart';
import 'package:tsumugi/features/settings/fluent_settings_page.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/ui/app_page.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';

Widget _host(Widget child, {double width = 360}) => AppPlatformStyleScope(
  style: AppPlatformStyle.fluent,
  child: f.FluentApp(
    theme: buildFluentTheme(Brightness.light, null, false),
    builder: (context, child) => Theme(
      data: fluentBridge(f.FluentTheme.of(context), false),
      child: child!,
    ),
    home: Center(
      child: SizedBox(width: width, child: child),
    ),
  ),
);

Widget _headerPage(String title, bool? captionBack) {
  final page = AppPage(
    title: title,
    actions: [
      AppPageAction.custom(
        AppMenuButton<int>(
          tooltip: '更多',
          items: const [AppMenuItem(value: 1, label: '更多操作')],
          onSelected: (_) {},
        ),
      ),
    ],
    body: Builder(
      builder: (context) => Column(
        children: [
          GestureDetector(
            onSecondaryTapUp: (details) => showAppContextActions<void>(
              context: context,
              title: const Text('右键菜单'),
              position: details.globalPosition,
              actions: [AppDialogAction(label: '右键操作', onPressed: () {})],
            ),
            child: const Text('右键区域'),
          ),
          AppButton(
            onPressed: () => showAppDialog<void>(
              context: context,
              title: const Text('测试对话框'),
              content: const Text('示例'),
              actions: [AppDialogAction(label: '取消', onPressed: () {})],
            ),
            child: const Text('打开对话框'),
          ),
        ],
      ),
    ),
  );
  return captionBack == null
      ? page
      : WindowCaptionScope(hasBack: captionBack, child: page);
}

void main() {
  _clearButtonTests();
  testWidgets('Fluent 进度条：底轨是居中的 1 px 细线，进度高 3', (tester) async {
    final theme = buildFluentTheme(Brightness.light, null, false);
    tester.view.physicalSize = const Size(100, 3);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      f.FluentTheme(
        data: theme,
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 100, child: FluentProgressBar(value: .5)),
          ),
        ),
      ),
    );
    final rgba = (await tester.runAsync(() async {
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      final image = await layer.toImage(const Rect.fromLTWH(0, 0, 100, 3));
      try {
        return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
            .buffer
            .asUint8List();
      } finally {
        image.dispose();
      }
    }))!;
    Color pixel(int x, int y) {
      final i = (y * 100 + x) * 4;
      return Color.fromARGB(rgba[i + 3], rgba[i], rgba[i + 1], rgba[i + 2]);
    }

    final accent = theme.accentColor.defaultBrushFor(Brightness.light);
    for (final y in [0, 1, 2]) {
      expect(pixel(25, y), isSameColorAs(accent), reason: '进度 y=$y');
    }
    // 底轨只占中间一行，颜色为 ControlStrongStrokeColorDefault。
    expect(pixel(75, 0).a, 0);
    expect(pixel(75, 2).a, 0);
    expect(
      pixel(75, 1).a,
      closeTo(theme.resources.controlStrongStrokeColorDefault.a, .01),
    );
  });

  Future<void> pushHeaderPage(WidgetTester tester, {bool? captionBack}) async {
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => AppButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => _headerPage('下级页', captionBack),
              ),
            ),
            child: const Text('打开'),
          ),
        ),
        width: 600,
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  testWidgets('Fluent 对话框宽度随内容：短文字为最小 420，长文字到最大 548', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    Future<double> widthFor(String text) async {
      await tester.pumpWidget(
        AppPlatformStyleScope(
          style: AppPlatformStyle.fluent,
          child: f.FluentApp(
            home: Builder(
              builder: (context) => f.Button(
                onPressed: () => showAppDialog<void>(
                  context: context,
                  title: const Text('删除源'),
                  content: Text(text),
                  actions: [
                    AppDialogAction(label: '删除', onPressed: () {}),
                    AppDialogAction(label: '取消', onPressed: () {}),
                  ],
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final width = tester.getSize(find.byType(f.ContentDialog)).width;
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      return width;
    }

    expect(await widthFor('确定删除吗？'), 420);
    expect(await widthFor('很长的说明' * 40), 548);
  });

  testWidgets('Fluent 对话框按钮：主按钮最左，其他居中，取消最右', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppPlatformStyleScope(
        style: AppPlatformStyle.fluent,
        child: f.FluentApp(
          home: Builder(
            builder: (context) => f.Button(
              onPressed: () => showAppDialog<void>(
                context: context,
                title: const Text('源设置'),
                content: const Text('示例'),
                actions: [
                  AppDialogAction(label: '恢复默认', onPressed: () {}),
                  AppDialogAction(
                    label: '保存',
                    isDefault: true,
                    onPressed: () {},
                  ),
                  AppDialogAction(label: '取消', onPressed: () {}),
                ],
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    double x(String label) => tester.getCenter(find.text(label)).dx;
    expect(x('保存'), lessThan(x('恢复默认')));
    expect(x('恢复默认'), lessThan(x('取消')));
  });

  testWidgets('旧版标题栏下，Fluent 页头在可返回时补返回按钮', (tester) async {
    await pushHeaderPage(tester);
    final back = find.bySemanticsLabel('返回');
    expect(back, findsOneWidget);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('下级页'), findsNothing);
    expect(find.text('打开'), findsOneWidget);
  });

  testWidgets('标题栏已有返回按钮时，Fluent 页头不重复显示', (tester) async {
    await pushHeaderPage(tester, captionBack: true);
    expect(find.text('下级页'), findsOneWidget);
    expect(find.bySemanticsLabel('返回'), findsNothing);
  });

  final backButton = find.byWidgetPredicate(
    (widget) => widget is AppIconButton && widget.label == '返回',
  );
  final moreButton = find.byWidgetPredicate(
    (widget) => widget is AppIconButton && widget.label == '更多',
  );
  for (final captionBack in [null, false]) {
    final caption = captionBack == null ? '旧版标题栏' : '标题栏无返回按钮';
    for (final (popup, visible) in [
      ('更多菜单', '更多操作'),
      ('右键菜单', '右键操作'),
      ('对话框', '测试对话框'),
    ]) {
      testWidgets('Fluent $caption 根页打开$popup 后重建不补返回按钮', (tester) async {
        await tester.pumpWidget(
          _host(_headerPage('根页', captionBack), width: 600),
        );
        final title = find.text('根页');
        final left = tester.getTopLeft(title).dx;
        expect(backButton, findsNothing);
        switch (popup) {
          case '更多菜单':
            await tester.tap(moreButton);
          case '右键菜单':
            await tester.tap(
              find.text('右键区域'),
              kind: PointerDeviceKind.mouse,
              buttons: kSecondaryMouseButton,
            );
          case '对话框':
            await tester.tap(find.text('打开对话框'));
        }
        await tester.pumpAndSettle();
        tester.element(find.byType(AppPage)).markNeedsBuild();
        await tester.pumpAndSettle();
        expect(find.text(visible), findsOneWidget);
        expect(backButton, findsNothing);
        expect(tester.getTopLeft(title).dx, left);
      });
    }
    testWidgets('Fluent $caption 下级页打开菜单后保留返回按钮和标题位置', (tester) async {
      await pushHeaderPage(tester, captionBack: captionBack);
      final title = find.text('下级页');
      final left = tester.getTopLeft(title).dx;
      expect(backButton, findsOneWidget);
      await tester.tap(moreButton);
      await tester.pumpAndSettle();
      tester.element(find.byType(AppPage)).markNeedsBuild();
      await tester.pumpAndSettle();
      expect(find.text('更多操作'), findsOneWidget);
      expect(backButton, findsOneWidget);
      expect(tester.getTopLeft(title).dx, left);
    });
  }

  testWidgets('Fluent 页头保留 24 epx 顶距，命令与标题垂直居中', (tester) async {
    await tester.pumpWidget(
      _host(
        AppPage(
          title: '页头',
          actions: [
            AppPageAction.custom(
              AppButton(onPressed: () {}, child: const Text('命令')),
            ),
          ],
          body: const SizedBox(),
        ),
        width: 600,
      ),
    );
    final heading = find.text('页头');
    final command = find.byType(AppButton);
    expect(tester.getTopLeft(heading).dy, greaterThanOrEqualTo(24));
    expect(
      tester.getCenter(heading).dy,
      closeTo(tester.getCenter(command).dy, .5),
    );
  });

  testWidgets('Fluent 内容卡片在悬停时替换底色并保持描边', (tester) async {
    await tester.pumpWidget(
      _host(const FluentContentCard(child: SizedBox(height: 64))),
    );
    final card = find.byType(f.Card);
    final theme = f.FluentTheme.of(tester.element(card));
    f.Card surface() => tester.widget<f.Card>(card);
    expect(
      surface().backgroundColor,
      theme.resources.cardBackgroundFillColorDefault,
    );
    expect(surface().borderColor, theme.resources.cardStrokeColorDefault);
    expect(surface().borderRadius, BorderRadius.circular(8));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(card));
    await tester.pumpAndSettle();
    expect(
      surface().backgroundColor,
      theme.resources.cardBackgroundFillColorSecondary,
    );
    expect(surface().borderColor, theme.resources.cardStrokeColorDefault);
    await mouse.removePointer();
    await tester.pumpAndSettle();
    expect(
      surface().backgroundColor,
      theme.resources.cardBackgroundFillColorDefault,
    );
  });

  testWidgets(
    'Fluent typography, settings width and cover grid follow the spec',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const key = ValueKey('settings-content');
      await tester.pumpWidget(
        _host(
          FluentSettingsPage(
            children: [
              Builder(
                key: key,
                builder: (context) {
                  final caption = f.FluentTheme.of(context).typography.caption!;
                  expect(caption.fontSize, 12);
                  expect(caption.fontWeight, FontWeight.w400);
                  for (final (width, columns) in [
                    (80.0, 2),
                    (391.0, 2),
                    (392.0, 3),
                    (592.0, 4),
                    (804.0, 6),
                    (928.0, 6),
                    (4080.0, 30),
                  ]) {
                    final grid = fluentCoverGrid(context, width);
                    expect(
                      grid.crossAxisCount,
                      columns,
                      reason: 'width $width',
                    );
                    expect(grid.crossAxisSpacing, 16);
                    expect(grid.mainAxisSpacing, 18);
                  }
                  final scaled = MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: const TextScaler.linear(2)),
                    child: Builder(
                      builder: (context) {
                        expect(fluentCoverGrid(context, 888).crossAxisCount, 3);
                        return const SizedBox(height: 68);
                      },
                    ),
                  );
                  return scaled;
                },
              ),
            ],
          ),
          width: 1600,
        ),
      );
      expect(tester.getSize(find.byKey(key)).width, 900);
      expect(tester.getTopLeft(find.byKey(key)).dx, 36);
    },
  );

  testWidgets(
    'Fluent selector has one tab stop and arrow keys change the selection',
    (tester) async {
      final after = FocusNode();
      addTearDown(after.dispose);
      var selected = 1;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                FluentSelectorBar<int>(
                  segments: const [
                    AppSegment(value: 1, label: Text('漫画')),
                    AppSegment(value: 2, label: Text('小说')),
                    AppSegment(value: 3, label: Text('视频')),
                  ],
                  selected: selected,
                  onChanged: (value) => setState(() => selected = value),
                ),
                f.Button(
                  focusNode: after,
                  onPressed: () {},
                  child: const Text('下一控件'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(after.hasFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(selected, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(selected, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(after.hasFocus, isTrue);
    },
  );

  for (final label in ['删除配置', '清除全部', '清空']) {
    testWidgets('Fluent confirmation has no default action for $label', (
      tester,
    ) async {
      var confirmed = 0;
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => AppButton(
              onPressed: () async {
                if (await showAppDialog<bool>(
                      context: context,
                      title: Text('确认$label'),
                      content: const Text('请确认操作'),
                      actions: [
                        AppDialogAction(label: '取消', onPressed: () => false),
                        AppDialogAction(
                          label: label,
                          onPressed: () => true,
                          isDestructive: true,
                        ),
                      ],
                    ) ==
                    true) {
                  confirmed++;
                }
              },
              child: Text(label),
            ),
          ),
        ),
      );
      final trigger = find.widgetWithText(AppButton, label);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      final dialog = find.byType(f.ContentDialog);
      expect(dialog, findsOneWidget);
      final accept = find.descendant(of: dialog, matching: find.text(label));
      final cancel = find.descendant(of: dialog, matching: find.text('取消'));
      expect(
        tester.getCenter(accept).dx,
        lessThan(tester.getCenter(cancel).dx),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      expect(confirmed, 0);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      await tester.tap(accept);
      await tester.pumpAndSettle();
      expect(confirmed, 1);
    });
  }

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
    await tester.tap(find.byIcon(f.WindowsIcons.more));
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
    final bar = find.byType(FluentProgressBar);
    expect(tester.widget<FluentProgressBar>(bar).value, .75);
    expect(tester.getSize(bar).height, FluentProgressBar.height);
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

void _clearButtonTests() {
  testWidgets('Fluent 输入框：清除按钮只在聚焦且有内容时显示，点击后清空且不失焦', (tester) async {
    final controller = TextEditingController(text: 'https://dav.example.com/');
    final other = TextEditingController();
    addTearDown(controller.dispose);
    addTearDown(other.dispose);
    final changes = <String>[];
    await tester.pumpWidget(
      _host(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppTextField(controller: controller, onChanged: changes.add),
            AppTextField(controller: other),
          ],
        ),
      ),
    );
    final clear = find.bySemanticsLabel('清除文本');
    // 有内容但没聚焦：不显示（WinUI CanInvokeDeleteButton 要求 IsFocused）。
    expect(clear, findsNothing);

    await tester.tap(find.byType(f.TextBox).first);
    await tester.pumpAndSettle();
    expect(clear, findsOneWidget);

    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(controller.text, isEmpty);
    expect(changes, ['']);
    final first = tester.widget<EditableText>(find.byType(EditableText).first);
    expect(first.focusNode.hasFocus, isTrue);
    // 内容空了：不显示。
    expect(clear, findsNothing);

    await tester.enterText(find.byType(f.TextBox).first, 'abc');
    await tester.pumpAndSettle();
    expect(clear, findsOneWidget);

    // 焦点移到另一个框：前一个框的清除按钮隐藏，另一个框没内容也不显示。
    await tester.tap(find.byType(f.TextBox).last);
    await tester.pumpAndSettle();
    expect(controller.text, 'abc');
    expect(clear, findsNothing);
  });
}
