// 安卓的进度、加载、下拉刷新、分组、信息卡片、弹出层与状态页
// （docs/design/android.md §4.5–4.7、§7）的尺寸、颜色角色与逐帧动画。
import 'dart:async';

import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/widgets/empty_state.dart';

import 'android_test_host.dart';

void main() {
  void noop() {}

  Finder paintOf(Type type) => find
      .descendant(of: find.byType(type), matching: find.byType(CustomPaint))
      .last;

  for (final brightness in Brightness.values) {
    testWidgets('反馈与分组（${brightness.name}）尺寸与颜色照画板', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        androidHost(
          SingleChildScrollView(
            child: RepaintBoundary(
              key: key,
              child: Builder(
                builder: (context) => ColoredBox(
                  color: Theme.of(context).colorScheme.surface,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 16,
                      children: [
                        const AppProgressBar(value: 0.4, minHeight: 6),
                        const AppProgressBar(),
                        const Row(
                          children: [
                            AppProgressRing(),
                            SizedBox.square(
                              dimension: 20,
                              child: AppProgressRing(strokeWidth: 2),
                            ),
                          ],
                        ),
                        AppSettingsGroup(
                          title: '设置',
                          children: [
                            AppListTile(
                              leading: const Icon(Icons.palette_outlined),
                              title: const Text('外观'),
                              subtitle: const Text('主题与颜色'),
                              onTap: noop,
                            ),
                            AppSwitchTile(
                              title: const Text('自动同步'),
                              subtitle: const Text('启动、回到前台时同步'),
                              value: true,
                              onChanged: (_) {},
                            ),
                            AppListTile(
                              title: const Text('关于 Tsumugi'),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: noop,
                            ),
                          ],
                        ),
                        AppInfoCard(
                          icon: Icons.info_outline,
                          title: '有更新',
                          message: '2 个源可更新。',
                          actions: [
                            AppButton(
                              onPressed: noop,
                              child: const Text('全部更新'),
                            ),
                          ],
                        ),
                        const AppInfoCard(
                          icon: Icons.error_outline_rounded,
                          title: '同步失败',
                          message: '连接超时（example.com）。',
                          error: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          brightness: brightness,
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();
      await shot(tester, find.byKey(key), 'surfaces_${brightness.name}');

      final scheme = schemeOf(tester);
      // 进度条高度由规范定，不受 minHeight 影响。
      expect(tester.getSize(find.byType(AppProgressBar).first).height, 4);
      expect(tester.renderObject(paintOf(AppProgressBar).first), isNotNull);
      expect(
        tester.getSize(find.byType(AppProgressRing).first),
        const Size(48, 48),
      );
      expect(
        tester.getSize(find.byType(AppProgressRing).last),
        const Size(20, 20),
      );

      Material row(String label) => tester.widget(
        find
            .ancestor(of: find.text(label), matching: find.byType(Material))
            .first,
      );
      Rect rowRect(String label) => tester.getRect(
        find
            .ancestor(of: find.text(label), matching: find.byType(Material))
            .first,
      );
      RoundedRectangleBorder shape(double top, double bottom) =>
          RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(top),
              bottom: Radius.circular(bottom),
            ),
          );
      expect(row('外观').shape, shape(20, 4));
      expect(row('自动同步').shape, shape(4, 4));
      expect(row('关于 Tsumugi').shape, shape(4, 20));
      expect(row('外观').color, scheme.surfaceContainer);
      expect(rowRect('自动同步').top - rowRect('外观').bottom, 2);
      expect(tester.getTopLeft(find.text('外观')).dx, 16 + 16 + 24 + 16);
    });
  }

  testWidgets('确定进度：两段间隙 4、末端停止点 4', (tester) async {
    await tester.pumpWidget(
      androidHost(
        const SizedBox(width: 204, child: AppProgressBar(value: 0.5)),
      ),
    );
    final scheme = schemeOf(tester);
    RRect segment(double left, double width) => RRect.fromRectAndRadius(
      Rect.fromLTWH(left, 0, width, 4),
      const Radius.circular(2),
    );
    expect(
      tester.renderObject(paintOf(AppProgressBar)),
      paints
        ..rrect(rrect: segment(106, 98), color: scheme.secondaryContainer)
        ..circle(x: 202, y: 2, radius: 2, color: scheme.primary)
        ..rrect(rrect: segment(0, 102), color: scheme.primary),
    );
    expect(tester.getSemantics(paintOf(AppProgressBar)).value, '50');
  });

  testWidgets('不确定进度与加载指示器只读作加载中，不读百分比', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      androidHost(
        const SizedBox(
          width: 200,
          child: Column(children: [AppProgressRing(), AppProgressBar()]),
        ),
      ),
    );
    for (final type in [AppProgressRing, AppProgressBar]) {
      final node = tester.getSemantics(find.byType(type));
      expect(node.role, SemanticsRole.loadingSpinner, reason: '$type');
      expect(node.value, isEmpty, reason: '$type');
      expect(node.hint, isEmpty, reason: '$type');
      expect(node.childrenCount, 0, reason: '$type');
    }
    handle.dispose();
  });

  testWidgets('不确定进度占满宽度，可以放进按内容取宽的容器', (tester) async {
    await tester.pumpWidget(
      androidHost(
        const IntrinsicWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [SizedBox(width: 120), AppProgressBar()],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(AppProgressBar)), const Size(120, 10));
  });

  testWidgets('不确定进度与加载指示器逐帧变化，关闭动画时静止', (tester) async {
    final key = GlobalKey();
    Widget page({required bool reduce}) => androidHost(
      RepaintBoundary(
        key: key,
        child: const SizedBox(
          width: 200,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [AppProgressRing(), AppProgressBar()],
          ),
        ),
      ),
      reduceMotion: reduce,
    );
    await tester.pumpWidget(page(reduce: false));
    var last = 0;
    for (final ms in [0, 100, 325, 650, 750, 1000, 1300, 1700]) {
      if (ms > last) await tester.pump(Duration(milliseconds: ms - last));
      last = ms;
      await shot(tester, find.byKey(key), 'loading_${'$ms'.padLeft(4, '0')}');
    }
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(page(reduce: true));
    // 仍在播放动画时这里会超时。
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  group('下拉刷新', () {
    Future<Completer<void>> pump(WidgetTester tester, GlobalKey key) async {
      final done = Completer<void>();
      await tester.pumpWidget(
        androidHost(
          RepaintBoundary(
            key: key,
            child: AppRefreshIndicator(
              onRefresh: () => done.future,
              child: ListView(
                children: [
                  for (var i = 0; i < 30; i++)
                    SizedBox(height: 48, child: Text('第 $i 行')),
                ],
              ),
            ),
          ),
        ),
      );
      return done;
    }

    Finder container(WidgetTester tester) => find.byWidgetPredicate(
      (widget) => widget is Material && widget.shape is CircleBorder,
    );

    testWidgets('跟手出现，停在距顶 12，完成后收起', (tester) async {
      final key = GlobalKey();
      final done = await pump(tester, key);
      expect(container(tester), findsNothing);

      final gesture = await tester.startGesture(const Offset(200, 100));
      await gesture.moveBy(const Offset(0, 20));
      var last = -48.0;
      for (var i = 0; i < 4; i++) {
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump();
        final top = tester.getTopLeft(container(tester)).dy;
        expect(top, greaterThan(last));
        last = top;
        await shot(tester, find.byKey(key), 'refresh_drag_$i');
      }
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getRect(container(tester)).top, closeTo(12, 0.1));
      expect(tester.getSize(container(tester)), const Size(48, 48));
      expect(
        tester.widget<Material>(container(tester)).color,
        schemeOf(tester).primaryContainer,
      );
      await shot(tester, find.byKey(key), 'refresh_loading');

      done.complete();
      await tester.pumpAndSettle();
      expect(container(tester), findsNothing);
    });

    testWidgets('没拉到触发距离就松手，不刷新并收起', (tester) async {
      final key = GlobalKey();
      final done = await pump(tester, key);
      final gesture = await tester.startGesture(const Offset(200, 100));
      await gesture.moveBy(const Offset(0, 20));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(container(tester), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(container(tester), findsNothing);
      expect(done.isCompleted, isFalse);
    });
  });

  group('底部面板', () {
    Future<BuildContext> pump(
      WidgetTester tester, {
      bool reduceMotion = false,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('shot'),
          child: androidHost(const Text('页面'), reduceMotion: reduceMotion),
        ),
      );
      return tester.element(find.text('页面'));
    }

    Future<String?> open(BuildContext context) => showAppActionSheet<String>(
      context: context,
      title: const Text('青石巷的钟表匠'),
      subtitle: const Text('漫画样例 · 读到第 3 话'),
      leading: const SizedBox(
        width: 40,
        height: 54,
        child: ColoredBox(color: Color(0xFF3E6B5A)),
      ),
      actions: [
        AppDialogAction(
          label: '详情',
          icon: Icons.info_outline,
          onPressed: () => 'detail',
        ),
        AppDialogAction(
          label: '取消收藏',
          icon: Icons.bookmark_rounded,
          isDestructive: true,
          onPressed: () => 'remove',
        ),
      ],
    );

    double scrim(WidgetTester tester) => tester
        .widget<FadeTransition>(
          find.ancestor(
            of: find.byType(AnimatedModalBarrier),
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;

    testWidgets('头部、行高与危险项颜色照画板，没有「取消」行', (tester) async {
      final result = open(await pump(tester));
      await tester.pumpAndSettle();
      await shot(tester, find.byKey(const ValueKey('shot')), 'sheet');
      final sheet = tester.getRect(find.byType(BottomSheet));
      expect(sheet.bottom, 844);
      // 拖动条 44 + 头部 54 + 16 + 分隔线 1 + 8 + 两行 112 + 底部 24。
      expect(sheet.height, 44 + 54 + 16 + 1 + 8 + 112 + 24);
      expect(tester.getTopLeft(find.text('详情')).dx, 24 + 24 + 16);
      final error = schemeOf(tester).error;
      expect(tester.widget<Text>(find.text('取消收藏')).style!.color, error);
      expect(find.text('取消'), findsNothing);
      await tester.tap(find.text('详情'));
      await tester.pumpAndSettle();
      expect(await result, 'detail');
    });

    testWidgets('进入 Default Spatial、退出 Fast Effects、遮罩 Default Effects', (
      tester,
    ) async {
      final context = await pump(tester);
      unawaited(open(context));
      await tester.pump();
      await tester.pump();
      const height = 259.0;
      double shown() =>
          (844 - tester.getTopLeft(find.byType(BottomSheet)).dy) / height;
      var last = 0;
      for (final ms in [0, 50, 100, 200, 300]) {
        if (ms > last) await tester.pump(Duration(milliseconds: ms - last));
        last = ms;
        expect(
          shown(),
          closeTo(
            springAt(
              Springs.expressiveDefaultSpatial,
              0,
              1,
              ms,
            ).clamp(0.0, 1.0),
            0.01,
          ),
          reason: '进入 $ms ms',
        );
        expect(
          scrim(tester),
          closeTo(springAt(Springs.expressiveDefaultEffects, 0, 1, ms), 0.01),
          reason: '遮罩 $ms ms',
        );
        await shot(
          tester,
          find.byKey(const ValueKey('shot')),
          'sheet_in_${'$ms'.padLeft(3, '0')}',
        );
      }
      await tester.pumpAndSettle();
      expect(shown(), closeTo(1, 0.001));

      Navigator.of(context).pop();
      await tester.pump();
      last = 0;
      for (final ms in [0, 25, 50, 100]) {
        if (ms > last) await tester.pump(Duration(milliseconds: ms - last));
        last = ms;
        expect(
          shown(),
          closeTo(springAt(Springs.expressiveFastEffects, 1, 0, ms), 0.01),
          reason: '退出 $ms ms',
        );
        await shot(
          tester,
          find.byKey(const ValueKey('shot')),
          'sheet_out_${'$ms'.padLeft(3, '0')}',
        );
      }
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('可以下滑关闭，也可以点遮罩关闭', (tester) async {
      final context = await pump(tester);
      unawaited(open(context));
      await tester.pumpAndSettle();
      await tester.fling(find.text('青石巷的钟表匠'), const Offset(0, 200), 1500);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);

      unawaited(open(context));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(200, 100));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('关闭动画时直接出现与消失', (tester) async {
      final context = await pump(tester, reduceMotion: true);
      unawaited(open(tester.element(find.text('页面'))));
      await tester.pump();
      await tester.pump();
      expect(tester.getRect(find.byType(BottomSheet)).bottom, 844);
      expect(scrim(tester), 1);
      Navigator.of(context).pop();
      await tester.pump();
      await tester.pump();
      expect(find.byType(BottomSheet), findsNothing);
    });
  });

  testWidgets('确认对话框：图标用 secondary，危险按钮用 error', (tester) async {
    await tester.pumpWidget(androidHost(const Text('页面')));
    unawaited(
      showAppDialog<bool>(
        context: tester.element(find.text('页面')),
        icon: Icons.delete_outline,
        title: const Text('清除全部历史？'),
        content: const Text('此操作无法撤销。'),
        actions: [
          AppDialogAction(label: '取消', onPressed: () => false),
          AppDialogAction(
            label: '清除',
            isDestructive: true,
            onPressed: () => true,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final scheme = schemeOf(tester);
    final icon = find.byIcon(Icons.delete_outline);
    expect(tester.widget<Icon>(icon).size, 24);
    expect(IconTheme.of(tester.element(icon)).color, scheme.secondary);
    expect(
      tester.getCenter(find.text('清除全部历史？')).dx,
      closeTo(tester.getCenter(find.byType(AlertDialog)).dx, 0.5),
    );
    Color color(String label) =>
        DefaultTextStyle.of(tester.element(find.text(label))).style.color!;
    expect(color('清除'), scheme.error);
    expect(color('取消'), scheme.primary);
  });

  testWidgets('空状态从距顶 160 处开始，高度不够时居中且不溢出', (tester) async {
    Future<void> pump(double height) => tester.pumpWidget(
      androidHost(
        SizedBox(
          width: 390,
          height: height,
          child: EmptyState(
            icon: Icons.bookmark_outline,
            message: '还没有收藏',
            description: '先导入一个源，再从源里收藏作品。',
            action: AppButton(onPressed: noop, child: const Text('导入源')),
          ),
        ),
      ),
    );
    final icon = find.ancestor(
      of: find.byIcon(Icons.bookmark_outline),
      matching: find.byType(Container),
    );
    await pump(560);
    final area = find.byType(EmptyState);
    expect(tester.getSize(icon), const Size(72, 72));
    expect(tester.getTopLeft(icon).dy - tester.getTopLeft(area).dy, 160);
    await pump(300);
    final content = tester.getRect(find.byType(SingleChildScrollView));
    expect(content.center.dy, closeTo(tester.getCenter(area).dy, 0.5));
    await pump(120);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空状态把首个换行之后的文字当说明', (tester) async {
    await tester.pumpWidget(
      androidHost(
        const EmptyState(icon: Icons.inbox_outlined, message: '没有内容\n先导入一个源'),
      ),
    );
    expect(tester.widget<Text>(find.text('没有内容')).style?.fontSize, 22);
    expect(tester.widget<Text>(find.text('先导入一个源')).style?.fontSize, 14);
  });

  testWidgets('操作很多的面板停在状态栏之下', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(800, 360)
      ..padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
    late BuildContext page;
    await tester.pumpWidget(
      MaterialApp(
        theme: androidTheme(Brightness.light),
        home: Builder(
          builder: (context) {
            page = context;
            return const Scaffold();
          },
        ),
      ),
    );
    unawaited(
      showAppActionSheet<void>(
        context: page,
        title: const Text('标题'),
        actions: [
          for (var i = 0; i < 8; i++)
            AppDialogAction(label: '操作 $i', onPressed: () {}),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(BottomSheet)).dy, 24);
    expect(tester.takeException(), isNull);
  });

  testWidgets('键盘聚焦时列表行画 secondary 焦点环', (tester) async {
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    await tester.pumpWidget(
      androidHost(
        AppSwitchTile(
          title: const Text('自动同步'),
          value: true,
          onChanged: (_) {},
        ),
      ),
    );
    Color ring() {
      final box = tester.widget<DecoratedBox>(
        find
            .ancestor(
              of: find.byType(ListTile),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final side =
          ((box.decoration as ShapeDecoration).shape as OutlinedBorder).side;
      return side.style == BorderStyle.none ? Colors.transparent : side.color;
    }

    expect(ring(), Colors.transparent);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(ring(), schemeOf(tester).secondary);
  });

  testWidgets('深色信息卡片里的描边按钮看得见描边', (tester) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        androidHost(
          AppInfoCard(
            icon: Icons.info_outline,
            actions: [
              AppButton(
                variant: AppButtonVariant.outlined,
                onPressed: () {},
                child: const Text('重试'),
              ),
            ],
          ),
          brightness: brightness,
        ),
      );
      await tester.pumpAndSettle();
      final scheme = schemeOf(tester);
      final shape =
          tester
                  .widget<Material>(
                    find
                        .ancestor(
                          of: find.text('重试'),
                          matching: find.byType(Material),
                        )
                        .first,
                  )
                  .shape!
              as OutlinedBorder;
      expect(
        shape.side.color,
        brightness == Brightness.dark ? scheme.outline : scheme.outlineVariant,
      );
    }
  });
}
