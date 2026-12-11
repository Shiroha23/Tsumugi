import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/framed_page.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/app/windows_window.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/features/search/search_page.dart';
import 'package:tsumugi/shared/ui/desktop_interaction.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

class _FakeWindow implements WindowsWindow {
  @override
  final ValueNotifier<bool> maximized = ValueNotifier(false);
  final calls = <String>[];
  final brightness = <Brightness>[];

  @override
  bool get usesMica => true;

  @override
  void minimize() => calls.add('minimize');

  @override
  void toggleMaximized() {
    calls.add(maximized.value ? 'restore' : 'maximize');
    maximized.value = !maximized.value;
  }

  @override
  void close() => calls.add('close');

  @override
  Future<void> setBrightness(Brightness value) async => brightness.add(value);

  @override
  Widget dragArea(Widget child) => child;

  @override
  Widget snapArea(Widget child) => child;
}

void main() {
  late AppHarness app;
  late _FakeWindow window;
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  setUp(() {
    window = _FakeWindow();
    app = AppHarness(
      FakeFactory(FakeSource.new),
      overrides: [
        repositoryUpdateSchedulerProvider.overrideWith((ref) {}),
        windowsWindowProvider.overrideWithValue(window),
      ],
    );
  });

  Future<void> pump(WidgetTester tester) =>
      app.pump(tester, size: const Size(1200, 800), app: const TsumugiApp());

  testWidgets('标题栏按钮调用窗口服务并更新还原状态', variant: windows, (tester) async {
    await pump(tester);
    for (final label in ['最小化', '最大化', '还原', '关闭窗口']) {
      final button = find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == label,
      );
      expect(tester.getSize(button), const Size(46, 32));
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(window.calls, ['minimize', 'maximize', 'restore', 'close']);
    expect(window.brightness, [Brightness.light]);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpAndSettle();
    expect(window.brightness, [Brightness.light, Brightness.dark]);
    await app.dispose(tester);
    window.maximized.dispose();
  });

  testWidgets('源行长按与右键使用相同的操作', variant: windows, (tester) async {
    const id = 'com.example.desktop';
    await app.install(tester, [fakeManifestJson(id, name: '示例源')]);
    app.router.go('/sources/manage');
    await pump(tester);
    final row = find.byKey(const ValueKey(id));
    await tester.longPress(row);
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final sheetActions = tester
        .widgetList<Text>(
          find.descendant(of: sheet, matching: find.byType(Text)),
        )
        .map((widget) => widget.data)
        .where((label) => label != '示例源' && label != '取消')
        .toList();
    expect(sheetActions, containsAll(['打开', '删除']));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);

    final pointer = tester.getCenter(row);
    final mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await mouse.down(pointer);
    await mouse.up();
    await tester.pumpAndSettle();
    final menuActions = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
            matching: find.byType(Text),
          ),
        )
        .map((item) => item.data)
        .toList();
    expect(menuActions, sheetActions);
    expect(tester.getTopLeft(find.text('打开')).dy, greaterThan(pointer.dy));
    await app.dispose(tester);
  });

  testWidgets('Esc 在文字输入框失焦，再按返回；Ctrl+W 关闭阅读器', variant: windows, (
    tester,
  ) async {
    await pump(tester);
    const search = '/search';
    unawaited(app.router.push<void>(search));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('search-field'));
    await tester.enterText(field, '示例');
    final editable = tester.widget<EditableText>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editable.focusNode.hasFocus, isFalse);
    expect(editable.controller.text, '示例');
    expect(find.byType(SearchPage), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsNothing);

    const source = 'com.example.reader';
    unawaited(
      app.router.push<void>(ComicRoutes.reader(source, 'book', 'unit')),
    );
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, contains('/read/'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, isNot(contains('/read/')));
    await app.dispose(tester);
  });

  testWidgets('系统高对比度、桌面密度及无动画页面转场', variant: windows, (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(
          highContrast: true,
          disableAnimations: true,
        );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pump(tester);
    final theme = Theme.of(tester.element(find.text('书架').last));
    final colors = theme.extension<AppColors>()!;
    expect(colors.text, Colors.black);
    expect(colors.textSecondary, Colors.black);
    expect(colors.divider, const Color(0xFF767676));
    expect(colors.coverHairline, colors.divider);
    expect(theme.visualDensity, VisualDensity.compact);
    expect(theme.listTileTheme.minTileHeight, 40);
    expect(theme.scrollbarTheme.thickness!.resolve({}), 4);
    expect(theme.scrollbarTheme.thickness!.resolve({WidgetState.hovered}), 8);

    unawaited(app.router.push<void>('/search'));
    await tester.pump();
    final route =
        ModalRoute.of(tester.element(find.byType(SidebarFrame)))!
            as PageRoute<dynamic>;
    expect(route.transitionDuration, Duration.zero);
    expect(route.reverseTransitionDuration, Duration.zero);
    expect(route.animation!.status, AnimationStatus.completed);
    await app.dispose(tester);
  });

  testWidgets('Tab、方向键和回车可操作封面卡片', variant: windows, (tester) async {
    final theme = buildTheme(Brightness.light);
    var opened = '';
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Column(
            children: [
              DesktopInkWell(
                onTap: () => opened = '第一张',
                child: const SizedBox(
                  width: 120,
                  height: 80,
                  child: Text('第一张'),
                ),
              ),
              DesktopInkWell(
                onTap: () => opened = '第二张',
                child: const SizedBox(
                  width: 120,
                  height: 80,
                  child: Text('第二张'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, '第一张');
    final ring = Border.all(color: theme.colorScheme.primary, width: 2);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.position == DecorationPosition.foreground &&
            (widget.decoration as BoxDecoration).border == ring,
      ),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, '第二张');
  });
}
