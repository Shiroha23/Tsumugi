// iOS 的标签栏、导航栏按钮与弹出层在两条路径上的行为：iOS 26 起的系统控件，
// 更早系统由 Flutter 绘制（docs/design/ios.md §3.1、§3.2、§4.7、§8）。
import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:cupertino_ui/cupertino_ui.dart' as c;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tsumugi/features/me/me_page.dart';
import 'package:tsumugi/app/router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/common/cover_action.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/downloads/download_routes.dart';
import 'package:tsumugi/features/search/search_routes.dart';
import 'package:tsumugi/features/sources/repository/repositories_page.dart';
import 'package:tsumugi/features/sources/sources_page.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/app_page.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/app_route_page.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';

Widget _host(Widget child, {required bool native}) => AppNativeControlsScope(
  enabled: native,
  child: MaterialApp(
    theme: buildTheme(
      Brightness.light,
      style: AppPlatformStyle.cupertino,
    ).copyWith(platform: TargetPlatform.iOS),
    home: child,
  ),
);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

const _destinations = [
  AppNavigationDestination(
    icon: Icon(Icons.bookmark_border),
    selectedIcon: Icon(Icons.bookmark),
    label: '收藏',
  ),
  AppNavigationDestination(
    icon: Icon(Icons.extension_outlined),
    selectedIcon: Icon(Icons.extension),
    label: '源',
  ),
  AppNavigationDestination(
    icon: Icon(Icons.person_outline),
    selectedIcon: Icon(Icons.person),
    label: '我的',
  ),
  AppNavigationDestination(icon: Icon(Icons.search), label: '搜索'),
];

/// 旧系统展开后的预览底色。
bool _isBackdrop(Widget widget) => switch (widget) {
  DecoratedBox(decoration: BoxDecoration(:final color?, borderRadius: _?)) =>
    color.toARGB32() == 0xFFFFFFFF,
  _ => false,
};

/// 记录发给系统的调用，并按顺序回答。
List<MethodCall> _mock(String name, List<Object?> replies) {
  final calls = <MethodCall>[];
  final channel = MethodChannel(name);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    calls.add(call);
    return replies[calls.length - 1];
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return calls;
}

