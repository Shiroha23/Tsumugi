import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/common/cover_action.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/adaptive/apple_native.dart';
import 'package:tsumugi/shared/ui/adaptive/ios_page.dart';
import 'package:tsumugi/shared/ui/adaptive/ios_swipe_actions.dart';
import 'package:tsumugi/shared/ui/adaptive/ios_tab_bar.dart';

Widget _host(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: buildTheme(brightness).copyWith(platform: TargetPlatform.iOS),
      home: child,
    );

void main() {
  testWidgets('swipe and long press share the action and light feedback', (
    tester,
  ) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    var removed = 0;
    const row = ValueKey('row');
    await tester.pumpWidget(
      _host(
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: IosSwipeActions(
                actions: [
                  IosRowAction('删除记录', () => removed++, destructive: true),
                ],
                child: const ListTile(key: row, title: Text('阅读记录')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.drag(find.byKey(row), const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(removed, 0);
    await tester.tap(find.text('删除记录'));
    await tester.pumpAndSettle();
    expect(removed, 1);
    await tester.longPress(find.byKey(row));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoActionSheet), findsOneWidget);
    await tester.tap(find.text('删除记录'));
    await tester.pumpAndSettle();
    expect(removed, 2);
    expect(
      haptics.where((value) => value == 'HapticFeedbackType.lightImpact'),
      hasLength(2),
    );
  });

  testWidgets('Reduce Transparency makes the frosted bar opaque', (
    tester,
  ) async {
    CNAccessibility.debugSetReduceTransparency(false);
    addTearDown(() => CNAccessibility.debugSetReduceTransparency(false));
    await tester.pumpWidget(
      _host(
        Scaffold(
          bottomNavigationBar: IosTabBar(
            tabs: const [
              (label: '书架', icon: Icons.book_outlined, selected: Icons.book),
            ],
            index: 0,
            onTap: (_) {},
            glass: false,
            compact: false,
            onSearch: () {},
          ),
        ),
        brightness: Brightness.dark,
      ),
    );
    final surface = find.byKey(const ValueKey('ios-frosted-tab-surface'));
    BoxDecoration decoration() =>
        tester.widget<DecoratedBox>(surface).decoration as BoxDecoration;
    expect(decoration().color, const Color(0xFF1C1C1E).withValues(alpha: 0.75));
    expect(find.byType(BackdropFilter), findsOneWidget);
    CNAccessibility.debugSetReduceTransparency(true);
    await tester.pump();
    expect(decoration().color, const Color(0xFF1C1C1E));
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('large title collapses and a status-bar tap returns to the top', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.resetPadding);
    for (final sidebarWidth in [0.0, 240.0]) {
      await tester.pumpWidget(
        _host(
          Row(
            children: [
              SizedBox(width: sidebarWidth),
              Expanded(
                child: AppListPage(
                  title: const Text('列表'),
                  body: ListView.builder(
                    itemCount: 100,
                    itemBuilder: (context, index) =>
                        ListTile(title: Text('第 $index 行')),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      final view = find.byType(CustomScrollView);
      final context = tester.element(view);
      final controller = PrimaryScrollController.of(context);
      expect(controller.position.pixels, 0);
      await tester.drag(view, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(controller.position.pixels, greaterThan(50));
      tester.simulateStatusBarTap();
      await tester.pumpAndSettle();
      expect(controller.position.pixels, 0);
    }
  });

  testWidgets('glass tab bar keeps its separate search when compact', (
    tester,
  ) async {
    PlatformVersion.debugForceFallbacks = true;
    addTearDown(PlatformVersion.reset);
    var searched = false;
    Widget screen({required bool compact}) => _host(
      Scaffold(
        bottomNavigationBar: IosTabBar(
          tabs: const [
            (label: '书架', icon: Icons.book_outlined, selected: Icons.book),
            (label: '我的', icon: Icons.person_outline, selected: Icons.person),
          ],
          index: 0,
          onTap: (_) {},
          glass: true,
          compact: compact,
          onSearch: () => searched = true,
        ),
      ),
    );
    await tester.pumpWidget(screen(compact: false));
    final tabs = find.byType(CNTabBar);
    final search = find.byType(CNButton);
    final width = tester.getSize(tabs).width;
    final searchPosition = tester.getCenter(search);
    await tester.pumpWidget(screen(compact: true));
    await tester.pumpAndSettle();
    expect(tester.getSize(tabs).width, lessThan(width));
    expect(tester.getCenter(search), searchPosition);
    await tester.tap(search);
    expect(searched, isTrue);
    // The package's platform-view guard finishes its deferred initialization.
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('cover preview opens and dispatches the existing action', (
    tester,
  ) async {
    var invoked = 0;
    await tester.pumpWidget(
      _host(
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 120,
              height: 160,
              child: CoverAction(
                label: '示例漫画',
                onTap: () {},
                onLongPress: () => invoked++,
                longPressLabel: '移出书架',
                destructive: true,
                child: const ColoredBox(color: Color(0xFF777777)),
              ),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(CoverAction)),
    );
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoContextMenuAction), findsOneWidget);
    expect(invoked, 0);
    await tester.tap(find.text('移出书架'));
    await tester.pumpAndSettle();
    expect(invoked, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cover preview lists every menu item', (tester) async {
    final chosen = <String>[];
    await tester.pumpWidget(
      _host(
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 120,
              height: 160,
              child: CoverAction(
                label: '示例漫画',
                onTap: () {},
                onLongPress: () => chosen.add('desktop'),
                menuItems: [
                  (
                    label: '分享',
                    destructive: false,
                    onPressed: () => chosen.add('分享'),
                  ),
                  (
                    label: '移出书架',
                    destructive: true,
                    onPressed: () => chosen.add('移出书架'),
                  ),
                ],
                child: const ColoredBox(color: Color(0xFF777777)),
              ),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(CoverAction)),
    );
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoContextMenuAction), findsNWidgets(2));
    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    expect(chosen, ['分享']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('glass sheet snaps between half and full height', (tester) async {
    await tester.pumpWidget(
      _host(
        Scaffold(
          body: AppPlatformStyleScope(
            style: AppPlatformStyle.cupertinoGlass,
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppSheet<void>(
                  context: context,
                  builder: (_) => ListView(children: const [Text('设置')]),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final sheet = tester.widget<DraggableScrollableSheet>(
      find.byType(DraggableScrollableSheet),
    );
    expect(sheet.controller!.size, 0.5);
    await tester.tap(find.bySemanticsLabel('调整面板高度'));
    await tester.pumpAndSettle();
    expect(sheet.controller!.size, 1);
  });

  testWidgets('sheet handle is inert when the body uses its own controller', (
    tester,
  ) async {
    final own = ScrollController();
    addTearDown(own.dispose);
    await tester.pumpWidget(
      _host(
        Scaffold(
          body: AppPlatformStyleScope(
            style: AppPlatformStyle.cupertinoGlass,
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppSheet<void>(
                  context: context,
                  builder: (_) =>
                      ListView(controller: own, children: const [Text('目录')]),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final handle = find.bySemanticsLabel('调整面板高度');
    await tester.tap(handle);
    await tester.drag(handle, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('目录'), findsOneWidget);
  });
}
