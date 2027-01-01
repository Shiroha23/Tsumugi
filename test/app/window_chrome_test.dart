import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/window_buttons.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/l10n/l10n.dart';
import 'package:tsumugi/features/settings/fluent_settings_page.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/ui/window_fullscreen.dart';
import 'package:tsumugi/shared/ui/window_pip.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('tsumugi/window');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'backdrop' ? 'mica' : null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('拖放按顺序只导入 JSON 清单', () async {
    final opened = <String>[];
    WindowChrome.listen((path) async => opened.add(path));
    addTearDown(() => WindowChrome.listen(null));
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        const MethodCall('dropFiles', [
          '源.JSON',
          'skip.json.txt',
          null,
          'second.json',
        ]),
      ),
      null,
    );
    expect(opened, ['源.JSON', 'second.json']);
  });

  test('Windows forwards brightness and logical LTRB rectangles', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(await WindowChrome.backdrop(), 'mica');
    await WindowChrome.setDark(true);
    await WindowChrome.setCaption(32, const [Rect.fromLTWH(8.5, 0, 40, 32)]);
    expect(calls.map((c) => c.method), ['backdrop', 'setDark', 'setCaption']);
    expect(calls[1].arguments, true);
    expect(calls.last.arguments, {
      'height': 32.0,
      'interactiveRects': [
        [8.5, 0.0, 48.5, 32.0],
      ],
    });
  });

  test('legacy backdrop and absent runner', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    messenger.setMockMethodCallHandler(channel, (_) async => 'legacy');
    expect(await WindowChrome.backdrop(), 'legacy');
    messenger.setMockMethodCallHandler(channel, null);
    expect(await WindowChrome.backdrop(), 'legacy');
    await WindowChrome.setCaption(0, const []);
  });

  testWidgets('全屏时不显示标题栏，整条标题区都是客户区', (tester) async {
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, _) => const SizedBox.expand())],
    );
    addTearDown(router.dispose);
    addTearDown(() => windowFullscreen.value = false);
    await tester.pumpWidget(
      f.FluentApp.router(
        routerConfig: router,
        builder: (_, child) => WindowFrame(router: router, child: child!),
      ),
    );
    await tester.pumpAndSettle();
    final content = find.byType(SizedBox).last;
    expect(tester.getRect(content).top, 32);

    windowFullscreen.value = true;
    await tester.pumpAndSettle();
    expect(tester.getRect(content).top, 0);
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(calls.lastWhere((c) => c.method == 'setCaption').arguments, {
      'height': 32.0,
      'interactiveRects': [
        [0.0, 0.0, width, 32.0],
      ],
    });

    windowFullscreen.value = false;
    await tester.pumpAndSettle();
    expect(tester.getRect(content).top, 32);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('画中画小窗：没有标题栏，拖入的文件不打开', (tester) async {
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, _) => const SizedBox.expand())],
    );
    addTearDown(router.dispose);
    addTearDown(() => windowPip.value = false);
    await tester.pumpWidget(
      f.FluentApp.router(
        routerConfig: router,
        builder: (_, child) => WindowFrame(router: router, child: child!),
      ),
    );
    await tester.pumpAndSettle();
    final content = find.byType(SizedBox).last;
    windowPip.value = true;
    await tester.pumpAndSettle();
    expect(tester.getRect(content).top, 0);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('dropFiles', ['a.json'])),
      null,
    );
    await tester.pumpAndSettle();
    expect(find.byType(f.ContentDialog), findsNothing);
    expect(tester.takeException(), isNull);

    windowPip.value = false;
    await tester.pumpAndSettle();
    expect(tester.getRect(content).top, 32);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('小说标题栏按实际按钮尺寸注册点击区域', (tester) async {
    var selected = false;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => StatefulBuilder(
            builder: (context, setState) {
              return WindowCaptionContent(
                title: '小说 · 第一章',
                settingsSelected: selected,
                onSettings: () => setState(() => selected = !selected),
                child: const SizedBox(),
              );
            },
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      f.FluentApp.router(
        routerConfig: router,
        builder: (_, child) => WindowFrame(router: router, child: child!),
      ),
    );
    await tester.pumpAndSettle();
    final button = find.byType(WindowReadingSettingsButton);
    final bounds = tester.getRect(button);
    expect(bounds.height, 32);
    expect(bounds.top, 0);
    expect(calls.lastWhere((call) => call.method == 'setCaption').arguments, {
      'height': 32.0,
      'interactiveRects': [
        [bounds.left, bounds.top, bounds.right, bounds.bottom],
      ],
    });
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(tester.widget<WindowReadingSettingsButton>(button).selected, isTrue);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('详情与设置在各窗口宽度下更新标题栏点击区域', (tester) async {
    var taps = 0;
    final showDetail = ValueNotifier(true);
    addTearDown(showDetail.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SizedBox()),
        GoRoute(
          path: '/reader',
          builder: (_, _) => ValueListenableBuilder(
            valueListenable: showDetail,
            builder: (_, visible, _) => WindowCaptionContent(
              title: visible ? '纸船经过了很多扇门' * 20 : '纸船',
              onDetail: visible ? () => taps++ : null,
              onSettings: () {},
              child: const SizedBox(),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      f.FluentApp.router(
        routerConfig: router,
        builder: (_, child) => WindowFrame(router: router, child: child!),
      ),
    );
    await tester.pumpAndSettle();
    router.push('/reader');
    await tester.pumpAndSettle();
    final content = tester.element(find.byType(WindowCaptionContent));
    WindowCaptionScope.maybeOf(content)!.paneToggle!.value = (
      toggle: () {},
      dismiss: () => false,
      enabled: true,
    );

    final back = find.widgetWithIcon(f.IconButton, f.WindowsIcons.back);
    final menu = find.widgetWithIcon(
      f.IconButton,
      f.WindowsIcons.global_nav_button,
    );
    final detail = find.widgetWithText(WindowCaptionButton, '详情');
    final settings = find.byType(WindowReadingSettingsButton);
    void checkRects(List<Finder> buttons) {
      final rects = buttons.map(tester.getRect);
      expect(calls.lastWhere((call) => call.method == 'setCaption').arguments, {
        'height': 32.0,
        'interactiveRects': [
          for (final r in rects) [r.left, r.top, r.right, r.bottom],
        ],
      });
      // 返回按钮上下各留 2，其余与标题栏同高。
      expect(rects.first, const Rect.fromLTWH(4, 2, 40, 28));
      expect(rects.skip(1).every((r) => r.height == 32 && r.top == 0), isTrue);
    }

    for (final width in [1280.0, 600.0, 400.0, 360.0, 400.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(settings).right, width - 138);
      checkRects([back, if (width >= 400) detail, settings]);
      // 页面自己有标题栏内容时没有导航窗格。
      expect(menu, findsNothing);
      if (width >= 400) {
        expect(tester.getRect(settings).left - tester.getRect(detail).right, 8);
        final title = find.text('纸船经过了很多扇门' * 20);
        expect(tester.getRect(detail).left - tester.getRect(title).right, 16);
        await tester.tap(detail);
        await tester.pumpAndSettle();
      } else {
        expect(detail, findsNothing);
      }
    }
    expect(taps, 4);
    showDetail.value = false;
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
    checkRects([back, settings]);
    router.pop();
    await tester.pumpAndSettle();
    // 回到有导航窗格的页面，切换按钮出现在最左边。
    expect(tester.getRect(menu), const Rect.fromLTWH(4, 2, 40, 28));
    checkRects([menu]);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  for (final replaceMenu in [false, true]) {
    testWidgets('标题栏报告浮层按钮区域并在${replaceMenu ? '同帧关菜单推新页面' : '新页面打开菜单'}时清除旧标题', (
      tester,
    ) async {
      const title = '小说 · 第一章';
      var details = 0;
      var settings = 0;

      const reader = Key('reader');
      const next = Key('next');
      Page<void>? readerPage;
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SizedBox()),
          GoRoute(
            path: '/reader',
            // Keep route settings and widget identity steady across the push.
            pageBuilder: (_, state) => readerPage ??= NoTransitionPage<void>(
              key: state.pageKey,
              child: WindowCaptionContent(
                title: title,
                onDetail: () => details++,
                onSettings: () => settings++,
                child: const SizedBox.expand(key: reader),
              ),
            ),
          ),
          GoRoute(
            path: '/next',
            pageBuilder: (_, state) => CustomTransitionPage<void>(
              key: state.pageKey,
              opaque: false,
              transitionsBuilder: (_, _, _, child) => child,
              child: const SizedBox.expand(key: next),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        f.FluentApp.router(
          routerConfig: router,
          builder: (_, child) => WindowFrame(router: router, child: child!),
        ),
      );
      router.push<void>('/reader').ignore();
      await tester.pumpAndSettle();
      final detail = find.widgetWithText(WindowCaptionButton, '详情');
      final readingSettings = find.byType(WindowReadingSettingsButton);
      final popup = find.text('浮层内容');
      void openPopup(Key anchor) => showDialog<void>(
        context: tester.element(find.byKey(anchor)),
        builder: (_) => const Center(child: Text('浮层内容')),
      ).ignore();

      openPopup(reader);
      await tester.pumpAndSettle();
      expect(popup, findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(
        calls.lastWhere((call) => call.method == 'setCaption').arguments,
        containsPair(
          'interactiveRects',
          containsAll(
            [detail, readingSettings]
                .map(tester.getRect)
                .map((rect) => [rect.left, rect.top, rect.right, rect.bottom]),
          ),
        ),
      );
      if (replaceMenu) {
        Navigator.of(tester.element(popup)).pop();
        router.push<void>('/next').ignore();
        await tester.pump();
        await tester.pump();
      } else {
        await tester.tap(readingSettings);
        await tester.pumpAndSettle();
        expect(popup, findsNothing);
        expect(settings, 0);
        await tester.tap(readingSettings);
        expect(settings, 1);
        router.push<void>('/next').ignore();
        await tester.pumpAndSettle();
      }
      expect(find.byKey(next), findsOneWidget);
      expect(find.byKey(reader), findsOneWidget);
      expect(find.text(title), findsNothing);
      expect(detail, findsNothing);
      expect(readingSettings, findsNothing);
      expect(find.text('Tsumugi'), findsOneWidget);

      openPopup(next);
      await tester.pumpAndSettle();
      expect(popup, findsOneWidget);
      tester.element(find.byType(WindowCaptionContent)).markNeedsBuild();
      await tester.pumpAndSettle();
      expect(find.text(title), findsNothing);
      expect(detail, findsNothing);
      expect(readingSettings, findsNothing);
      expect(details, 0);
      await tester.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  testWidgets('源主页面上推入的任务页显示返回，返回后又不显示', (tester) async {
    final router = GoRouter(
      initialLocation: '/history',
      routes: [
        GoRoute(path: '/history', builder: (_, _) => const SizedBox()),
        GoRoute(path: '/source/:id', builder: (_, _) => const SizedBox()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      f.FluentApp.router(
        routerConfig: router,
        builder: (_, child) => WindowFrame(router: router, child: child!),
      ),
    );
    router.push<void>('/source/com.example.a').ignore();
    await tester.pumpAndSettle();
    final back = find.byIcon(f.WindowsIcons.back);
    expect(back, findsNothing);

    // 与验证 / 登录页相同：直接推入根 Navigator，路由地址不变。
    const task = Key('task');
    var cancelled = 0;
    router.routerDelegate.navigatorKey.currentState!
        .push<void>(
          MaterialPageRoute(
            builder: (context) => PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                if (didPop) return;
                cancelled++;
                Navigator.of(context).pop();
              },
              child: const WindowCaptionContent(
                title: '验证 / 登录 · example.com',
                child: SizedBox.expand(key: task),
              ),
            ),
          ),
        )
        .ignore();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/source/com.example.a');
    expect(back, findsOneWidget);

    // 任务页上打开对话框时返回按钮不消失。
    showDialog<void>(
      context: tester.element(find.byKey(task)),
      builder: (_) => const SizedBox(),
    ).ignore();
    await tester.pumpAndSettle();
    expect(back, findsOneWidget);
    router.routerDelegate.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();

    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(cancelled, 1);
    expect(find.byKey(task), findsNothing);
    expect(router.state.uri.path, '/source/com.example.a');
    expect(back, findsNothing);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('普通 Navigator 保留浮层下的标题并清除页面下的标题', (tester) async {
    const title = '普通 Navigator 标题';
    final caption = WindowCaptionController()..addListener(() {});
    addTearDown(caption.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            WindowCaptionScope(hasBack: false, caption: caption, child: child!),
        home: const WindowCaptionContent(
          title: title,
          child: SizedBox.expand(),
        ),
      ),
    );
    final context = tester.element(find.byType(WindowCaptionContent));
    final navigator = Navigator.of(context);
    expect(caption.value?.title, title);
    showDialog<void>(
      context: context,
      builder: (_) => const SizedBox(),
    ).ignore();
    await tester.pumpAndSettle();
    expect(caption.value?.title, title);

    navigator.pop();
    await tester.pumpAndSettle();
    navigator
        .push<void>(MaterialPageRoute(builder: (_) => const SizedBox()))
        .ignore();
    await tester.pumpAndSettle();
    expect(caption.value, isNull);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(caption.value?.title, title);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'caption registers the visible back button and clears it on pop',
    (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const SizedBox(),
            routes: [
              GoRoute(path: 'next', builder: (_, _) => const SizedBox()),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        f.FluentApp.router(
          routerConfig: router,
          builder: (_, child) => WindowFrame(router: router, child: child!),
        ),
      );
      await tester.pumpAndSettle();
      List<Object?> rects() =>
          (calls.lastWhere((c) => c.method == 'setCaption').arguments
                  as Map)['interactiveRects']
              as List<Object?>;
      expect(rects(), isEmpty);
      router.go('/next');
      await tester.pumpAndSettle();
      final button = find.widgetWithIcon(f.IconButton, f.WindowsIcons.back);
      final r = tester.getRect(button);
      expect(r, const Rect.fromLTWH(4, 2, 40, 28));
      expect(rects(), [
        [r.left, r.top, r.right, r.bottom],
      ]);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(rects(), isEmpty);
      expect(router.canPop(), isFalse);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('窗口按钮与标题栏同高，照原生侧发来的状态显示', (tester) async {
    final semantics = tester.ensureSemantics();
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, _) => const SizedBox())],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      f.FluentApp.router(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (_, child) => WindowFrame(router: router, child: child!),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> send(int hover, int pressed, {bool maximized = false}) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('windowButtons', {
            'hover': hover,
            'pressed': pressed,
            'maximized': maximized,
          }),
        ),
        null,
      );
      await tester.pump();
    }

    final buttons = find.byType(WindowButtons);
    final width = tester.getSize(find.byType(WindowFrame)).width;
    expect(tester.getRect(buttons), Rect.fromLTWH(width - 138, 0, 138, 32));
    final resources = f.FluentTheme.of(tester.element(buttons)).resources;
    Finder box(IconData icon) => find
        .ancestor(
          of: find.byWidgetPredicate(
            (w) => w is Icon && w.icon?.codePoint == icon.codePoint,
          ),
          matching: find.byType(ColoredBox),
        )
        .first;
    Color fill(IconData icon) => tester.widget<ColoredBox>(box(icon)).color;
    const maximize = IconData(0xe922);
    expect(tester.getCenter(box(maximize)).dy, 16);
    expect(fill(maximize), const Color(0x00000000));

    await send(9, 0);
    expect(fill(maximize), resources.subtleFillColorSecondary);
    await send(9, 9);
    expect(fill(maximize), resources.subtleFillColorTertiary);
    await send(20, 0);
    expect(fill(f.WindowsIcons.chrome_close), const Color(0xffc42b1c));
    expect(fill(maximize), const Color(0x00000000));
    await send(0, 0, maximized: true);
    expect(box(f.WindowsIcons.chrome_restore), findsOneWidget);

    // 读屏触发时交给原生侧执行。
    for (final (label, hit) in [('最小化', 8), ('还原', 9), ('关闭', 20)]) {
      tester.semantics.tap(find.semantics.byLabel(label));
      await tester.pump();
      expect(calls.last.method, 'pressButton');
      expect(calls.last.arguments, hit);
    }
    semantics.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('设置四个子页由标题栏返回，面包屑使用三个文字层级', (tester) async {
    const sections = {
      'appearance': '外观',
      'video': '视频',
      'sync': 'WebDAV 同步',
      'about': '关于',
    };
    final router = GoRouter(
      initialLocation: '/me',
      routes: [
        GoRoute(
          path: '/me',
          builder: (_, _) => const FluentSettingsPage(children: []),
          routes: [
            for (final entry in sections.entries)
              GoRoute(
                path: entry.key,
                builder: (_, _) => FluentSettingsPage(
                  section: entry.value,
                  children: const [],
                ),
              ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      f.FluentApp.router(
        routerConfig: router,
        builder: (_, child) => AppPlatformStyleScope(
          style: AppPlatformStyle.fluent,
          child: WindowFrame(router: router, child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final mark = find.byType(FluentAppMark);
    expect(tester.getSize(mark), const Size.square(16));
    final markText = tester.widget<Text>(find.text('T'));
    expect(markText.style?.fontSize, 10);
    expect(markText.style?.fontWeight, FontWeight.bold);
    final decoration =
        tester
                .widget<Container>(
                  find.descendant(of: mark, matching: find.byType(Container)),
                )
                .decoration!
            as BoxDecoration;
    final theme = f.FluentTheme.of(tester.element(mark));
    expect(decoration.borderRadius, BorderRadius.circular(4));
    expect(
      decoration.color,
      theme.accentColor.defaultBrushFor(theme.brightness),
    );

    for (final entry in sections.entries) {
      router.push('/me/${entry.key}');
      await tester.pumpAndSettle();
      final back = find.widgetWithIcon(f.IconButton, f.WindowsIcons.back);
      expect(back, findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is AppIconButton && w.label == '返回'),
        findsNothing,
      );
      final crumb = find.byKey(const ValueKey('settings-breadcrumb'));
      final colors = f.FluentTheme.of(tester.element(crumb)).resources;
      final parent = tester.widget<f.HyperlinkButton>(
        find.descendant(of: crumb, matching: find.byType(f.HyperlinkButton)),
      );
      expect(
        parent.style?.foregroundColor?.resolve({}),
        colors.textFillColorPrimary,
      );
      final divider = tester.widget<Icon>(
        find.descendant(
          of: crumb,
          matching: find.byIcon(f.FluentIcons.chevron_right_med),
        ),
      );
      expect(divider.color, colors.textFillColorPrimary);
      final title = tester.widget<Text>(find.text(entry.value));
      expect(title.style?.color, colors.textFillColorPrimary);
      expect(title.style?.fontSize, 28);
      expect(title.style?.fontWeight, FontWeight.w600);

      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/me');
      expect(back, findsNothing);
    }
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  for (final mode in ['mica', 'legacy']) {
    testWidgets(
      'WindowFrame forwards light, dark and light once each ($mode)',
      (tester) async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return call.method == 'backdrop' ? mode : null;
        });
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const WindowLayer(child: SizedBox.expand()),
            ),
          ],
        );
        addTearDown(router.dispose);
        for (final brightness in [
          Brightness.light,
          Brightness.dark,
          Brightness.light,
        ]) {
          await tester.pumpWidget(
            MaterialApp.router(
              theme: ThemeData(brightness: brightness),
              routerConfig: router,
              builder: (_, child) => WindowFrame(router: router, child: child!),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byType(WindowCaptionScope),
            mode == 'legacy' ? findsNothing : findsOneWidget,
          );
          expect(
            tester.getTopLeft(find.byType(WindowLayer)).dy,
            mode == 'legacy' ? 0 : 32,
          );
          final dark = brightness == Brightness.dark;
          final fill = dark ? const Color(0x4d3a3a3a) : const Color(0x80ffffff);
          expect(
            tester
                .widget<Material>(
                  find
                      .descendant(
                        of: find.byType(WindowLayer),
                        matching: find.byType(Material),
                      )
                      .first,
                )
                .color,
            mode == 'mica'
                ? fill
                : Color.alphaBlend(
                    fill,
                    dark ? const Color(0xff202020) : const Color(0xfff3f3f3),
                  ),
          );
        }
        expect(
          calls.where((c) => c.method == 'setDark').map((c) => c.arguments),
          [false, true, false],
        );
        await tester.pumpWidget(const SizedBox());
        expect(
          calls
              .where((c) => c.method == 'setCaption')
              .map((c) => (c.arguments as Map)['height']),
          mode == 'legacy' ? isEmpty : equals([32.0, 0.0]),
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }

  testWidgets('solid fallback composites the layer over the window base', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      final dark = brightness == Brightness.dark;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const WindowCaptionScope(
            hasBack: false,
            child: WindowLayer(child: SizedBox.expand()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final layer = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(WindowLayer),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(layer.color!.a, 1);
      expect(
        layer.color,
        Color.alphaBlend(
          dark ? const Color(0x4d3a3a3a) : const Color(0x80ffffff),
          dark ? const Color(0xff202020) : const Color(0xfff3f3f3),
        ),
      );
    }
  });

  test('non-Windows skips channel', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(await WindowChrome.backdrop(), 'legacy');
    await WindowChrome.setDark(false);
    await WindowChrome.setCaption(32, const []);
    expect(calls, isEmpty);
  });
}
