// iOS 的动效（docs/design/ios.md §7）。
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/shell.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/library/history_page.dart';
import 'package:tsumugi/features/library/library_page.dart';
import 'package:tsumugi/features/library/library_routes.dart';
import 'package:tsumugi/features/me/me_page.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/settings/appearance_page.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/cupertino_motion.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/app_route_page.dart';
import 'package:tsumugi/shared/widgets/content_switch_fade.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

const _width = 400.0;
final _old = find.byType(MePage);
final _new = find.byType(AppearancePage);
const _ios = TargetPlatformVariant({TargetPlatform.iOS});

Future<AppHarness> _open(WidgetTester tester, {double height = 800}) async {
  final app = AppHarness(
    FakeFactory(),
    style: AppPlatformStyle.cupertino,
    overrides: [repositoryUpdateSchedulerProvider.overrideWith((ref) {})],
  );
  app.router.go(MeRoutes.root);
  await app.pump(tester, size: Size(_width, height), app: const TsumugiApp());
  return app;
}

/// 框架在第一帧把新页放在屏外测量，第二帧才从时刻 0 开始。
Future<void> _start(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

Future<void> _push(WidgetTester tester, AppHarness app) async {
  unawaited(app.router.push(MeRoutes.appearance));
  await _start(tester);
}

double _left(WidgetTester tester, Finder page) => tester.getTopLeft(page).dx;

double _opacity(WidgetTester tester, Finder page) => tester
    .widgetList<FadeTransition>(
      find.ancestor(of: page, matching: find.byType(FadeTransition)),
    )
    .fold(1, (value, fade) => value * fade.opacity.value);

void main() {
  // 模拟器上逐帧量得的剩余位移：（毫秒，比例）。
  for (final (name, spring, frames) in [
    (
      'iOS 26.5 推入',
      CupertinoMotion.push,
      [(97, .379), (162, .133), (229, .043), (296, .013)],
    ),
    (
      'iOS 18.6 推入',
      CupertinoMotion.modal,
      [(68, .646), (135, .294), (201, .117), (268, .044)],
    ),
    ('iOS 26.5 全屏模态', CupertinoMotion.modal, [(93, .494), (161, .209)]),
  ]) {
    test('$name 与系统的逐帧位置一致', () {
      for (final (ms, left) in frames) {
        expect(1 - spring.simulation().x(ms / 1000), closeTo(left, .015));
        final t = ms * 1000 / spring.settle.inMicroseconds;
        expect(1 - spring.transform(t), closeTo(left, .015));
      }
    });
  }

  testWidgets('收藏 → 全部历史：在收藏标签内推入，不经过「我的」', (tester) async {
    final app = await _open(tester);
    app.router.go('/library');
    await tester.pumpAndSettle();
    LibraryRoutes.openHistory(tester.element(find.byType(LibraryPage)));
    await _start(tester);
    await tester.pump(const Duration(milliseconds: 100));
    // 转场中下面是收藏页，「我的」没有出现。
    expect(find.byType(LibraryPage), findsOneWidget);
    expect(find.byType(MePage), findsNothing);
    expect(
      _left(tester, find.byType(HistoryPage)),
      inExclusiveRange(0, _width),
    );
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, LibraryRoutes.history);
    app.router.pop();
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/library');
    await app.dispose(tester);
  }, variant: _ios);

  testWidgets('在根页再点当前标签：滚到顶部；在下级页：回到根页', (tester) async {
    final app = await _open(tester, height: 480);
    AppNavigationBar bar() =>
        tester.widget<AppNavigationBar>(find.byType(AppNavigationBar));
    double top() => tester.getTopLeft(find.text('历史')).dy;
    final start = top();
    await tester.drag(find.byType(MePage), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(top(), lessThan(start));
    bar().onDestinationSelected(2);
    await tester.pumpAndSettle();
    expect(top(), start);

    await _push(tester, app);
    await tester.pumpAndSettle();
    bar().onDestinationSelected(2);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, MeRoutes.root);
    await app.dispose(tester);
  }, variant: _ios);

  testWidgets('切换标签直接换内容，没有淡入', (tester) async {
    Future<void> show(int tab) => tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(
          Brightness.light,
          style: AppPlatformStyle.cupertino,
        ).copyWith(platform: TargetPlatform.iOS),
        home: ContentSwitchFade(selection: tab, child: Text('内容 $tab')),
      ),
    );
    await show(0);
    await show(1);
    await tester.pump();
    final fade = tester.widget<FadeTransition>(
      find.ancestor(
        of: find.text('内容 1'),
        matching: find.descendant(
          of: find.byType(ContentSwitchFade),
          matching: find.byType(FadeTransition),
        ),
      ),
    );
    expect(fade.opacity.value, 1);
  });

  testWidgets('推入时新页从右侧进入，旧页同步左移；返回相反', (tester) async {
    final app = await _open(tester);
    await _push(tester, app);
    expect(_left(tester, _new), closeTo(_width, .5));
    expect(_left(tester, _old), closeTo(0, .5));

    var last = _width;
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      final left = _left(tester, _new);
      expect(left, lessThan(last));
      expect(left, greaterThanOrEqualTo(0));
      expect(
        _left(tester, _old),
        closeTo(-CupertinoMotion.parallax * (_width - left), .5),
      );
      expect(_opacity(tester, _new), 1);
      last = left;
    }
    await tester.pumpAndSettle();
    expect(_left(tester, _new), 0);

    app.router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final left = _left(tester, _new);
    expect(left, inExclusiveRange(0, _width));
    expect(
      _left(tester, _old),
      closeTo(-CupertinoMotion.parallax * (_width - left), .5),
    );
    await tester.pumpAndSettle();
    expect(_left(tester, _old), 0);
    await app.dispose(tester);
  }, variant: _ios);

  testWidgets('推入途中返回，从当前位置折回，不跳动', (tester) async {
    final app = await _open(tester);
    await _push(tester, app);
    await tester.pump(const Duration(milliseconds: 150));
    final before = _left(tester, _new);
    app.router.pop();
    await tester.pump();
    expect(_left(tester, _new), closeTo(before, 1));
    // 弹簧接着原来的速度走，先继续左移一点再折回。
    await tester.pump(const Duration(milliseconds: 16));
    expect(_left(tester, _new), lessThan(before));
    await tester.pumpAndSettle();
    expect(_new, findsNothing);
    await app.dispose(tester);
  }, variant: _ios);

  testWidgets('左缘拖动后松手，从手指的位置接着走', (tester) async {
    final app = await _open(tester);
    await _push(tester, app);
    await tester.pumpAndSettle();
    for (final (distance, stays) in [(100.0, true), (300.0, false)]) {
      final gesture = await tester.startGesture(const Offset(1, 400));
      await gesture.moveBy(Offset(distance, 0));
      await tester.pump();
      expect(_left(tester, _new), closeTo(distance, .5));
      // 停住再松手，速度为 0，由位置决定。
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up(timeStamp: const Duration(milliseconds: 200));
      await tester.pump();
      expect(_left(tester, _new), closeTo(distance, 1));
      await tester.pump(const Duration(milliseconds: 80));
      expect(
        _left(tester, _new),
        stays ? lessThan(distance) : greaterThan(distance),
      );
      await tester.pumpAndSettle();
      expect(_new, stays ? findsOneWidget : findsNothing);
    }
    await app.dispose(tester);
  }, variant: _ios);

  testWidgets('盖住外壳的页：标签栏随旧页左移，手指拖回时跟手，松手后一起滑回', (tester) async {
    final app = await _open(tester);
    final bar = find.byType(AppNavigationBar);
    final rest = tester.getTopLeft(bar);
    void together() {
      expect(_left(tester, bar), closeTo(_left(tester, _old), .01));
      expect(tester.getTopLeft(bar).dy, rest.dy);
    }

    unawaited(app.router.push('/comic/com.example.a/1'));
    await _start(tester);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      together();
    }
    await tester.pumpAndSettle();
    expect(bar, findsNothing);

    final gesture = await tester.startGesture(const Offset(1, 400));
    for (final distance in [100.0, 200.0]) {
      await gesture.moveBy(const Offset(100, 0));
      await tester.pump();
      together();
      expect(
        _left(tester, bar),
        closeTo(-CupertinoMotion.parallax * (_width - distance), .5),
      );
    }
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up(timeStamp: const Duration(milliseconds: 200));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      together();
    }
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(bar), rest);
    await app.dispose(tester);
  }, variant: _ios);

  testWidgets('全屏模态从底部升起，下面的页面不动', (tester) async {
    final app = await _open(tester);
    final navigator = Navigator.of(tester.element(_old), rootNavigator: true);
    final modal = find.byKey(const Key('modal'));
    unawaited(
      navigator.push<void>(
        AppPageRoute<void>.imperative(
          fullscreenDialog: true,
          builder: (_) => const SizedBox.expand(key: Key('modal')),
        ),
      ),
    );
    await _start(tester);
    expect(tester.getTopLeft(modal), const Offset(0, 800));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(modal).dy, inExclusiveRange(0, 800));
    expect(tester.getTopLeft(find.byType(AppShell)), Offset.zero);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(modal), Offset.zero);
    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(modal).dy, inExclusiveRange(0, 800));
    await tester.pumpAndSettle();
    await app.dispose(tester);
  }, variant: _ios);

  testWidgets('减弱动态效果时淡入淡出，手势仍跟手', (tester) async {
    final app = await _open(tester);
    // iOS 只报 reduceMotion；使用中途打开也要立即生效。
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(reduceMotion: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    await _push(tester, app);
    expect(_opacity(tester, _new), 0);
    await tester.pump(CupertinoMotion.fade ~/ 2);
    expect(_opacity(tester, _new), closeTo(.5, .05));
    expect(_left(tester, _new), 0);
    expect(_left(tester, _old), 0);
    await tester.pumpAndSettle();
    expect(_opacity(tester, _new), 1);

    final gesture = await tester.startGesture(const Offset(1, 400));
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(_left(tester, _new), closeTo(100, .5));
    expect(_opacity(tester, _new), 1);
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(_left(tester, _new), 0);
    await app.dispose(tester);
  }, variant: _ios);

  testWidgets('iPad 从侧边栏换项时直接换内容，推入下级页仍有转场', (tester) async {
    final app = await _open(tester);
    tester.view.physicalSize =
        const Size(1194, 834) * tester.view.devicePixelRatio;
    await tester.pumpAndSettle();
    for (final (item, page) in [('历史', HistoryPage), ('设置', MePage)]) {
      await tester.tap(find.text(item).first);
      await _start(tester);
      expect(find.byType(page), findsOneWidget);
      expect(_left(tester, find.byType(page)), 0);
    }
    expect(find.byType(HistoryPage), findsNothing);
    await _push(tester, app);
    expect(_left(tester, _new), 1194);
    await tester.pumpAndSettle();
    await app.dispose(tester);
  }, variant: _ios);
}
