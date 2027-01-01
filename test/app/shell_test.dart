import 'package:fluent_ui/fluent_ui.dart' as f;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart'
    show
        OffsetLayer,
        RenderClipPath,
        RenderClipRRect,
        RenderClipRect,
        RenderStack,
        RenderParagraph;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/access_keys.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/sidebar.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/features/explore/explore_controller.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/features/search/search_controller.dart';
import 'package:tsumugi/features/search/search_page.dart';
import 'package:tsumugi/features/sources/repository/repositories_page.dart';
import 'package:tsumugi/features/sources/sources_launcher_page.dart';
import 'package:tsumugi/features/sources/sources_page.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/window_class.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';

const _compact = Size(400, 800);
const _medium = Size(700, 800);
const _expanded = Size(1200, 800);

Future<AppHarness> _pump(
  WidgetTester tester,
  Size size, {
  List<MethodCall>? captionCalls,
  List<String> sources = const [],
}) async {
  final app = AppHarness(
    FakeFactory(FakeSource.new),
    style: AppPlatformStyle.fluent,
  );
  if (sources.isNotEmpty) await app.install(tester, sources);
  if (captionCalls == null) {
    await app.pump(tester, size: size);
  } else {
    const channel = MethodChannel('tsumugi/window');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      captionCalls.add(call);
      return call.method == 'backdrop' ? 'mica' : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await app.pump(
      tester,
      size: size,
      app: f.FluentApp.router(
        routerConfig: app.router,
        // 与 app.dart 一样挂上访问键层：标题栏按钮的布局要经过它。
        builder: (_, child) => AccessKeys(
          child: WindowFrame(router: app.router, child: child!),
        ),
      ),
    );
  }
  return app;
}

Finder _sidebar(SidebarItem item) =>
    find.byKey(ValueKey('sidebar-${item.name}'));

List<double> _ltrb(Rect r) => [r.left, r.top, r.right, r.bottom];

Finder _captionToggle() =>
    find.widgetWithIcon(f.IconButton, f.WindowsIcons.global_nav_button);

f.NavigationPane _pane(WidgetTester tester) =>
    tester.widget<f.NavigationView>(find.byType(f.NavigationView)).pane!;

bool _selected(WidgetTester tester, SidebarItem item) =>
    _pane(tester).selectedItem.key == ValueKey('sidebar-${item.name}');

const _frameDir = String.fromEnvironment('CONTROL_MOTION_FRAMES');

Future<void> _headerFrame(WidgetTester tester, String name) async {
  if (_frameDir.isEmpty) return;
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(const Rect.fromLTWH(0, 0, 340, 340));
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    await File('$_frameDir/header-$name.png')
        .writeAsBytes(bytes.buffer.asUint8List());
  });
}

