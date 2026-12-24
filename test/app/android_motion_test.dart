// 安卓的页面转场（docs/design/android.md §7），按帧核对。
import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/shared/widgets/app_route_page.dart';
import 'package:tsumugi/shared/widgets/material_page_motion.dart';

import 'android_test_host.dart';

/// 从 [finder] 往上累乘的不透明度。
double _opacity(WidgetTester tester, Finder finder) {
  RenderObject? node = tester.renderObject(finder);
  var opacity = 1.0;
  while (node != null) {
    if (node is RenderOpacity) opacity *= node.opacity;
    if (node is RenderAnimatedOpacity) opacity *= node.opacity.value;
    node = node.parent;
  }
  return opacity;
}

double _t(double ms) => MaterialPageMotion.curve.transform(ms / 450);
double _fadeOut(double ms) => (1 - _t(ms) / 0.35).clamp(0, 1).toDouble();
double _fadeIn(double ms) => ((_t(ms) - 0.35) / 0.65).clamp(0, 1).toDouble();

Widget _page(String name, Color color) => ColoredBox(
  color: color,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox.square(key: ValueKey(name), dimension: 100),
  ),
);

void main() {
  final first = find.byKey(const ValueKey('first'), skipOffstage: false);
  final second = find.byKey(const ValueKey('second'));
  final close = moreOrLessEquals;

  Future<NavigatorState> pump(
    WidgetTester tester, {
    bool reduceMotion = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('app'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: androidTheme(Brightness.light),
          navigatorKey: key,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduceMotion),
            child: child!,
          ),
          onGenerateInitialRoutes: (_) => [
            AppPageRoute<void>.imperative(
              builder: (_) => _page('first', Colors.orange),
            ),
          ],
          onGenerateRoute: (_) => null,
        ),
      ),
    );
    return key.currentState!;
  }

  void push(NavigatorState navigator) => unawaited(
    navigator.push(
      AppPageRoute<void>.imperative(
        builder: (_) => _page('second', Colors.teal),
      ),
    ),
  );

  testWidgets('进入下级页：旧页左移淡出，之后新页从右侧 30 处淡入；返回时相反', (tester) async {
    final navigator = await pump(tester);
    push(navigator);
    await tester.pump();
    var ms = 0.0;
    for (final step in [0, 50, 40, 30, 80, 100]) {
      await tester.pump(Duration(milliseconds: step));
      ms += step;
      expect(_opacity(tester, first), close(_fadeOut(ms), epsilon: 0.01));
      expect(_opacity(tester, second), close(_fadeIn(ms), epsilon: 0.01));
      expect(tester.getTopLeft(first).dx, close(-30 * _t(ms), epsilon: 0.1));
      expect(
        tester.getTopLeft(second).dx,
        close(30 * (1 - _t(ms)), epsilon: 0.1),
      );
      await shot(
        tester,
        find.byKey(const ValueKey('app')),
        'push-${ms.toInt()}',
      );
    }
    await tester.pumpAndSettle();
    expect(_opacity(tester, second), 1);
    expect(tester.getTopLeft(second), Offset.zero);

    navigator.pop();
    await tester.pump();
    for (final at in [50, 120, 300]) {
      await tester.pump(
        Duration(
          milliseconds:
              at -
              (at == 50
                  ? 0
                  : at == 120
                  ? 50
                  : 120),
        ),
      );
      expect(
        _opacity(tester, second),
        close(_fadeOut(at * 1.0), epsilon: 0.01),
      );
      expect(_opacity(tester, first), close(_fadeIn(at * 1.0), epsilon: 0.01));
      expect(
        tester.getTopLeft(first).dx,
        close(-30 * (1 - _t(at * 1.0)), epsilon: 0.1),
      );
    }
    await tester.pumpAndSettle();
    expect(second, findsNothing);
    expect(tester.getTopLeft(first), Offset.zero);
  });

  testWidgets('进入到一半就返回：沿原路退回，不跳变', (tester) async {
    final navigator = await pump(tester);
    push(navigator);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final before = (_opacity(tester, second), tester.getTopLeft(second).dx);
    navigator.pop();
    await tester.pump();
    expect(_opacity(tester, second), close(before.$1, epsilon: 0.01));
    expect(tester.getTopLeft(second).dx, close(before.$2, epsilon: 0.1));
    await tester.pumpAndSettle();
    expect(second, findsNothing);
  });

  testWidgets('减弱动态效果时直接换页', (tester) async {
    final navigator = await pump(tester, reduceMotion: true);
    push(navigator);
    await tester.pump();
    await tester.pump();
    expect(_opacity(tester, second), 1);
    expect(tester.getTopLeft(second), Offset.zero);
    expect(tester.hasRunningAnimations, isFalse);
  });

  Future<void> gesture(WidgetTester tester, String method, [Object? args]) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/backgesture',
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
        (_) {},
      );
  Map<String, Object> event(double progress) => {
    'touchOffset': [5.0, 300.0],
    'progress': progress,
    'swipeEdge': 0,
  };

  for (final commit in [true, false]) {
    testWidgets('预测性返回：${commit ? '松手后完成返回' : '取消后回弹'}', (tester) async {
      final navigator = await pump(tester);
      push(navigator);
      await tester.pumpAndSettle();

      // 手势刚开始时进度为 0，之后才变化。
      await gesture(tester, 'startBackGesture', event(0));
      await tester.pump();
      expect(tester.getSize(second), const Size.square(100));
      await gesture(tester, 'updateBackGestureProgress', event(0.5));
      await tester.pump();
      double scale() => tester.getRect(second).width / 100;
      expect(scale(), close(0.95, epsilon: 0.001));
      expect(_opacity(tester, second), 1);
      // 下面露出的旧页完整显示，不套用共享轴。
      expect(_opacity(tester, first), 1);
      expect(tester.getTopLeft(first), Offset.zero);
      await shot(tester, find.byKey(const ValueKey('app')), 'gesture-$commit');

      await gesture(tester, commit ? 'commitBackGesture' : 'cancelBackGesture');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(_opacity(tester, first), 1);
      await tester.pumpAndSettle();
      if (commit) {
        expect(second, findsNothing);
        expect(tester.getTopLeft(first), Offset.zero);
        expect(_opacity(tester, first), 1);
      } else {
        expect(tester.getRect(second), const Rect.fromLTWH(0, 0, 100, 100));
        expect(_opacity(tester, second), 1);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('顶层页切换：旧页先淡出，新页淡入并从 0.92 放大；连续切换不跳变', (tester) async {
    Future<void> show(int index) => tester.pumpWidget(
      androidHost(
        SizedBox(
          width: 400,
          height: 600,
          child: MaterialBranchTransition(
            index: index,
            branches: [
              _page('first', Colors.orange),
              _page('second', Colors.teal),
              _page('third', Colors.pink),
            ],
          ),
        ),
      ),
    );
    double scale() => tester.getRect(second).width / 100;

    await show(0);
    await show(1);
    await tester.pump(const Duration(milliseconds: 50));
    expect(_opacity(tester, first), close(_fadeOut(50), epsilon: 0.01));
    expect(_opacity(tester, second), 0);
    await tester.pump(const Duration(milliseconds: 150));
    expect(first.hitTestable(), findsNothing);
    final faded = _opacity(tester, second);
    expect(faded, close(_fadeIn(200), epsilon: 0.01));
    expect(scale(), close(0.92 + 0.08 * _t(200), epsilon: 0.001));

    // 没淡完就切到第三页：第二页从当时的不透明度接着淡出。
    await show(2);
    expect(_opacity(tester, second), close(faded, epsilon: 0.01));
    await tester.pumpAndSettle();
    expect(_opacity(tester, find.byKey(const ValueKey('third'))), 1);
    expect(second, findsNothing);
  });
}
