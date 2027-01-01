import 'dart:async';

import 'package:cupertino_native_better/utils/slice_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/app_route_page.dart';

/// 换页期间的叠加层（docs/design/ios.md §7）。
///
/// 系统控件在测试里不会创建，这里用只放一个 [PlatformViewLayer] 的替身，外面包上控件包的
/// [CNSliceBridge]，核对每一帧场景里空视图与细线的数量和次序。真正的画面只能在真机上看。
void main() {
  /// 替身的编号从这里开始，与空视图的编号（从 0 起）分开。
  const fake = 1000;
  const under = [fake, fake + 1];
  const pushed = [fake + 10, fake + 11, fake + 12, fake + 13, fake + 14];

  /// 创建出来的空视图，以及还没有回应的创建请求。
  late Set<int> created;
  late Set<int> disposed;
  late List<Completer<void>> pending;
  late bool hold;

  setUp(() {
    created = {};
    disposed = {};
    pending = [];
    hold = false;
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
          switch (call.method) {
            case 'create':
              final args = call.arguments as Map;
              expect(args['viewType'], 'CNSliceSentinel');
              if (hold) {
                final wait = Completer<void>();
                pending.add(wait);
                await wait.future;
              }
              created.add(args['id'] as int);
            case 'dispose':
              disposed.add(call.arguments as int);
          }
          return null;
        });
  });

  tearDown(() {
    CNSliceBridge.debugRoundedClipEngineOverride = null;
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform_views, null);
  });

  /// 按绘制次序列出场景里的原生视图，以及它后面有没有 Flutter 内容。
  ///
  /// 引擎（flow/view_slicer.cc）给「后面的内容碰到前面任一原生视图」的每个视图一个叠加层；
  /// 前面已有盖住全屏的空视图时，只要后面有内容就有一层。
  List<({int id, Rect rect, bool followed})> scene(WidgetTester tester) {
    final out = <({int id, Rect rect, bool followed})>[];
    void walk(Layer? first, Matrix4 transform) {
      for (var layer = first; layer != null; layer = layer.nextSibling) {
        final type = '${layer.runtimeType}';
        // 挪到整组内容之后的控件，在组的末尾列出。
        if (type == '_DeferLayer' && (layer as dynamic).deferred as bool) {
          continue;
        }
        if (layer is PictureLayer && out.isNotEmpty) {
          out.last = (id: out.last.id, rect: out.last.rect, followed: true);
        }
        if (layer is PlatformViewLayer) {
          // 补丁的图层每个视图都留一个，只有最先进场景的那个真正放空视图。
          final skipped =
              '${layer.runtimeType}' == '_LeadingSentinelLayer' &&
              !(layer as dynamic).placed;
          if (!skipped) {
            out.add((
              id: layer.viewId,
              rect: MatrixUtils.transformRect(transform, layer.rect),
              followed: false,
            ));
          }
        }
        if (layer is ContainerLayer && layer.firstChild != null) {
          final inner = transform.clone();
          layer.applyTransform(layer.firstChild, inner);
          walk(layer.firstChild, inner);
          if (type == '_GroupLayer') {
            final group = layer as dynamic;
            for (final moved in group.deferred as List<ContainerLayer>) {
              walk(
                moved.firstChild,
                inner.clone()..multiply((moved as dynamic).toGroup as Matrix4),
              );
            }
            if (group.exit case final PlatformViewLayer exit) {
              out.add((
                id: exit.viewId,
                rect: MatrixUtils.transformRect(inner, exit.rect),
                followed: false,
              ));
            }
          }
        }
      }
    }

    final dpr = tester.view.devicePixelRatio;
    final root = tester.binding.renderViews.first.debugLayer!;
    walk(
      root.firstChild,
      Matrix4.diagonal3Values(1 / dpr, 1 / dpr, 1)..multiply(
        root is TransformLayer ? root.transform! : Matrix4.identity(),
      ),
    );
    return out;
  }

  List<int> ids(WidgetTester tester) => [for (final v in scene(tester)) v.id];

  /// 场景里盖住全屏的空视图的位置。
  List<int> sentinels(WidgetTester tester) {
    final views = scene(tester);
    final screen =
        Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
    final at = [
      for (final (i, v) in views.indexed)
        if (v.id < fake) i,
    ];
    for (final i in at) {
      expect(views[i].rect.expandToInclude(screen), views[i].rect);
    }
    expect({for (final i in at) views[i].id}, hasLength(at.length));
    return at;
  }

  final line = paints
    ..rect(color: const Color(0x01000000), style: PaintingStyle.stroke);

  /// 画出细线的地方：[type] 为 `_SliceBridge`（控件后面）或 `_OverlayBridge`（整页后面）。
  int lines(String type) => find
      .byWidgetPredicate((w) => '${w.runtimeType}' == type)
      .evaluate()
      .where(
        (e) => (line as Matcher).matches(e.renderObject, <dynamic, dynamic>{}),
      )
      .length;

  Widget native(int id, {bool transparent = false}) => CNSliceBridge(
    transparent: transparent,
    child: SizedBox(width: 44, height: 44, child: _FakeNativeView(id)),
  );

  /// 旧页：上下各一个系统控件。
  Widget home() => Column(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [for (final id in under) native(id)],
  );

  /// 新页：像源应用页那样，控件分散在几处，只有两个控件后面还有 Flutter 内容。
  /// [late] 在最底下，绘制最早；显示它的时机由测试决定，挂载可以最晚。
  Widget page({ValueListenable<bool>? late, bool clip = false}) => Stack(
    children: [
      const Positioned.fill(child: ColoredBox(color: Color(0xFFFFFFFF))),
      if (late != null)
        Positioned(
          top: 300,
          child: ValueListenableBuilder(
            valueListenable: late,
            builder: (_, show, _) =>
                show ? native(pushed[4]) : const SizedBox(),
          ),
        ),
      Positioned(
        top: 0,
        child: clip
            ? ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: native(pushed[0]),
              )
            : native(pushed[0]),
      ),
      const Positioned(top: 10, left: 100, child: Text('标题')),
      Positioned(
        top: 60,
        child: RepaintBoundary(
          child: Row(children: [native(pushed[1]), native(pushed[2])]),
        ),
      ),
      Positioned(bottom: 0, child: native(pushed[3])),
      const Positioned(bottom: 100, child: Text('末尾')),
    ],
  );

  final navigator = GlobalKey<NavigatorState>();

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppPlatformStyleScope(
        style: AppPlatformStyle.cupertino,
        child: AppNativeControlsScope(
          enabled: true,
          child: MaterialApp(
            navigatorKey: navigator,
            theme: buildTheme(
              Brightness.light,
              style: AppPlatformStyle.cupertino,
            ).copyWith(platform: TargetPlatform.iOS),
            home: home(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void push(Widget page) => unawaited(
    navigator.currentState!.push(
      AppPageRoute<void>.imperative(builder: (_) => page),
    ),
  );

  Future<void> midway(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  /// 每页一个空视图：旧页的在整页内容后面，新页的在它的第一个控件前面；没有逐个控件的
  /// 细线，所以新页只有后面真有内容的控件才有叠加层。
  void expectMoving(
    WidgetTester tester, {
    List<int>? order,
    required int overlays,
  }) {
    final views = scene(tester);
    final expected = order ?? pushed.take(4).toList();
    expect(
      [for (final v in views) v.id < fake ? null : v.id],
      [...under, null, null, ...expected],
    );
    expect(sentinels(tester), [2, 3]);
    expect(lines('_SliceBridge'), 0);
    // 旧页整页内容后面的那条留着：它和新页的内容在同一层，不多占一层。
    expect(lines('_OverlayBridge'), 1);
    expect(views.skip(3).where((v) => v.followed), hasLength(overlays));
  }

  void expectStill(WidgetTester tester, List<int> order) {
    expect(ids(tester), order);
    expect(lines('_SliceBridge'), 0);
    expect(lines('_OverlayBridge'), 0);
  }

  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  for (final spares in [true, false]) {
    final engine = spares ? '有备用空视图（Flutter 3.47）' : '没有备用空视图';

    testWidgets('推入、右滑返回时每页一个空视图，静止时没有；$engine', (tester) async {
      CNSliceBridge.debugRoundedClipEngineOverride = spares;
      await pumpHome(tester);
      expectStill(tester, under);

      push(page());
      await midway(tester);
      expectMoving(tester, overlays: 2);
      await tester.pumpAndSettle();
      expectStill(tester, pushed.take(4).toList());

      // 手指从左缘拖动（与 BackNavigation 的手势调用的方法相同），一路都是这样。
      final route =
          ModalRoute.of(tester.element(find.text('标题')))!
              as AppPageRoute<dynamic>;
      expect(route.startEdgeBack(), isTrue);
      for (var i = 0; i < 5; i++) {
        route.updateEdgeBack(.12);
        await tester.pump(const Duration(milliseconds: 16));
        expectMoving(tester, overlays: 2);
      }
      route.endEdgeBack();
      await tester.pump(const Duration(milliseconds: 16));
      expectMoving(tester, overlays: 2);
      await tester.pumpAndSettle();
      expectStill(tester, under);

      await close(tester);
      expect(disposed, created, reason: '空视图都释放了');
    }, variant: ios);
  }

  testWidgets('备用的空视图在推入的第一帧就用上，不画细线', (tester) async {
    CNSliceBridge.debugRoundedClipEngineOverride = true;
    await pumpHome(tester);
    expect(created, isNotEmpty);
    hold = true;
    push(page());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expectMoving(tester, overlays: 2);
    for (final wait in pending) {
      wait.complete();
    }
    await tester.pumpAndSettle();
    await close(tester);
  }, variant: ios);

  testWidgets('空视图没有就绪时用细线兜底，就绪后换掉', (tester) async {
    CNSliceBridge.debugRoundedClipEngineOverride = false;
    hold = true;
    await pumpHome(tester);
    push(page());
    await midway(tester);
    expect(sentinels(tester), isEmpty);
    expect(lines('_SliceBridge'), 4);
    expect(lines('_OverlayBridge'), 5);

    hold = false;
    for (final wait in pending) {
      wait.complete();
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expectMoving(tester, overlays: 2);
    await tester.pumpAndSettle();
    await close(tester);
  }, variant: ios);

  testWidgets('「第一个」按绘制次序，不按挂载次序', (tester) async {
    CNSliceBridge.debugRoundedClipEngineOverride = true;
    await pumpHome(tester);
    final late = ValueNotifier(false);
    addTearDown(late.dispose);
    push(page(late: late));
    await midway(tester);
    expectMoving(tester, overlays: 2);

    // 换页途中在最底下多出一个控件：空视图移到它前面。
    late.value = true;
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    final order = [pushed[4], ...pushed.take(4)];
    expectMoving(tester, order: order, overlays: 2);
    await tester.pumpAndSettle();
    expectStill(tester, order);

    navigator.currentState!.pop();
    await midway(tester);
    expectMoving(tester, order: order, overlays: 2);

    // 它又没了：换到下一个前面。
    late.value = false;
    await tester.pump(const Duration(milliseconds: 16));
    expectMoving(tester, overlays: 2);
    await tester.pumpAndSettle();
    await close(tester);
  }, variant: ios);

  testWidgets('静止后才出现的控件，第一次返回时不用等空视图', (tester) async {
    CNSliceBridge.debugRoundedClipEngineOverride = false;
    await pumpHome(tester);
    final late = ValueNotifier(false);
    addTearDown(late.dispose);
    push(
      Stack(
        children: [
          ValueListenableBuilder(
            valueListenable: late,
            builder: (_, show, _) =>
                show ? native(pushed[0]) : const SizedBox(),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    late.value = true;
    await tester.pumpAndSettle();
    expectStill(tester, [pushed[0]]);

    hold = true;
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    // 控件后面只有换页的压暗层；它透明时引擎不会记下来，这里仍算一层。
    expectMoving(tester, order: [pushed[0]], overlays: 1);
    expect(pending, isEmpty);
    await tester.pumpAndSettle();
    await close(tester);
  }, variant: ios);

  testWidgets('圆角裁剪里的控件：裁剪后面仍放空视图', (tester) async {
    CNSliceBridge.debugRoundedClipEngineOverride = true;
    await pumpHome(tester);
    push(page(clip: true));
    await midway(tester);
    await tester.pump(const Duration(milliseconds: 16));
    // 旧页后面、第一个控件前面、圆角裁剪后面各一个。
    expect(sentinels(tester), [2, 3, 5]);
    expect(ids(tester)[4], pushed[0]);
    expect(lines('_SliceBridge'), 0);
    await tester.pumpAndSettle();
    expectStill(tester, pushed.take(4).toList());
    await close(tester);
    expect(disposed, created);
  }, variant: ios);

  /// 源管理那样的页：真实的分组列表，每行一个开关，行里的文字画在上一行的开关之后。
  const firstRow = fake + 100;
  Widget switches(int count) => AppNativeControlsScope(
    enabled: true,
    child: Stack(
      children: [
        Positioned.fill(
          child: CustomScrollView(
            slivers: [
              CupertinoSliverGroup(
                itemCount: count,
                itemBuilder: (_, i) => CupertinoGroupRow(
                  title: Text('第 $i 行'),
                  trailing: native(firstRow + i),
                ),
              ),
            ],
          ),
        ),
        Positioned(top: 0, child: native(pushed[0])),
        const Positioned(top: 10, left: 100, child: Text('标题')),
      ],
    ),
  );

  Map<int, Rect> controls(WidgetTester tester) => {
    for (final v in scene(tester))
      if (v.id >= firstRow) v.id: v.rect,
  };

  /// [after] 是画在换页的这一页后面的系统控件（标签栏）。
  void expectMerged(
    WidgetTester tester,
    int count, {
    List<int> after = const [],
  }) {
    final views = scene(tester);
    expect(
      [for (final v in views) v.id < fake ? null : v.id],
      [
        ...under,
        null, // 旧页后面
        null, // 第一个控件前面
        for (var i = 0; i < count; i++) firstRow + i,
        null, // 整组后面（首行、末行在圆角裁剪里）
        pushed[0],
        ...after,
      ],
    );
    expect(sentinels(tester), [2, 3, 4 + count]);
    expect(lines('_SliceBridge'), 0);
    // 开关之间没有内容：整组的文字和页面底色在同一层。
    expect([
      for (final v in views)
        if (v.followed) v.id,
    ], isNot(contains(greaterThanOrEqualTo(firstRow))));
  }

  for (final count in [3, 12]) {
    testWidgets('一页 $count 个开关：换页期间的空视图与叠加层不随开关数增加', (tester) async {
      CNSliceBridge.debugRoundedClipEngineOverride = true;
      await pumpHome(tester);
      push(switches(count));
      await midway(tester);
      await tester.pump(const Duration(milliseconds: 16));
      expectMerged(tester, count);
      await tester.pumpAndSettle();

      // 静止时照旧：开关在各自的行里，没有空视图。
      expectStill(tester, [
        for (var i = 0; i < count; i++) firstRow + i,
        pushed[0],
      ]);
      final still = controls(tester);

      final route =
          ModalRoute.of(tester.element(find.text('标题')))!
              as AppPageRoute<dynamic>;
      route.startEdgeBack();
      for (var i = 0; i < 4; i++) {
        route.updateEdgeBack(.15);
        await tester.pump(const Duration(milliseconds: 16));
        expectMerged(tester, count);
        // 每个开关都跟着自己的行走。
        final moved = controls(tester);
        for (final MapEntry(key: id, value: rect) in still.entries) {
          final to = moved[id]!;
          expect(to.left, closeTo(rect.left + 390 * .15 * (i + 1), .1));
          expect(to.top, closeTo(rect.top, .1));
          expect(to.size, within(distance: .1, from: rect.size));
        }
      }
      route.endEdgeBack();
      await tester.pumpAndSettle();
      expectStill(tester, under);
      await close(tester);
      expect(disposed, created);
    }, variant: ios);
  }

  for (final count in [2, 24]) {
    testWidgets('一页 $count 张封面：透明的长按视图不各占一个叠加层', (tester) async {
      CNSliceBridge.debugRoundedClipEngineOverride = true;
      await pumpHome(tester);
      push(
        Stack(
          children: [
            Positioned.fill(
              child: GridView.count(
                crossAxisCount: 4,
                children: [
                  for (var i = 0; i < count; i++)
                    // 圆角裁剪里的卡片也一样，不必在裁剪后面放空视图。
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Stack(
                        children: [
                          Text('封面 $i'),
                          Positioned.fill(
                            child: native(firstRow + i, transparent: true),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Positioned(top: 0, child: native(pushed[0])),
            const Positioned(top: 10, left: 100, child: Text('标题')),
          ],
        ),
      );
      await midway(tester);
      await tester.pump(const Duration(milliseconds: 16));
      final order = [pushed[0], for (var i = 0; i < count; i++) firstRow + i];
      // 看得见的控件仍在标题下面，透明的在整页之后；后面只剩换页的压暗层。
      expectMoving(tester, order: order, overlays: 2);
      await tester.pumpAndSettle();
      expectStill(tester, [...order.skip(1), order.first]);
      final still = controls(tester);

      navigator.currentState!.pop();
      await midway(tester);
      expectMoving(tester, order: order, overlays: 2);
      final left = tester.getTopLeft(find.byType(GridView)).dx;
      expect(left, greaterThan(0));
      for (final MapEntry(key: id, value: rect) in controls(tester).entries) {
        expect(rect.left, closeTo(still[id]!.left + left, .1));
        expect(rect.top, closeTo(still[id]!.top, .1));
      }
      await tester.pumpAndSettle();
      await close(tester);
    }, variant: ios);
  }

  testWidgets('标签内的导航器里换页（标签栏不动）也一样', (tester) async {
    CNSliceBridge.debugRoundedClipEngineOverride = true;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tab = GlobalKey<NavigatorState>();
    const bar = [fake + 50];
    await tester.pumpWidget(
      AppPlatformStyleScope(
        style: AppPlatformStyle.cupertino,
        child: MaterialApp(
          theme: buildTheme(
            Brightness.light,
            style: AppPlatformStyle.cupertino,
          ).copyWith(platform: TargetPlatform.iOS),
          home: Stack(
            children: [
              Navigator(
                key: tab,
                onGenerateRoute: (_) =>
                    AppPageRoute<void>.imperative(builder: (_) => home()),
              ),
              Positioned(bottom: 0, child: native(bar.single)),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectStill(tester, [...under, ...bar]);

    unawaited(
      tab.currentState!.push(
        AppPageRoute<void>.imperative(builder: (_) => switches(12)),
      ),
    );
    await midway(tester);
    await tester.pump(const Duration(milliseconds: 16));
    expectMerged(tester, 12, after: bar);
    await tester.pumpAndSettle();

    tab.currentState!.pop();
    await midway(tester);
    expectMerged(tester, 12, after: bar);
    await tester.pumpAndSettle();
    expectStill(tester, [...under, ...bar]);
    await close(tester);
  }, variant: ios);

  testWidgets('组里半透明的控件不挪动，仍按原来的次序', (tester) async {
    CNSliceBridge.debugRoundedClipEngineOverride = true;
    await pumpHome(tester);
    push(
      CNSliceGroup(
        child: Column(
          children: [
            Opacity(opacity: .5, child: native(pushed[0])),
            const Text('中间'),
            native(pushed[1]),
            const Text('末尾'),
          ],
        ),
      ),
    );
    await midway(tester);
    expectMoving(tester, order: [pushed[0], pushed[1]], overlays: 2);
    final views = scene(tester);
    expect(views.firstWhere((v) => v.id == pushed[0]).followed, isTrue);
    await tester.pumpAndSettle();
    await close(tester);
  }, variant: ios);

  testWidgets('透出下层页面的弹出层打开期间，自己只有一个空视图', (tester) async {
    CNSliceBridge.debugRoundedClipEngineOverride = true;
    await pumpHome(tester);
    unawaited(
      navigator.currentState!.push(
        PageRouteBuilder<void>(opaque: false, pageBuilder: (_, _, _) => page()),
      ),
    );
    await tester.pumpAndSettle();
    expectMoving(tester, overlays: 2);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expectStill(tester, under);
    await close(tester);
  }, variant: ios);
}

/// 代替系统控件：在场景里占一个原生视图的位置。
class _FakeNativeView extends LeafRenderObjectWidget {
  const _FakeNativeView(this.id);

  final int id;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFake(id);
}

class _RenderFake extends RenderBox {
  _RenderFake(this.id);

  final int id;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) =>
      context.addLayer(PlatformViewLayer(rect: offset & size, viewId: id));
}