void main() {
  test('按宽度分三档', () {
    expect(WindowClass.fromWidth(360), WindowClass.compact);
    expect(WindowClass.fromWidth(599.9), WindowClass.compact);
    expect(WindowClass.fromWidth(600), WindowClass.medium);
    expect(WindowClass.fromWidth(839.9), WindowClass.medium);
    expect(WindowClass.fromWidth(840), WindowClass.expanded);
  });

  test('旧地址重定向到新地址，其他地址不变', () {
    String? r(String s) => legacyRedirect(Uri.parse(s));
    expect(r('/explore'), '/sources');
    expect(r('/settings'), '/me');
    expect(r('/settings/about'), '/me/about');
    expect(r('/settings/sync?x=1'), '/me/sync?x=1');
    expect(r('/downloads/a/x'), '/me/downloads/a/x');
    expect(r('/settingsx'), isNull);
    expect(r('/library'), isNull);
    expect(r('/search?q=星'), isNull);
    expect(r('/sources/manage'), isNull);
  });

  test('侧栏按地址选中', () {
    expect(sidebarSelection('/library'), SidebarItem.library);
    expect(sidebarSelection('/me/history'), SidebarItem.history);
    expect(sidebarSelection('/me/downloads'), SidebarItem.downloads);
    expect(sidebarSelection('/sources'), SidebarItem.sources);
    expect(sidebarSelection('/sources/manage'), SidebarItem.sources);
    expect(sidebarSelection('/sources', fluent: true), isNull);
    expect(
      sidebarSelection('/sources/manage', fluent: true),
      SidebarItem.sources,
    );
    expect(
      sidebarSelection('/sources/manage/repositories', fluent: true),
      SidebarItem.sources,
    );
    expect(sidebarSelection('/me'), SidebarItem.settings);
    expect(sidebarSelection('/me/about'), SidebarItem.settings);
    expect(sidebarSelection('/source/a'), isNull);
  });

  for (final reduce in [false, true]) {
    for (final (mode, size) in [('Minimal', _compact), ('Compact', _medium)]) {
      testWidgets('$mode 覆盖式展开的窗格用 Acrylic${reduce ? '（减少动画）' : ''}', (
        tester,
      ) async {
        if (reduce) {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }
        final app = await _pump(tester, size);
        Finder paneAcrylic() => find.ancestor(
          of: _sidebar(SidebarItem.library).hitTestable(),
          matching: find.byType(f.Acrylic),
        );
        expect(paneAcrylic(), findsNothing);
        await tester.tap(find.byType(f.PaneToggleButton).hitTestable().first);
        await tester.pumpAndSettle();
        // WinUI NavigationViewDefaultPaneBackground = AcrylicInAppFillColorDefaultBrush。
        expect(paneAcrylic(), findsOneWidget);
        // 阴影由 Acrylic 画在形状外侧；外层不能再画 BoxShadow，
        // 否则 BackdropFilter 会把窗格自己的阴影采样进材质而发暗。
        expect(tester.widget<f.Acrylic>(paneAcrylic()).elevation, 10);
        final shadowed = find.ancestor(
          of: paneAcrylic(),
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                ((w.decoration as BoxDecoration).boxShadow?.isNotEmpty ??
                    false),
          ),
        );
        expect(shadowed, findsNothing);

        // Acrylic 的阴影画在形状外侧，窗格外层不能再裁剪（否则阴影被裁掉）。
        // 从 Acrylic 往上直到整窗的 Stack，不应有任何裁剪。
        final clips = <String>[];
        for (
          RenderObject? r = tester.renderObject(paneAcrylic()).parent;
          r != null && r is! RenderStack;
          r = r.parent
        ) {
          if (r is RenderClipRect ||
              r is RenderClipPath ||
              r is RenderClipRRect) {
            clips.add(r.toStringShort());
          }
        }
        expect(clips, isEmpty);
        await app.dispose(tester);
      });
    }
  }

  testWidgets('最少模式：汉堡菜单切换收藏 / 源管理 / 设置', (tester) async {
    final app = await _pump(tester, const Size(600, 800), captionCalls: []);
    Future<void> choose(SidebarItem item) async {
      await tester.tap(_captionToggle());
      await tester.pumpAndSettle();
      await tester.tap(_sidebar(item).hitTestable());
    }

    expect(find.text('还没有收藏'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-entry')), findsNothing);

    await choose(SidebarItem.sources);
    await tester.pumpAndSettle();

    expect(app.router.state.uri.path, SourcesRoutes.manage);
    expect(find.text('还没有安装任何源'), findsOneWidget);

    await choose(SidebarItem.settings);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppListTile, '历史'), findsNothing);
    expect(find.widgetWithText(AppListTile, '下载'), findsNothing);
    expect(find.widgetWithText(AppListTile, 'WebDAV 同步'), findsOneWidget);
    await choose(SidebarItem.downloads);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me/downloads');
    expect(
      find.byKey(const ValueKey('download-storage-overview')),
      findsOneWidget,
    );
    expect(find.text('还没有下载的内容'), findsOneWidget);

    await choose(SidebarItem.library);
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏'), findsOneWidget);
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  for (final reduceMotion in [false, true]) {
    testWidgets(
      'Compact caption toggle and overlay (reduced motion: $reduceMotion)',
      (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: reduceMotion);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        final calls = <MethodCall>[];
        final app = await _pump(
          tester,
          const Size(900, 800),
          captionCalls: calls,
        );
        final toggle = _captionToggle();
        final search = find.byKey(const ValueKey('sidebar-search'));
        final libraryLabel = find.descendant(
          of: _sidebar(SidebarItem.library),
          matching: find.text('收藏'),
        );
        final content = find.text('还没有收藏');
        final contentPosition = tester.getCenter(content);
        final view = tester.state<f.NavigationViewState>(
          find.byType(f.NavigationView),
        );
        List<Object?> interactiveRects() =>
            (calls.lastWhere((call) => call.method == 'setCaption').arguments
                    as Map)['interactiveRects']
                as List<Object?>;

        expect(
          tester
              .widget<Icon>(find.byIcon(f.WindowsIcons.global_nav_button))
              .semanticLabel,
          '导航菜单',
        );
        final bounds = tester.getRect(toggle);
        expect(bounds, const Rect.fromLTWH(4, 2, 40, 44));
        // ☰ 与标志、标题同在 48 高标题栏的竖直中线上。
        expect(
          tester.getCenter(find.byIcon(f.WindowsIcons.global_nav_button)).dy,
          24,
        );
        expect(tester.getCenter(find.byType(FluentAppMark)).dy, 24);
        expect(interactiveRects(), [
          [bounds.left, bounds.top, bounds.right, bounds.bottom],
          _ltrb(tester.getRect(search)),
        ]);
        final mark = find.byType(FluentAppMark);
        // 只有一个按钮：按钮右外边距 2、LeftHeaderPaddingColumn 2。
        expect(tester.getTopLeft(mark).dx, 48);
        expect(find.byType(f.PaneToggleButton), findsNothing);
        // 搜索只在标题栏，图标条里没有放大镜。
        expect(find.byIcon(f.WindowsIcons.search), findsOneWidget);
        expect(libraryLabel, findsNothing);

        for (final dismiss in [
          () => tester.tap(toggle),
          () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
          () => tester.tapAt(const Offset(600, 400)),
        ]) {
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          expect(view.compactOverlayOpen, isTrue);
          expect(view.isMinimalPaneOpen, isFalse);
          expect(libraryLabel, findsOneWidget);
          expect(find.byType(f.PaneToggleButton), findsNothing);
          expect(search, findsOneWidget);
          expect(tester.getTopLeft(search).dy, 8);
          expect(tester.getCenter(content), contentPosition);

          await dismiss();
          await tester.pumpAndSettle();
          expect(view.compactOverlayOpen, isFalse);
          expect(libraryLabel, findsNothing);
        }

        Focus.of(tester.element(find.byIcon(f.WindowsIcons.global_nav_button)))
            .requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(view.compactOverlayOpen, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(view.compactOverlayOpen, isFalse);

        tester.view.physicalSize = const Size(1280, 800);
        await tester.pumpAndSettle();
        expect(tester.getRect(toggle), bounds);
        // 只有一个按钮：按钮右外边距 2、LeftHeaderPaddingColumn 2。
        expect(tester.getTopLeft(mark).dx, 48);
        expect(interactiveRects(), [
          _ltrb(bounds),
          _ltrb(tester.getRect(search)),
        ]);
        expect(find.byType(f.PaneToggleButton), findsNothing);
        await app.dispose(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }

  for (final (mode, size, reduceMotion) in [
    ('Expanded', _expanded, false),
    ('Compact overlay', _medium, false),
    ('Minimal overlay', _compact, false),
    ('Compact overlay with reduced motion', _medium, true),
    ('Minimal overlay with reduced motion', _compact, true),
  ]) {
    testWidgets('$mode aligns the sidebar icon and title to the pane start', (
      tester,
    ) async {
      if (reduceMotion) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      final app = await _pump(tester, size, captionCalls: []);
      try {
        if (size != _expanded) {
          await tester.tap(_captionToggle());
          await tester.pumpAndSettle();
        }
        final library = _sidebar(SidebarItem.library);
        final icon = find.descendant(of: library, matching: find.byType(Icon));
        final title = find.descendant(of: library, matching: find.text('收藏'));
        final paneStart = tester.getTopLeft(find.byType(f.NavigationView)).dx;
        expect(
          [
            tester.getTopLeft(icon).dx - paneStart,
            tester.getTopLeft(title).dx - paneStart,
          ],
          [closeTo(16, 0.5), closeTo(48, 0.5)],
        );
      } finally {
        await app.dispose(tester);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  testWidgets('标题栏搜索框相对窗口居中、随窗口缩短，放不下时收起名称并靠左', (tester) async {
    final app = await _pump(tester, const Size(1280, 800), captionCalls: []);
    final search = find.byKey(const ValueKey('sidebar-search'));
    final mark = find.byType(FluentAppMark);
    for (final width in [1280.0, 1008.0, 900.0, 640.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      final box = tester.getRect(search);
      expect(box.center, Offset(width / 2, 24), reason: '$width');
      expect(box.height, 32);
      expect(box.width, lessThanOrEqualTo(580));
      expect(box.right, lessThanOrEqualTo(width - 138 - 48));
      expect(mark, findsOneWidget);
      expect(
        tester.getTopRight(find.text('Tsumugi')).dx,
        lessThanOrEqualTo(box.left),
      );
    }
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(tester.getSize(search).width, 580);

    tester.view.physicalSize = const Size(420, 800);
    await tester.pumpAndSettle();
    expect(find.text('Tsumugi'), findsNothing);
    expect(tester.getTopLeft(mark).dx, 48);
    final box = tester.getRect(search);
    expect(box.left, 48 + 16 + 16);
    expect(box.right, 420 - 138 - 48 - 16);
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('窗口失焦时标志、搜索框只变淡一次，按钮换成三级色', (tester) async {
    final app = await _pump(tester, _expanded, captionCalls: []);
    double opacity(Finder finder) => tester
        .widgetList<Opacity>(
          find.ancestor(of: finder, matching: find.byType(Opacity)),
        )
        .fold(1, (value, widget) => value * widget.opacity);
    final mark = find.byType(FluentAppMark);
    final search = find.byKey(const ValueKey('sidebar-search'));
    final toggle = find.byIcon(f.WindowsIcons.global_nav_button);
    expect([opacity(mark), opacity(search), opacity(toggle)], [1, 1, 1]);

    void focus(ui.ViewFocusState state) =>
        tester.binding.handleViewFocusChanged(
          ui.ViewFocusEvent(
            viewId: tester.view.viewId,
            state: state,
            direction: ui.ViewFocusDirection.undefined,
          ),
        );
    focus(ui.ViewFocusState.unfocused);
    await tester.pumpAndSettle();
    expect([opacity(mark), opacity(search), opacity(toggle)], [.5, .5, 1]);
    final element = tester.element(toggle);
    expect(
      IconTheme.of(element).color,
      f.FluentTheme.of(element).resources.textFillColorTertiary,
    );
    focus(ui.ViewFocusState.focused);
    await tester.pumpAndSettle();
    expect([opacity(mark), opacity(search), opacity(toggle)], [1, 1, 1]);
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('宽窗口的导航切换按钮把窗格收成图标条，内容区跟着变宽，本次运行内保留', (tester) async {
    final app = await _pump(tester, const Size(1280, 800), captionCalls: []);
    final toggle = _captionToggle();
    final label = find.descendant(
      of: _sidebar(SidebarItem.library),
      matching: find.text('收藏'),
    );
    final icon = find.descendant(
      of: _sidebar(SidebarItem.library),
      matching: find.byType(Icon),
    );
    double left() => tester.getTopLeft(find.byType(WindowLayer).first).dx;
    final iconLeft = tester.getTopLeft(icon).dx;
    expect(toggle, findsOneWidget);
    expect(left(), 320);

    await tester.tap(toggle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    // 收窄途中内容区贴着窗格，文字由窗格裁剪，图标不动。
    expect(left(), inExclusiveRange(48, 320));
    expect(label, findsOneWidget);
    expect(tester.getTopLeft(icon).dx, iconLeft);
    final clip = find
        .ancestor(
          of: label,
          matching: find.byWidgetPredicate(
            (w) => w is ClipRect && w.clipBehavior == Clip.hardEdge,
          ),
        )
        .evaluate()
        .map((e) => tester.getRect(find.byWidget(e.widget)).right);
    expect(clip, contains(left()));
    await tester.pumpAndSettle();
    expect(left(), 48);
    expect(label, findsNothing);
    expect(tester.getTopLeft(icon).dx, iconLeft);

    // Esc 与切换页面不会改变收起状态；窗口变窄再变宽也保留。
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tap(_sidebar(SidebarItem.history));
    await tester.pumpAndSettle();
    expect(left(), 48);
    tester.view.physicalSize = const Size(900, 800);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(left(), 48);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(left(), 48);

    await tester.tap(toggle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(left(), inExclusiveRange(48, 320));
    await tester.pumpAndSettle();
    expect(left(), 320);
    expect(label, findsOneWidget);
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('标题栏搜索：Ctrl+K 聚焦、回车搜索、Esc 清空并把焦点还给页面', (tester) async {
    final app = await _pump(tester, const Size(900, 800), captionCalls: []);
    final search = find.byKey(const ValueKey('sidebar-search'));
    bool focused() => tester.widget<f.TextBox>(search).focusNode!.hasFocus;
    Future<void> ctrlK() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    expect(focused(), isFalse);
    await ctrlK();
    expect(focused(), isTrue);
    await tester.enterText(search, '星');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('“星”的搜索结果'), findsOneWidget);
    expect(focused(), isFalse);
    expect(tester.widget<f.TextBox>(search).controller!.text, '星');

    // 返回与汉堡按钮同时在时，名称仍显示完整。
    final name = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('Tsumugi'),
        matching: find.byType(RichText),
      ),
    );
    expect(name.didExceedMaxLines, isFalse);
    expect(
      name.size.width,
      greaterThanOrEqualTo(name.getMaxIntrinsicWidth(99)),
    );

    // 焦点已还给页面，快捷键仍然有效。
    await ctrlK();
    expect(focused(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(focused(), isFalse);
    expect(tester.widget<f.TextBox>(search).controller!.text, isEmpty);
    expect(find.byType(SearchPage), findsOneWidget);
    await ctrlK();
    expect(focused(), isTrue);

    // 右键菜单要用到标题栏自己的 Overlay。
    await tester.enterText(search, '夜');
    await tester.tap(search, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('对话框打开时停用标题栏搜索；占满窗口的页面没有搜索，标题栏回到 32', (tester) async {
    final calls = <MethodCall>[];
    final app = await _pump(tester, const Size(1280, 800), captionCalls: calls);
    final search = find.byKey(const ValueKey('sidebar-search'));
    double height() =>
        (calls.lastWhere((c) => c.method == 'setCaption').arguments
                as Map)['height']
            as double;
    expect(height(), 48);
    final navigator = app.router.routerDelegate.navigatorKey.currentState!;
    navigator.push(
      f.FluentDialogRoute<void>(
        context: navigator.context,
        builder: (_) => const f.ContentDialog(title: Text('对话框')),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<f.TextBox>(search).enabled, isFalse);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(tester.widget<f.TextBox>(search).enabled, isTrue);

    navigator.push(
      f.FluentPageRoute<void>(
        builder: (_) =>
            const WindowCaptionContent(title: '阅读', child: SizedBox.expand()),
      ),
    );
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(height(), 32);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(search, findsOneWidget);
    expect(height(), 48);
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Compact pane keeps its vertical layout through the animation', (
    tester,
  ) async {
    // Exercise the pane's own toggle, as used when there is no native caption.
    final app = await _pump(tester, _medium);
    try {
      final library = _sidebar(SidebarItem.library);
      final toggle = _captionToggle();
      final toggleRect = tester.getRect(toggle);
      final magnifier = find.byIcon(f.WindowsIcons.search);
      final field = find.byKey(const ValueKey('sidebar-search'));
      final searchCenter = tester.getCenter(magnifier).dy;

      void expectPositions(String frame) {
        final search = field.evaluate().isEmpty ? magnifier : field;
        expect(tester.getTopLeft(library).dy, closeTo(86, 0.5), reason: frame);
        expect(tester.getRect(toggle), toggleRect, reason: frame);
        expect(
          tester.getCenter(search).dy,
          closeTo(searchCenter, 1),
          reason: frame,
        );
      }

      expect(field, findsNothing);
      expectPositions('settled closed');
      expect(searchCenter, closeTo(62, 1));
      for (final phase in ['opening', 'closing']) {
        await tester.tap(toggle);
        await tester.pump();
        for (var ms = 0; ms <= 320; ms += 8) {
          expectPositions('$phase at $ms ms');
          if (ms < 320) await tester.pump(const Duration(milliseconds: 8));
        }
        await tester.pumpAndSettle();
        expect(field, phase == 'opening' ? findsOneWidget : findsNothing);
        if (phase == 'opening') expect(tester.getTopLeft(field).dy, 46);
        expectPositions('settled after $phase');
      }
    } finally {
      await app.dispose(tester);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('空的搜索页上从侧栏搜索，会真的开始搜索', (tester) async {
    final app = await _pump(tester, const Size(1280, 800));
    app.router.go('/search');
    await tester.pumpAndSettle();
    const hint = '输入关键词，搜索收藏和所有已启用的源';
    expect(find.text(hint), findsOneWidget);
    for (final query in ['星', '夜']) {
      await tester.enterText(
        find.byKey(const ValueKey('sidebar-search')),
        query,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('“$query”的搜索结果'), findsOneWidget);
      expect(find.text(hint), findsNothing);
      final page = tester.element(find.byType(SearchPage));
      expect(
        ProviderScope.containerOf(page)
            .read(sourceSearchControllerProvider)
            .keyword,
        query,
      );
    }
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Compact overlay stays open-looking while collapsing', (
    tester,
  ) async {
    final app = await _pump(tester, const Size(700, 800), captionCalls: []);
    try {
      final library = _sidebar(SidebarItem.library);
      final pane = find.ancestor(
        of: library,
        matching: find.byWidgetPredicate(
          (widget) => widget is AnimatedContainer && widget.key is GlobalKey,
        ),
      );
      final acrylic = find.ancestor(
        of: library,
        matching: find.byType(f.Acrylic),
      );
      final label = find.descendant(of: library, matching: find.text('收藏'));
      final field = find.byKey(const ValueKey('sidebar-search'));
      final icon = find.descendant(of: library, matching: find.byType(Icon));
      final toggle = _captionToggle().hitTestable().first;
      double width() => tester.getSize(pane).width;

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(width(), 320);

      await tester.tap(toggle);
      await tester.pump();
      expect(acrylic, findsOneWidget);
      expect(label, findsOneWidget);
      expect(field, findsOneWidget);

      var previousWidth = width();
      const frame = Duration(milliseconds: 8);
      await tester.pump(frame);
      expect(width(), allOf(lessThan(320), greaterThan(48)));
      for (var ms = 8; ms <= 320; ms += 8) {
        final paneWidth = width();
        expect(paneWidth, lessThanOrEqualTo(previousWidth), reason: '$ms ms');
        if (paneWidth > 48) {
          expect(acrylic, findsOneWidget, reason: '$ms ms');
          expect(tester.getSize(acrylic).width, paneWidth, reason: '$ms ms');
          expect(label, findsOneWidget, reason: '$ms ms');
          expect(field, findsOneWidget, reason: '$ms ms');
        }
        previousWidth = paneWidth;
        if (!tester.binding.hasScheduledFrame) break;
        await tester.pump(frame);
      }

      await tester.pumpAndSettle();
      expect(acrylic, findsNothing);
      expect(label, findsNothing);
      expect(width(), 48);
      expect(tester.getTopLeft(icon).dx, closeTo(16, 0.5));
    } finally {
      await app.dispose(tester);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Expanded and Minimal keep their open search layout', (
    tester,
  ) async {
    for (final (size, searchTop) in [(_expanded, 6.0), (_compact, 47.5)]) {
      final app = await _pump(tester, size);
      try {
        if (size == _compact) {
          await tester.tap(_captionToggle().hitTestable().first);
          await tester.pumpAndSettle();
        }
        final field = find.byKey(const ValueKey('sidebar-search'));
        expect(tester.getTopLeft(field).dy, closeTo(searchTop, 0.01));
        expect(
          tester.getTopLeft(_sidebar(SidebarItem.library)).dy,
          closeTo(searchTop + 40, 0.01),
        );
      } finally {
        await app.dispose(tester);
      }
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Compact collapse keeps sidebar icons at the rail position', (
    tester,
  ) async {
    final app = await _pump(tester, _medium, captionCalls: []);
    try {
      const sourceId = 'com.example.collapse';
      await app.install(tester, [fakeManifestJson(sourceId, explore: true)]);
      await tester.pumpAndSettle();

      Finder iconIn(Finder item, Type type) =>
          find.descendant(of: item, matching: find.byType(type));
      final library = iconIn(_sidebar(SidebarItem.library), Icon);
      final source = iconIn(
        find.byKey(const ValueKey('sidebar-source-$sourceId')),
        FluentSourceIcon,
      );
      final settings = iconIn(_sidebar(SidebarItem.settings), Icon);
      final toggle = _captionToggle();
      final view = tester.state<f.NavigationViewState>(
        find.byType(f.NavigationView),
      );
      final paneStart = tester.getTopLeft(find.byType(f.NavigationView)).dx;
      double x(Finder icon) => tester.getTopLeft(icon).dx - paneStart;

      void expectIconPositions(String frame) {
        expect(
          [x(library), x(source), x(settings)],
          [closeTo(16, 0.5), closeTo(14, 0.5), closeTo(16, 0.5)],
          reason: 'Library, 20 px source icon and Settings $frame',
        );
      }

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(view.compactOverlayOpen, isTrue);
      expectIconPositions('in the fully open overlay');

      await tester.tap(toggle);
      await tester.pump();
      expect(view.compactOverlayOpen, isFalse);

      for (var ms = 0; ms <= 320; ms += 8) {
        final frame = 'at $ms ms into collapse';
        expectIconPositions(frame);
        if (ms < 320) await tester.pump(const Duration(milliseconds: 8));
      }
      await tester.pumpAndSettle();
      expectIconPositions('in the settled rail');

      await tester.tap(toggle);
      await tester.pump();
      expect(view.compactOverlayOpen, isTrue);
      for (var ms = 0; ms <= 320; ms += 8) {
        expectIconPositions('at $ms ms into opening');
        if (ms < 320) await tester.pump(const Duration(milliseconds: 8));
      }
      await tester.pumpAndSettle();
      expectIconPositions('in the settled open overlay');
    } finally {
      await app.dispose(tester);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('「源」标题收起与展开：200 ms 变高度，文字前 100 ms 淡出、后 100 ms 淡入', (
    tester,
  ) async {
    const id = 'com.example.badge';
    final app = await _pump(
      tester,
      _expanded,
      captionCalls: [],
      sources: [fakeManifestJson(id, explore: true)],
    );
    final header = find.byKey(const ValueKey('sidebar-source-header'));
    final item = find.byKey(const ValueKey('sidebar-source-$id'));
    final opacity = find.descendant(of: header, matching: find.byType(Opacity));
    const curve = Cubic(0, .35, .15, 1);
    final top = tester.getTopLeft(item).dy;

    Future<void> expectFrames({required bool closing}) async {
      app.container.read(fluentPaneCollapsedProvider.notifier).toggle();
      await tester.pump();
      await tester.pump();
      var last = 0;
      for (final ms in [0, 50, 100, 150, 200]) {
        await tester.pump(Duration(milliseconds: ms - last));
        last = ms;
        await _headerFrame(tester, '${closing ? 'close' : 'open'}-$ms');
        final done = curve.transform(ms / 200);
        final height = closing ? 40 * (1 - done) : 40 * done;
        expect(
          tester.getSize(header).height,
          closeTo(height, .5),
          reason: '$ms',
        );
        expect(tester.getTopLeft(item).dy, closeTo(top - 40 + height, .5));
        final fade = closing
            ? 1 - curve.transform((ms / 100).clamp(0, 1))
            : curve.transform(((ms - 100) / 100).clamp(0, 1));
        expect(
          tester.widget<Opacity>(opacity).opacity,
          closeTo(fade, .01),
          reason: '$ms',
        );
      }
      await tester.pumpAndSettle();
    }

    await expectFrames(closing: true);
    await expectFrames(closing: false);
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  for (final size in [_medium, _expanded]) {
    testWidgets('${size.width} 收起的窗格在运行中关掉「减弱动态效果」后仍不显示「源」标题', (tester) async {
      final platform = tester.platformDispatcher;
      platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(platform.clearAccessibilityFeaturesTestValue);
      final app = await _pump(
        tester,
        size,
        captionCalls: [],
        sources: [fakeManifestJson('com.example.badge', explore: true)],
      );
      if (size == _expanded) {
        await tester.tap(_captionToggle());
        await tester.pumpAndSettle();
      }
      final header = find.byKey(const ValueKey('sidebar-source-header'));
      expect(tester.getSize(header).height, 0);
      platform.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures();
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, 0);

      await tester.tap(_captionToggle());
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, 40);
      await app.dispose(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  for (final (mode, size) in [('Expanded', _expanded), ('Compact', _medium)]) {
    testWidgets('$mode 窗格的「源」标题和源管理 footer', (tester) async {
      final app = AppHarness(
        FakeFactory(FakeSource.new),
        style: AppPlatformStyle.fluent,
      );
      try {
        const id = 'com.example.badge';
        await app.install(tester, [fakeManifestJson(id, explore: true)]);
        await app.pump(tester, size: size);
        expect(find.text('管理'), findsNothing);
        expect(find.byKey(const ValueKey('sidebar-manage')), findsNothing);

        // 展开时为 40 高的分组标题；图标条里整行消失，不留空位。
        final open = size == _expanded;
        final header = find.byKey(const ValueKey('sidebar-source-header'));
        final bounds = tester.getRect(header);
        expect(bounds.height, open ? 40 : 0);
        expect(
          tester
                  .getCenter(find.byKey(const ValueKey('sidebar-source-$id')))
                  .dy -
              tester.getCenter(_sidebar(SidebarItem.downloads)).dy,
          open ? 80 : 40,
        );
        if (open) {
          final label = find.descendant(of: header, matching: find.text('源'));
          final style = tester.widget<Text>(label).style!;
          expect(tester.getTopLeft(label).dx, 16);
          expect(style.fontSize, 14);
          expect(style.fontWeight, FontWeight.w600);
          expect(
            style.color,
            f.FluentTheme.of(tester.element(header))
                .resources
                .textFillColorSecondary,
          );
        }

        final manage = _sidebar(SidebarItem.sources);
        expect(_pane(tester).footerItems.map((item) => item.key), const [
          ValueKey('sidebar-sources'),
          ValueKey('sidebar-settings'),
        ]);
        expect(
          tester.getCenter(_sidebar(SidebarItem.settings)).dy -
              tester.getCenter(manage).dy,
          40,
        );
        if (size == _medium) {
          final tooltip = tester.widget<f.Tooltip>(
            find.ancestor(of: manage, matching: find.byType(f.Tooltip)),
          );
          expect(tooltip.message ?? tooltip.richMessage?.toPlainText(), '源管理');
          expect(find.text('源管理'), findsNothing);
        } else {
          expect(
            find.descendant(of: manage, matching: find.text('源管理')),
            findsOneWidget,
          );
        }

        await tester.tap(manage);
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, SourcesRoutes.manage);
        expect(find.byType(SourcesPage), findsOneWidget);
        expect(find.byType(SourcesLauncherPage), findsNothing);
        expect(_selected(tester, SidebarItem.sources), isTrue);

        await tester.tap(find.widgetWithText(f.Button, '规则仓库'));
        await tester.pumpAndSettle();
        expect(find.byType(RepositoriesPage), findsOneWidget);
        expect(_selected(tester, SidebarItem.sources), isTrue);
      } finally {
        await app.dispose(tester);
      }
    });
  }

  testWidgets('Compact 窗格保留 20×20 源图标并沿图标条居中', (tester) async {
    final app = await _pump(tester, const Size(900, 800));
    try {
      await app.install(tester, [
        fakeManifestJson('com.example.badge', name: '示例', explore: true),
      ]);
      await tester.pumpAndSettle();
      final badge = find.byType(FluentSourceIcon);
      expect(badge, findsOneWidget);
      expect(tester.getSize(badge), const Size.square(20));
      expect(tester.getCenter(badge).dx, 24);
    } finally {
      await app.dispose(tester);
    }
  });

  for (final (width, mode) in [
    (639.0, f.PaneDisplayMode.minimal),
    (640.0, f.PaneDisplayMode.minimal),
    (641.0, f.PaneDisplayMode.compact),
    (1007.0, f.PaneDisplayMode.compact),
    (1008.0, f.PaneDisplayMode.expanded),
  ]) {
    testWidgets('窗格断点 $width', (tester) async {
      final app = await _pump(tester, Size(width, 800));
      expect(
        tester
            .widget<f.NavigationView>(find.byType(f.NavigationView))
            .pane!
            .displayMode,
        mode,
      );
      await app.dispose(tester);
    });
  }

  testWidgets('侧栏已选中项悬停时保留 Fluent 选中状态', (tester) async {
    final app = await _pump(tester, _expanded);
    final tile = _sidebar(SidebarItem.library);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);

    expect(_selected(tester, SidebarItem.library), isTrue);
    await mouse.addPointer(location: tester.getCenter(tile));
    await tester.pumpAndSettle();
    expect(_selected(tester, SidebarItem.library), isTrue);
    expect(
      find.descendant(of: tile, matching: find.byType(f.ToggleButton)),
      findsNothing,
    );

    await mouse.removePointer();
    await app.dispose(tester);
  });

  testWidgets('宽屏：侧栏含搜索框、历史与下载，按地址选中', (tester) async {
    final app = await _pump(tester, _expanded);
    expect(find.byType(AppNavigationBar), findsNothing);
    expect(find.byKey(const ValueKey('sidebar-search')), findsOneWidget);
    // 宽屏时搜索框在侧栏，页面内不再显示搜索入口。
    expect(find.byKey(const ValueKey('search-entry')), findsNothing);
    expect(_selected(tester, SidebarItem.library), isTrue);

    await tester.tap(_sidebar(SidebarItem.history));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me/history');
    expect(find.text('还没有阅读记录'), findsOneWidget);
    expect(_selected(tester, SidebarItem.history), isTrue);
    expect(_selected(tester, SidebarItem.library), isFalse);

    await tester.tap(_sidebar(SidebarItem.downloads));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me/downloads');
    expect(_selected(tester, SidebarItem.downloads), isTrue);

    await tester.tap(_sidebar(SidebarItem.settings));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me');
    expect(_selected(tester, SidebarItem.settings), isTrue);

    await tester.tap(_sidebar(SidebarItem.sources));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, SourcesRoutes.manage);
    expect(_selected(tester, SidebarItem.sources), isTrue);

    await tester.tap(_sidebar(SidebarItem.library));
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏'), findsOneWidget);
    await app.dispose(tester);
  });

  test('Fluent 窗格排序按 sortOrder 取前 8 个，打开记录变化不影响结果', () async {
    final app = AppHarness(FakeFactory());
    addTearDown(app.db.close);
    final ids = [for (var i = 0; i < 10; i++) 'com.example.s$i'];
    for (final id in ids) {
      await app.registry.importText(fakeManifestJson(id, explore: true));
    }
    await app.registry.reorder(ids.reversed.toList());
    final sources = (await app.registry.getAll()).reversed.toList();
    final initial = const ExplorePreferences.empty();
    final withRecent = initial.opened(ids[0], 100).opened(ids[3], 200);
    final before = orderExploreSources(sources, initial.recent);
    final after = orderExploreSources(sources, withRecent.recent);
    expect(after.first.id, ids[3]);
    expect(before, isNot(after));
    final expected = ids.reversed.take(8);
    for (final input in [sources, before, after]) {
      expect(
        fluentSidebarSources(input, sidebarSourceLimit).map((s) => s.id),
        expected,
      );
    }
    expect(sources.map((s) => s.id), ids);
  });

  testWidgets('Fluent 窗格显示用户排序的前 8 个可浏览源，点击后顺序不变', (tester) async {
    final ids = [for (var i = 0; i < 10; i++) 'com.example.s$i'];
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.fluent,
      explorePreferences: MemoryExplorePreferencesStore(
        ExplorePreferences().opened(ids[9], 100).opened(ids[8], 200),
      ),
    );
    await app.install(tester, [
      fakeManifestJson('com.example.plain', name: '只搜'),
      for (final (i, id) in ids.indexed)
        fakeManifestJson(id, name: '源$i', explore: true),
    ]);
    await app.pump(tester, size: _expanded);
    Finder source(String id) => find.byKey(ValueKey('sidebar-source-$id'));

    List<String> visibleSources() =>
        ids.where((id) => source(id).evaluate().isNotEmpty).toList()..sort(
          (a, b) => tester
              .getTopLeft(source(a))
              .dy
              .compareTo(tester.getTopLeft(source(b)).dy),
        );

    final before = visibleSources();
    expect(before, ids.take(sidebarSourceLimit));
    expect(source('com.example.plain'), findsNothing);

    await tester.tap(source(ids[3]));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/source/${ids[3]}');
    expect(app.explorePreferences.value.recent.first.sourceId, ids[3]);
    expect(visibleSources(), before);
    await app.dispose(tester);
  });

  testWidgets('Fluent 源管理页拖动排序后更新窗格', (tester) async {
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.fluent,
    );
    const ids = [
      'com.example.first',
      'com.example.second',
      'com.example.third',
    ];
    await app.install(tester, [
      for (final id in ids) fakeManifestJson(id, explore: true),
    ]);
    await app.pump(tester, size: _expanded);
    Iterable<Key?> sidebarKeys() =>
        _pane(tester).items
            .whereType<f.PaneItem>()
            .skip(3)
            .map((item) => item.key);
    ValueKey<String> keyFor(String id) => ValueKey('sidebar-source-$id');
    expect(sidebarKeys(), ids.map(keyFor));

    await tester.tap(_sidebar(SidebarItem.sources));
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('排序'));
    await tester.pumpAndSettle();
    final handles = find.byType(ReorderableDragStartListener);
    final start = tester.getCenter(handles.first);
    final end = tester.getCenter(handles.last);
    final drag = await tester.startGesture(start);
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await drag.moveBy((end - start) / 10);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(sidebarKeys(), [keyFor(ids[1]), keyFor(ids[2]), keyFor(ids[0])]);
    await app.dispose(tester);
  });

  test('侧栏按地址选中源', () {
    expect(sidebarSourceOf('/source/com.example.a'), 'com.example.a');
    expect(sidebarSourceOf('/source/com.example.a/page/x'), 'com.example.a');
    expect(sidebarSourceOf('/sources'), isNull);
    expect(sidebarSourceOf('/library'), isNull);
  });

  testWidgets('展开和 Compact 的导航项高 36，行距 40', (tester) async {
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.fluent,
    );
    await app.install(tester, [
      fakeManifestJson('com.example.a', explore: true),
      fakeManifestJson('com.example.b', explore: true),
    ]);
    for (final size in [_expanded, _medium]) {
      await app.pump(tester, size: size);
      final library = _sidebar(SidebarItem.library);
      final history = _sidebar(SidebarItem.history);
      final downloads = _sidebar(SidebarItem.downloads);
      final sources = _sidebar(SidebarItem.sources);
      final settings = _sidebar(SidebarItem.settings);
      final sourceA = find.byKey(
        const ValueKey('sidebar-source-com.example.a'),
      );
      final sourceB = find.byKey(
        const ValueKey('sidebar-source-com.example.b'),
      );
      for (final item in [
        library,
        history,
        downloads,
        sources,
        settings,
        sourceA,
        sourceB,
      ]) {
        expect(tester.getSize(item).height, 36);
      }
      double y(Finder item) => tester.getCenter(item).dy;
      expect(y(history) - y(library), 40);
      expect(y(downloads) - y(history), 40);
      final sourceCenters = [y(sourceA), y(sourceB)]..sort();
      expect(sourceCenters.last - sourceCenters.first, 40);
      expect(y(settings) - y(sources), 40);
    }
    await app.dispose(tester);
  });

  testWidgets('宽屏：侧栏搜索框尺寸、位置与图标对齐', (tester) async {
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.fluent,
    );
    for (final brightness in Brightness.values) {
      await app.pump(
        tester,
        size: _expanded,
        app: f.FluentApp(
          theme: buildFluentTheme(brightness, null, false),
          home: const Scaffold(body: AppSidebar(location: '/library')),
        ),
      );
      final field = find.byKey(const ValueKey('sidebar-search'));
      double centerY(Finder matching) =>
          tester.getCenter(find.descendant(of: field, matching: matching)).dy;

      final fieldRect = tester.getRect(field);
      expect(fieldRect.height, 32);
      expect(fieldRect.top, 6);
      expect(
        tester.getTopLeft(_sidebar(SidebarItem.library)).dy - fieldRect.bottom,
        8,
      );
      final iconCenter = centerY(find.byIcon(f.WindowsIcons.search));
      final placeholder = find.text('搜索收藏和所有源');
      expect(centerY(placeholder), closeTo(iconCenter, 2));
      expect(
        tester.getCenter(find.byIcon(f.WindowsIcons.search)).dx,
        greaterThan(tester.getCenter(placeholder).dx),
      );
      expect(find.text('Ctrl+K'), findsNothing);
    }
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('宽屏：侧栏搜索框回车进入搜索页并带入关键词', (tester) async {
    final app = await _pump(tester, _expanded);
    final field = find.byKey(const ValueKey('sidebar-search'));
    await tester.enterText(field, '  ');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsNothing);

    await tester.enterText(field, '星');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    expect(app.router.state.uri.toString(), '/search?q=%E6%98%9F');
    expect(tester.widget<f.TextBox>(field).controller!.text, '星');
    expect(
      find.descendant(
        of: find.byType(SearchPage),
        matching: find.byType(f.TextBox),
      ),
      findsNothing,
    );
    await app.dispose(tester);
  });

  testWidgets('Command+K：宽屏聚焦侧栏搜索框，窄屏打开搜索页', (tester) async {
    var app = await _pump(tester, _expanded);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    final field = tester.widget<f.TextBox>(
      find.byKey(const ValueKey('sidebar-search')),
    );
    expect(field.focusNode!.hasFocus, isTrue);
    // Esc 清空并失焦。
    await tester.enterText(find.byKey(const ValueKey('sidebar-search')), '星');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field.controller!.text, isEmpty);
    expect(field.focusNode!.hasFocus, isFalse);
    await app.dispose(tester);

    app = await _pump(tester, _compact);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('旧地址经路由重定向', (tester) async {
    final app = await _pump(tester, _compact);
    app.router.go('/settings');
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/me');
    expect(find.widgetWithText(AppListTile, 'WebDAV 同步'), findsOneWidget);

    for (final path in ['/explore', SourcesRoutes.launcher]) {
      app.router.go('$path?from=$path');
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, SourcesRoutes.manage);
      expect(app.router.state.uri.queryParameters['from'], path);
    }

    app.router.go('/search');
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    expect(find.byKey(const ValueKey('search-field')), findsNothing);
    await app.dispose(tester);
  });

  group('外壳之外的页面（§4.7 第 3 步）', () {
    const comic = 'com.example.comic';

    Future<AppHarness> open(WidgetTester tester, Size size) async {
      final app = AppHarness(
        FakeFactory(
          (manifest) => FakeSource(
            manifest,
            onDetail: (id) async => Detail(
              id: id,
              title: '星之书',
              units: [
                for (var i = 0; i < 6; i++) Unit(id: 'u$i', title: '第 $i 话'),
              ],
            ),
          ),
        ),
        style: AppPlatformStyle.fluent,
      );
      await app.install(tester, [
        fakeManifestJson(comic, name: '漫画源', explore: true),
      ]);
      await app.pump(tester, size: size);
      return app;
    }

    testWidgets('宽屏：搜索、源应用、详情带侧栏，侧栏跳转离开当前页面栈', (tester) async {
      final app = await open(tester, _expanded);
      for (final location in [
        '/search',
        '/source/$comic',
        ComicRoutes.detail(comic, 'item-1'),
      ]) {
        unawaited(app.router.push(location));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('sidebar-search')), findsOneWidget);
        expect(_sidebar(SidebarItem.library), findsOneWidget);
      }
      // 在源应用里，侧栏选中当前源。
      app.router.go('/source/$comic');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<f.NavigationView>(find.byType(f.NavigationView))
            .pane!
            .selectedItem
            .key,
        const ValueKey('sidebar-source-$comic'),
      );
      await tester.tap(_sidebar(SidebarItem.library));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, '/library');
      expect(find.text('还没有收藏'), findsOneWidget);
      await app.dispose(tester);
    });

    testWidgets('宽屏 Command+K 在外壳之外的页面聚焦侧栏搜索框', (tester) async {
      final app = await open(tester, _expanded);
      unawaited(app.router.push('/source/$comic'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      final field = tester.widget<f.TextBox>(
        find.byKey(const ValueKey('sidebar-search')),
      );
      expect(field.focusNode!.hasFocus, isTrue);
      await app.dispose(tester);
    });

    for (final size in [_medium, _compact]) {
      testWidgets('宽度 ${size.width.toInt()}：这些页面使用窄窗格', (tester) async {
        final app = await open(tester, size);
        for (final location in [
          '/search',
          '/source/$comic',
          ComicRoutes.detail(comic, 'item-1'),
        ]) {
          unawaited(app.router.push(location));
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<f.NavigationView>(find.byType(f.NavigationView))
                .pane!
                .displayMode,
            size == _medium
                ? f.PaneDisplayMode.compact
                : f.PaneDisplayMode.minimal,
          );
          expect(find.byType(AppNavigationBar), findsNothing);
        }
        await app.dispose(tester);
      });
    }

    testWidgets('详情：操作位于章节上方，章节按窗口宽度重排', (tester) async {
      final app = await open(tester, const Size(1400, 900));
      unawaited(app.router.push(ComicRoutes.detail(comic, 'item-1')));
      await tester.pumpAndSettle();
      final info = find.byKey(const ValueKey('detail-fluent-actions'));
      expect(info, findsOneWidget);
      expect(
        tester.getBottomLeft(info).dy,
        lessThan(tester.getTopLeft(find.text('章节（6）')).dy),
      );
      expect(
        find.descendant(of: info, matching: find.text('开始阅读')),
        findsOneWidget,
      );
      // 章节多列：前两话在同一行。
      expect(
        tester.getTopLeft(find.text('第 0 话')).dy,
        tester.getTopLeft(find.text('第 1 话')).dy,
      );
      tester.view.physicalSize = const Size(740, 900);
      await tester.pumpAndSettle();
      expect(info, findsOneWidget);
      expect(find.text('第 0 话'), findsOneWidget);
      await app.dispose(tester);
    });
  });
}