void main() {
  testWidgets('不是 iOS 26 时缺省用 Flutter 绘制的控件；其他平台不受开关影响', (tester) async {
    bool? enabled;
    Widget probe() => Builder(
      builder: (context) {
        enabled = AppNativeControls.of(context);
        return const SizedBox();
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(
          Brightness.light,
          style: AppPlatformStyle.cupertino,
        ).copyWith(platform: TargetPlatform.iOS),
        home: probe(),
      ),
    );
    expect(enabled, isFalse);
    await tester.pumpWidget(_host(probe(), native: true));
    expect(enabled, isTrue);
    for (final style in [AppPlatformStyle.fluent, AppPlatformStyle.material]) {
      await tester.pumpWidget(
        AppNativeControlsScope(
          enabled: true,
          child: AppPlatformStyleScope(style: style, child: probe()),
        ),
      );
      expect(enabled, isFalse, reason: '$style');
    }
  });

  testWidgets('行高多出的部分上下平分，按钮文字在正中', (tester) async {
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.cupertino,
    );
    await app.pump(tester, size: const Size(390, 844), app: const TsumugiApp());
    await tester.pumpAndSettle();
    final box = tester.renderObject<RenderBox>(
      find.descendant(of: find.text('导入源'), matching: find.byType(RichText)),
    );
    // 17 / 22，测试字体在基线以上占 0.75：(22 - 17) / 2 + 17 × 0.75。
    // 按字体比例分时是 16.5。
    expect(box.getDryBaseline(box.constraints, TextBaseline.alphabetic), 15.25);
    await app.dispose(tester);
  });

  group('标签栏', () {
    testWidgets('旧系统：贴边高 50，搜索是第 4 个标签', (tester) async {
      _phone(tester);
      final taps = <int>[];
      await tester.pumpWidget(
        _host(
          Scaffold(
            bottomNavigationBar: AppNavigationBar(
              selectedIndex: 0,
              onDestinationSelected: taps.add,
              destinations: _destinations,
            ),
          ),
          native: false,
        ),
      );
      expect(find.byType(CNTabBar), findsNothing);
      expect(tester.getSize(find.byType(c.CupertinoTabBar)).height, 50);
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
      expect(find.byIcon(Icons.person), findsOneWidget);
      await tester.tap(find.text('我的'));
      await tester.tap(find.text('搜索'));
      expect(taps, [2, 3]);
    });

    testWidgets('iOS 26：系统标签栏，搜索是普通标签，图标为 SF Symbols', (tester) async {
      _phone(tester);
      final taps = <int>[];
      await tester.pumpWidget(
        _host(
          Scaffold(
            bottomNavigationBar: AppNavigationBar(
              selectedIndex: 1,
              onDestinationSelected: taps.add,
              destinations: _destinations,
            ),
          ),
          native: true,
        ),
      );
      expect(find.byType(c.CupertinoTabBar), findsNothing);
      final bar = tester.widget<CNTabBar>(find.byType(CNTabBar));
      expect(bar.currentIndex, 1);
      expect(
        [
          for (final item in bar.items)
            (item.icon?.name, item.activeIcon?.name),
        ],
        [
          // 未选中也是实心（ios.md §3.1）。
          ('bookmark.fill', null),
          ('square.stack.3d.up.fill', null),
          ('person.fill', null),
          ('magnifyingglass', null),
        ],
      );
      bar.onTap(2);
      expect(taps, [2]);
      expect(bar.searchItem, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('iOS 26：读屏由 Flutter 语义节点提供，位置对应各标签，触摸仍落到系统控件', (tester) async {
      _phone(tester);
      final handle = tester.ensureSemantics();
      final taps = <int>[];
      await tester.pumpWidget(
        _host(
          Scaffold(
            extendBody: true,
            body: ListView(children: const [SizedBox(height: 3000)]),
            bottomNavigationBar: AppNavigationBar(
              selectedIndex: 0,
              onDestinationSelected: taps.add,
              destinations: _destinations,
            ),
          ),
          native: true,
        ),
      );
      const labels = [
        '收藏，第 1 个标签，共 4 个',
        '源，第 2 个标签，共 4 个',
        '我的，第 3 个标签，共 4 个',
        '搜索，第 4 个标签，共 4 个',
      ];
      SemanticsFinder at(String label) => find.semantics.byLabel(label);
      for (final (index, label) in labels.indexed) {
        expect(
          at(label),
          isSemantics(
            isButton: true,
            isSelected: index == 0,
            hasTapAction: true,
          ),
        );
      }
      // 系统标签栏自己的元素不再读一遍。
      expect(find.semantics.byLabel('收藏'), findsNothing);
      for (final label in labels) {
        tester.semantics.tap(at(label));
      }
      expect(taps, [0, 1, 2, 3]);

      final top = tester.getTopLeft(find.byType(CNTabBar)).dy;
      final rects = [
        for (final node
            in find
                .descendant(
                  of: find.byType(AppNavigationBar),
                  matching: find.byWidgetPredicate(
                    (w) => w is Semantics && w.properties.button == true,
                  ),
                )
                .evaluate())
          tester.getRect(find.byWidget(node.widget)),
      ];
      expect(rects.first, Rect.fromLTWH(21, top + 14, 348 / 4, 62));
      expect(rects.last, Rect.fromLTWH(282, top + 14, 348 / 4, 62));

      final hit = tester.hitTestOnBinding(rects.first.center);
      final native = tester.renderObject(find.byType(CNTabBar));
      expect(
        hit.path.map((entry) => entry.target),
        contains(
          predicate((Object? target) {
            var node = target is RenderObject ? target : null;
            while (node != null && node != native) {
              node = node.parent;
            }
            return node != null;
          }),
        ),
      );
      handle.dispose();
    });

    testWidgets('点「搜索」切到搜索页，标签栏留着；再点一次才弹键盘；切走再回来内容还在', (tester) async {
      for (final native in [false, true]) {
        final app = AppHarness(
          FakeFactory(FakeSource.new),
          style: AppPlatformStyle.cupertino,
          nativeControls: native,
        );
        await app.pump(tester, size: const Size(390, 844));
        AppNavigationBar bar() =>
            tester.widget<AppNavigationBar>(find.byType(AppNavigationBar));
        EditableText field() => tester.widget<EditableText>(
          find.descendant(
            of: find.byKey(const ValueKey('search-field')),
            matching: find.byType(EditableText),
          ),
        );
        bar().onDestinationSelected(3);
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, SearchRoutes.tab);
        expect(bar().selectedIndex, 3);
        expect(find.byTooltip('关闭'), findsNothing);
        expect(field().focusNode.hasFocus, isFalse);

        bar().onDestinationSelected(3);
        await tester.pump();
        expect(field().focusNode.hasFocus, isTrue);
        await tester.enterText(find.byKey(const ValueKey('search-field')), '星');
        // 点输入框以外的地方收起键盘。
        await tester.tapAt(const Offset(195, 600));
        await tester.pump();
        expect(field().focusNode.hasFocus, isFalse);

        bar().onDestinationSelected(3);
        await tester.pump();
        bar().onDestinationSelected(0);
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, '/library');
        expect(tester.testTextInput.isVisible, isFalse);
        bar().onDestinationSelected(3);
        await tester.pumpAndSettle();
        expect(field().controller.text, '星');
        await app.dispose(tester);
      }
    });

    for (final native in [false, true]) {
      final system = native ? 'iOS 26' : '旧系统';

      Future<AppHarness> open(WidgetTester tester) async {
        final app = AppHarness(
          FakeFactory(FakeSource.new),
          style: AppPlatformStyle.cupertino,
          nativeControls: native,
        );
        app.router.go(MeRoutes.root);
        await app.pump(
          tester,
          size: const Size(390, 844),
          app: Consumer(
            builder: (_, ref, _) => MaterialApp.router(
              theme: buildTheme(
                Brightness.light,
                style: AppPlatformStyle.cupertino,
              ),
              routerConfig: ref.watch(routerProvider),
            ),
          ),
        );
        return app;
      }

      final bar = find.byType(AppNavigationBar);
      final page = find.byType(MePage);

      /// 逐帧核对标签栏与旧页的左移一致，返回各帧的位置。
      Future<List<double>> frames(WidgetTester tester, double top) async {
        final positions = <double>[];
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          final position = tester.getTopLeft(bar);
          expect(position.dx, closeTo(tester.getTopLeft(page).dx, .01));
          expect(position.dy, top);
          positions.add(position.dx);
        }
        return positions;
      }

      testWidgets('$system：标签里的下级页都保留标签栏，换页时不动；末尾按标签栏的高度留白', (tester) async {
        final app = await open(tester);
        final rest = tester.getRect(bar);
        final height = rest.height;
        expect(rest.bottom, 844);
        expect(
          MediaQuery.paddingOf(tester.element(find.text('历史'))).bottom,
          height,
        );
        if (native) {
          expect(
            tester
                .widget<CNTabBar>(find.byType(CNTabBar))
                .autoHideOnPageTransition,
            isFalse,
          );
          expect(
            tester.widget<CNTabBar>(find.byType(CNTabBar)).autoHideOnModal,
            isFalse,
          );
        }

        Future<void> still() async {
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 40));
            expect(tester.getRect(bar), rest);
          }
          await tester.pumpAndSettle();
          expect(tester.getRect(bar), rest);
          expect(bar.hitTestable(), findsOneWidget);
        }

        app.router.push(MeRoutes.history).ignore();
        await tester.pump();
        await tester.pump();
        await still();
        expect(
          MediaQuery.paddingOf(tester.element(find.text('还没有阅读记录'))).bottom,
          height,
        );
        app.router.pop();
        await tester.pump();
        await still();

        for (final location in [
          MeRoutes.downloads,
          DownloadRoutes.item('com.example.a', 'x'),
          MeRoutes.appearance,
          MeRoutes.sync,
          MeRoutes.licenses,
          SourcesRoutes.manage,
        ]) {
          app.router.go(location);
          await tester.pumpAndSettle();
          expect(bar.hitTestable(), findsOneWidget, reason: location);
          expect(tester.getRect(bar), rest, reason: location);
        }

        // 规则仓库没有自己的地址；再点一次当前标签，一直回到根页。
        Navigator.of(tester.element(find.byType(SourcesPage)))
            .push(
              AppPageRoute<void>.imperative(
                builder: (_) => const RepositoriesPage(),
              ),
            )
            .ignore();
        await tester.pumpAndSettle();
        expect(find.byType(RepositoriesPage), findsOneWidget);
        expect(tester.getRect(bar), rest);
        tester.widget<AppNavigationBar>(bar).onDestinationSelected(1);
        await tester.pumpAndSettle();
        expect(find.byType(RepositoriesPage), findsNothing);
        expect(app.router.state.uri.path, SourcesRoutes.launcher);
        await app.dispose(tester);
      });

      testWidgets('$system：盖住整个外壳的页面进出时，标签栏也随旧页移动', (tester) async {
        final app = await open(tester);
        final top = tester.getTopLeft(bar).dy;
        app.router.push(Routes.search).ignore();
        await tester.pump();
        await tester.pump();
        final out = await frames(tester, top);
        expect(out.last, lessThan(out.first));
        await tester.pumpAndSettle();
        app.router.pop();
        await tester.pump();
        await frames(tester, top);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(bar), Offset(0, top));
        await app.dispose(tester);
      });
    }
  });

  group('导航栏按钮', () {
    Widget page({required bool native, List<String>? log}) => _host(
      Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => AppPage(
                  title: '规则仓库',
                  actions: [
                    AppPageAction.bar(
                      AppBarItem(
                        label: '源管理',
                        text: '管理',
                        badge: 2,
                        onPressed: () => log?.add('管理'),
                      ),
                    ),
                    AppPageAction(
                      label: '添加',
                      icon: Icons.add,
                      onPressed: () => log?.add('添加'),
                    ),
                    AppPageAction(
                      label: '分享',
                      icon: Icons.share,
                      overflow: true,
                      onPressed: () => log?.add('分享'),
                    ),
                  ],
                  body: const Text('内容'),
                ),
              ),
            ),
            child: const Text('打开'),
          ),
        ),
      ),
      native: native,
    );

    testWidgets('旧系统：蓝色图标与文字，触控区不小于 44', (tester) async {
      _phone(tester);
      final log = <String>[];
      await tester.pumpWidget(page(native: false, log: log));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.byType(NativeBarButtons), findsNothing);
      for (final button in tester.widgetList(find.byType(CupertinoBarButton))) {
        final size = tester.getSize(find.byWidget(button));
        expect(size.shortestSide, greaterThanOrEqualTo(44));
      }
      expect(tester.getCenter(find.text('规则仓库')).dy, 28);
      await tester.tap(find.text('管理'));
      await tester.tap(findTooltip('添加'));
      await tester.tap(findTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('分享'));
      await tester.pumpAndSettle();
      expect(log, ['管理', '添加', '分享']);
      await tester.tap(findTooltip('返回'));
      await tester.pumpAndSettle();
      expect(find.text('内容'), findsNothing);
    });

    testWidgets('iOS 26：44 的玻璃按钮，返回在左，文字单独一个，相邻图标合成一个胶囊', (tester) async {
      _phone(tester);
      final log = <String>[];
      await tester.pumpWidget(page(native: true, log: log));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final buttons = find.byType(CNButton);
      final [back, manage, add] = tester.widgetList<CNButton>(buttons).toList();
      final more = tester.widget<CNPopupMenuButton>(
        find.byType(CNPopupMenuButton),
      );
      expect(
        (back.icon?.name, back.config.style),
        ('chevron.backward', CNButtonStyle.glass),
      );
      expect(tester.getRect(buttons.at(0)), const Rect.fromLTWH(16, 0, 44, 44));
      // 数量是叠在按钮右上角的角标，不写进文字。
      expect(find.text('2'), findsOneWidget);
      expect((manage.label, manage.config.style), ('管理', CNButtonStyle.glass));
      expect(tester.getSize(buttons.at(1)).height, 44);
      // 两个图标共用一块 104 × 44 的玻璃，自己不带玻璃；图标中心隔 56。
      final capsule = tester.getRect(
        find.descendant(
          of: find.byType(NativeBarButtons),
          matching: find.byType(LiquidGlassContainer),
        ),
      );
      expect(capsule, const Rect.fromLTWH(390 - 16 - 104, 0, 104, 44));
      expect(capsule.left - tester.getRect(buttons.at(1)).right, 12);
      expect((add.icon?.name, add.config.style), ('plus', CNButtonStyle.plain));
      expect(more.buttonStyle, CNButtonStyle.plain);
      // 原生按钮在圆角裁剪里时，右滑返回会浮在当前页上（Flutter 3.47）。
      expect(
        find.ancestor(of: buttons.at(2), matching: find.byType(ClipRRect)),
        findsNothing,
      );
      expect(tester.getCenter(buttons.at(2)).dx, capsule.left + 24);
      expect(
        tester.getCenter(find.byType(CNPopupMenuButton)).dx,
        capsule.right - 24,
      );
      manage.onPressed!();
      add.onPressed!();
      more.onPathSelected!([0]);
      expect(log, ['管理', '添加', '分享']);

      // 标题不与两侧的系统按钮重叠。
      final title = tester.getRect(find.text('规则仓库'));
      expect(title.left, greaterThanOrEqualTo(NativeBarButtons.leadingWidth));
      final context = tester.element(find.byType(AppPage));
      final trailing = NativeBarButtons.trailingWidth(context, const [
        AppBarItem(label: '源管理', text: '管理', badge: 2),
        AppBarItem(label: '添加', icon: Icons.add),
        AppBarItem(label: '更多', icon: Icons.more_horiz),
      ]);
      expect(title.right, lessThanOrEqualTo(390 - trailing));
      back.onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('内容'), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets('iOS 26：菜单打开时点别处不会点到下面的内容', (tester) async {
      _phone(tester);
      var taps = 0;
      await tester.pumpWidget(
        _host(
          AppPage(
            title: '页面',
            actions: [
              AppPageAction(
                label: '分享',
                icon: Icons.share,
                overflow: true,
                onPressed: () {},
              ),
            ],
            body: Center(
              child: TextButton(
                onPressed: () => taps++,
                child: const Text('封面'),
              ),
            ),
          ),
          native: true,
        ),
      );
      await tester.pumpAndSettle();
      final barrier = find.byKey(const ValueKey('menu-barrier'));
      Future<void> tapCover() async {
        await tester.tapAt(tester.getCenter(find.text('封面')));
        await tester.pump();
      }

      CNPopupMenuButton menu() => tester.widget(find.byType(CNPopupMenuButton));
      menu().onOpened!();
      await tester.pump();
      await tapCover();
      expect(taps, 0);
      // 没收到关闭的通知也只拦一次。
      expect(barrier, findsNothing);
      await tapCover();
      expect(taps, 1);

      menu().onOpened!();
      await tester.pump();
      expect(barrier, findsOneWidget);
      menu().onClosed!();
      await tester.pump();
      await tapCover();
      expect(taps, 2);

      // 选中后马上撤掉，不挡住接着弹出的窗口。
      menu().onOpened!();
      await tester.pump();
      menu().onPathSelected!([0]);
      await tester.pump();
      expect(barrier, findsNothing);

      menu().onOpened!();
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets('iOS 26：读屏由同位置的语义节点代替系统按钮', (tester) async {
      _phone(tester);
      final handle = tester.ensureSemantics();
      final log = <String>[];
      await tester.pumpWidget(page(native: true, log: log));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      for (final label in [RegExp('^源管理'), '添加', '更多', '返回']) {
        final node = find.semantics.byLabel(label);
        expect(node, findsOne);
        expect(node, isSemantics(isButton: true, isEnabled: true));
        expect(node.evaluate().single.rect.height, 44);
        if (label != '更多') tester.semantics.tap(node);
      }
      await tester.pumpAndSettle();
      expect(log, ['管理', '添加']);
      expect(find.text('内容'), findsNothing, reason: '已返回');
      handle.dispose();
    });

    testWidgets('iOS 26：图标按钮的角标在图标右上角；检查更新时转圈，不可点', (tester) async {
      _phone(tester);
      Future<void> pump(int badge, {bool busy = false, bool pair = false}) =>
          tester.pumpWidget(
            _host(
              AppPage(
                title: '源管理',
                actions: [
                  AppPageAction.bar(
                    AppBarItem(
                      label: '规则仓库',
                      icon: Icons.inventory_2_outlined,
                      badge: badge,
                      busy: busy,
                      onPressed: () {},
                    ),
                  ),
                  if (pair)
                    AppPageAction(
                      label: '添加',
                      icon: Icons.add,
                      onPressed: () {},
                    ),
                ],
                body: const SizedBox(),
              ),
              native: true,
            ),
          );
      final button = find.byType(CNButton);
      await pump(0);
      expect(tester.widget<CNButton>(button).icon?.name, 'shippingbox');
      expect(find.text('0'), findsNothing);

      await pump(3);
      expect(tester.widget<CNButton>(button).icon?.name, 'shippingbox');
      final center = tester.getCenter(button);
      expect(
        tester.getCenter(find.text('3')),
        within(distance: 3, from: center + const Offset(10, -10)),
      );
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('规则仓库.*3')), findsOneWidget);
      semantics.dispose();

      await pump(100, pair: true);
      expect(find.text('99+'), findsOneWidget);

      for (final pair in [false, true]) {
        await pump(0, busy: true, pair: pair);
        expect(find.byType(c.CupertinoActivityIndicator), findsOneWidget);
        expect(button, pair ? findsOneWidget : findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
    });
  });

  group('弹出层', () {
    Widget button(Future<void> Function(BuildContext) open, bool native) =>
        _host(
          Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () => open(context),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
          native: native,
        );

    testWidgets('iOS 26：确认框、操作表与菜单交给系统，返回所选操作的结果', (tester) async {
      final alerts = _mock('cn_alert', [
        {'index': 1},
        null,
      ]);
      bool? confirmed;
      await tester.pumpWidget(
        button(
          (context) async => confirmed = await showAppDialog<bool>(
            context: context,
            title: const Text('删除源'),
            content: const Text('不可撤销'),
            actions: [
              AppDialogAction(label: '取消', onPressed: () => false),
              AppDialogAction(
                label: '删除',
                isDestructive: true,
                onPressed: () => true,
              ),
            ],
          ),
          true,
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);
      final payload = alerts.single.arguments as Map;
      expect((payload['title'], payload['message']), ('删除源', '不可撤销'));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(confirmed, isNull);

      // 分隔线也占一个序号，选中的仍是第二项。
      final menus = _mock('cn_context_menu', [
        [2],
      ]);
      String? picked;
      await tester.pumpWidget(
        button((context) async {
          picked = await showAppMenu<String>(
            context: context,
            position: const RelativeRect.fromLTRB(100, 200, 100, 200),
            items: const [
              AppMenuItem(value: 'a', label: '全部'),
              AppMenuItem(value: 'b', label: '中文', dividerBefore: true),
            ],
          );
        }, true),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(picked, 'b');
      expect(menus.single.method, 'show');
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('没有详细说明的问题也能弹出警告框：iOS 26 是系统的，旧系统由 Flutter 绘制', (tester) async {
      final alerts = _mock('cn_alert', [
        {'index': 0},
      ]);
      Future<void> problem(BuildContext context) async =>
          showAppProblem(context, title: '还不支持音乐', message: '尚未支持');
      await tester.pumpWidget(button(problem, true));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(alerts, hasLength(1));
      expect(find.byType(c.CupertinoAlertDialog), findsNothing);

      await tester.pumpWidget(button(problem, false));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.byType(c.CupertinoAlertDialog), findsOneWidget);
      expect(find.text('还不支持音乐'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('用户自己点的删除，警告框按钮不用红字', (tester) async {
      Future<void> delete(BuildContext context) => showAppDialog<void>(
        context: context,
        title: const Text('清空下载'),
        content: const Text('不可撤销'),
        actions: [
          AppDialogAction(label: '取消', onPressed: () {}),
          AppDialogAction(label: '清除', isDestructive: true, onPressed: () {}),
        ],
      );
      await tester.pumpWidget(button(delete, false));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.byType(c.CupertinoActionSheet), findsNothing);
      for (final action in tester.widgetList<c.CupertinoDialogAction>(
        find.byType(c.CupertinoDialogAction),
      )) {
        expect(action.isDestructiveAction, isFalse);
      }
      await tester.tap(find.text('清除'));
      await tester.pumpAndSettle();

      final alerts = _mock('cn_alert', [
        {'index': 1},
      ]);
      await tester.pumpWidget(button(delete, true));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect('${alerts.single.arguments}', isNot(contains('estructive: true')));
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('系统警告框里的输入框：没填就点「下一步」时再问一次，取消返回空', (tester) async {
      final alerts = _mock('cn_alert', [
        {
          'index': 1,
          'textFields': [' '],
        },
        {
          'index': 1,
          'textFields': [' https://example.com '],
        },
        {
          'index': 0,
          'textFields': ['x'],
        },
      ]);
      final results = <String?>[];
      await tester.pumpWidget(
        button(
          (context) async => results.add(
            await showCupertinoPrompt(
              context,
              title: '添加仓库',
              message: '说明',
              confirm: '下一步',
            ),
          ),
          true,
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect((alerts.length, results.single), (2, 'https://example.com'));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(results.last, isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('长按列表行：菜单从手指处展开；读屏触发时从行的中间展开', (tester) async {
      _phone(tester);
      final positions = <Offset>[];
      await tester.pumpWidget(
        _host(
          Scaffold(
            body: ListView(
              children: [
                CupertinoGroup(
                  children: [
                    CupertinoGroupRow(
                      title: const Text('示例'),
                      onTap: () {},
                      onLongPress: positions.add,
                    ),
                  ],
                ),
              ],
            ),
          ),
          native: false,
        ),
      );
      final handle = tester.ensureSemantics();
      final row = find.byType(CupertinoGroupRow);
      final at = tester.getTopLeft(row) + const Offset(200, 10);
      await tester.longPressAt(at);
      tester.semantics.longPress(find.semantics.byLabel('示例'));
      expect(positions, [at, tester.getCenter(row)]);
      handle.dispose();
    });

    testWidgets('长按封面：iOS 26 用带预览的系统菜单，点按仍打开', (tester) async {
      final log = <String>[];
      Widget cover(bool native) => _host(
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 100,
              height: 150,
              child: CoverAction(
                label: '星之栖处',
                onTap: () => log.add('打开'),
                preview: const ColoredBox(color: Colors.red),
                actions: [
                  AppDialogAction(
                    label: '取消收藏',
                    icon: Icons.delete_outline,
                    isDestructive: true,
                    onPressed: () =>
                        () => log.add('取消收藏'),
                  ),
                ],
                child: const ColoredBox(color: Colors.blue),
              ),
            ),
          ),
        ),
        native: native,
      );
      await tester.pumpWidget(cover(true));
      final menu = tester.widget<CNContextMenu>(find.byType(CNContextMenu));
      expect(
        (menu.showsPreview, menu.previewSize),
        (true, const Size(176, 235)),
      );
      final item = menu.items.single as CNPopupMenuItem;
      expect(
        (item.label, item.icon?.name, item.isDestructive),
        ('取消收藏', 'trash', true),
      );
      menu.onSelected([0]);
      await tester.tap(find.byType(CoverAction));
      expect(log, ['取消收藏', '打开']);

      log.clear();
      await tester.pumpWidget(cover(false));
      expect(find.byType(CNContextMenu), findsNothing);
      await tester.tap(find.byType(CoverAction));
      await tester.pumpAndSettle();
      final press = await tester.startGesture(
        tester.getCenter(find.byType(CoverAction)),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await press.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消收藏'));
      await tester.pumpAndSettle();
      expect(log, ['打开', '取消收藏']);
    });
  });

  for (final native in [true, false]) {
    testWidgets('长按封面的预览不透明（${native ? 'iOS 26' : '旧系统'}）', (tester) async {
      _phone(tester);

      const translucent = ColoredBox(color: Color(0x1F767680));
      await tester.pumpWidget(
        _host(
          Scaffold(
            backgroundColor: Colors.red,
            body: Center(
              child: SizedBox(
                width: 110,
                height: 150,
                child: CoverAction(
                  label: '星之栖处',
                  onTap: () {},
                  preview: translucent,
                  child: translucent,
                ),
              ),
            ),
          ),
          native: native,
        ),
      );
      Finder shown;
      if (native) {
        final menu = tester.widget<CNContextMenu>(find.byType(CNContextMenu));
        final preview = Builder(builder: menu.previewBuilder!);
        await tester.pumpWidget(_host(preview, native: true));
        shown = find.byWidget(preview);
      } else {
        // 没有展开时不加底色，封面也会放在别的底色上。
        expect(find.byWidgetPredicate(_isBackdrop), findsNothing);
        final press = await tester.startGesture(
          tester.getCenter(find.byType(CoverAction)),
        );
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await press.up();
        await tester.pumpAndSettle();
        shown = find.byWidgetPredicate(_isBackdrop);
      }
      expect(shown, findsOneWidget);
      final boundary = tester.renderObject(shown);
      expect(
        boundary,
        paints..something((method, args) {
          final paint = args.whereType<Paint>().firstOrNull;
          return paint != null && paint.color.a == 1;
        }),
      );
    });
  }

  testWidgets('旧系统：菜单收起途中，外面的按钮可以点；打开时点外面只收起菜单', (tester) async {
    _phone(tester);
    var taps = 0;
    final selected = <int>[];
    await tester.pumpWidget(
      _host(
        AppPage(
          title: '页面',
          actions: const [],
          body: Column(
            children: [
              AppMenuButton<int>(
                tooltip: '字幕',
                items: const [
                  AppMenuItem(value: 1, label: '第一项'),
                  AppMenuItem(value: 2, label: '第二项'),
                ],
                onSelected: selected.add,
              ),
              const SizedBox(height: 400),
              AppButton(onPressed: () => taps++, child: const Text('别的按钮')),
            ],
          ),
        ),
        native: false,
      ),
    );
    await tester.tap(findTooltip('字幕'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('别的按钮'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(taps, 0);
    expect(find.text('第一项'), findsNothing);

    await tester.tap(findTooltip('字幕'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第二项'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(selected, [2], reason: '选中即生效，不等收起动画');
    expect(find.text('第二项'), findsOneWidget);
    await tester.tap(find.text('第一项'), warnIfMissed: false);
    await tester.pump();
    expect(selected, [2], reason: '收起途中再点选项不再生效');
    await tester.tap(find.text('别的按钮'));
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(selected, [2]);
  });

  test('没有对应 SF Symbol 的图标返回 null', () {
    expect(sfSymbolName(Icons.arrow_back), 'chevron.backward');
    expect(sfSymbolName(Icons.ac_unit), isNull);
  });

  testWidgets('iOS 26 起开关与滑块用系统控件，读屏仍能操作', (tester) async {
    final handle = tester.ensureSemantics();
    final toggled = <bool>[];
    final moved = <double>[];
    final ended = <double>[];
    Widget controls({required bool native}) => _host(
      Column(
        children: [
          AppSwitch(value: true, semanticLabel: '启用', onChanged: toggled.add),
          CupertinoTrackSlider(
            label: '字号',
            value: 18,
            min: 12,
            max: 40,
            divisions: 28,
            format: (value) => '${value.round()} 磅',
            onChanged: moved.add,
            onChangeEnd: ended.add,
          ),
        ],
      ),
      native: native,
    );
    await tester.pumpWidget(controls(native: false));
    expect(find.byType(CNSwitch), findsNothing);
    expect(find.byType(CNSlider), findsNothing);

    await tester.pumpWidget(controls(native: true));
    expect(tester.widget<CNSlider>(find.byType(CNSlider)).step, 1);
    expect(
      tester.getSemantics(find.bySemanticsLabel('启用')),
      isSemantics(isToggled: true, hasTapAction: true),
    );
    tester.semantics.tap(find.semantics.byLabel('启用'));
    expect(toggled, [false]);
    expect(
      tester.getSemantics(find.bySemanticsLabel('字号')),
      isSemantics(isSlider: true, value: '18 磅', increasedValue: '19 磅'),
    );
    tester.semantics.increase(find.semantics.byLabel('字号'));
    expect(moved, [19]);
    expect(ended, [19]);

    await tester.pumpWidget(
      _host(
        Directionality(
          textDirection: TextDirection.rtl,
          child: CupertinoTrackSlider(
            label: '页码',
            value: 1,
            max: 9,
            divisions: 9,
            format: (value) => '${value.round()}',
            onChanged: moved.add,
          ),
        ),
        native: true,
      ),
    );
    final flip = tester.widget<Transform>(
      find
          .ancestor(of: find.byType(CNSlider), matching: find.byType(Transform))
          .first,
    );
    expect(flip.transform.entry(0, 0), -1);
    handle.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  group('分段控件', () {
    Widget segmented(
      ValueChanged<int> onChanged,
      int selected, {
      String? spoken,
    }) => Center(
      child: SizedBox(
        width: 300,
        child: AppSegmented<int>(
          segments: [
            AppSegment(value: 0, label: Text('全部', semanticsLabel: spoken)),
            const AppSegment(value: 1, label: Text('漫画')),
            const AppSegment(value: 2, label: Text('小说')),
          ],
          selected: selected,
          onChanged: onChanged,
        ),
      ),
    );

    testWidgets('iOS 26 起用系统控件，读屏可以摸到每一段', (tester) async {
      final picked = <int>[];
      await tester.pumpWidget(_host(segmented(picked.add, 1), native: true));
      final control = tester.widget<CNSegmentedControl>(
        find.byType(CNSegmentedControl),
      );
      expect(control.labels, ['全部', '漫画', '小说']);
      expect(control.selectedIndex, 1);
      control.onValueChanged(1);
      control.onValueChanged(2);
      expect(picked, [2]);

      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _host(segmented(picked.add, 1, spoken: '全部类型'), native: true),
      );
      tester.semantics.tap(find.semantics.byLabel('全部类型'));
      expect(picked, [2, 0]);
      expect(
        tester.getSemantics(find.bySemanticsLabel('漫画')),
        isSemantics(isSelected: true, isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('从系统控件上开始滚动页面时不切换', (tester) async {
      final picked = <int>[];
      await tester.pumpWidget(
        _host(
          ListView(
            children: [segmented(picked.add, 0), const SizedBox(height: 2000)],
          ),
          native: true,
        ),
      );
      CNSegmentedControl control() =>
          tester.widget(find.byType(CNSegmentedControl));
      final at = tester.getCenter(find.byType(CNSegmentedControl));
      final drag = await tester.startGesture(at);
      await drag.moveBy(const Offset(0, -30));
      await drag.moveBy(const Offset(0, -10));
      await tester.pump();
      control().onValueChanged(1);
      await drag.up();
      await tester.pumpAndSettle();
      expect(picked, isEmpty);

      final tap = await tester.startGesture(
        tester.getCenter(find.byType(CNSegmentedControl)),
      );
      await tap.up();
      await tester.pumpAndSettle();
      expect(picked, [1]);
    });

    testWidgets('旧系统按住滑块拖动，松手后切换', (tester) async {
      final picked = <int>[];
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => segmented(
              (value) => setState(() => picked.add(value)),
              picked.lastOrNull ?? 0,
            ),
          ),
          native: false,
        ),
      );
      final thumb = find.byWidgetPredicate(
        (w) => w is FractionallySizedBox && w.widthFactor == 1 / 3,
      );
      double thumbX() => tester
          .getCenter(
            find.descendant(of: thumb, matching: find.byType(DecoratedBox)),
          )
          .dx;
      final drag = await tester.startGesture(tester.getCenter(find.text('全部')));
      await drag.moveBy(const Offset(30, 0));
      await drag.moveTo(tester.getCenter(find.text('小说')));
      await tester.pumpAndSettle();
      expect(picked, isEmpty);
      expect(
        thumbX(),
        moreOrLessEquals(tester.getCenter(find.text('小说')).dx, epsilon: 1),
      );
      await drag.up();
      await tester.pumpAndSettle();
      expect(picked, [2]);

      // 不是从滑块开始的横滑不切换；点按照常。
      await tester.drag(find.text('全部'), const Offset(90, 0));
      expect(picked, [2]);
      await tester.tap(find.text('漫画'));
      expect(picked, [2, 1]);
    });
  });
}
