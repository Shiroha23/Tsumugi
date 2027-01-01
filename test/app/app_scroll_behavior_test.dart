import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app_scroll_behavior.dart';
import 'package:tsumugi/app/theme.dart';

void main() {
  testWidgets('Fluent 滚动条静止隐藏，滚动或靠近时显示并淡出', (tester) async {
    await tester.pumpWidget(
      f.FluentApp(
        home: ListView.builder(
          itemCount: 100,
          itemExtent: 40,
          itemBuilder: (_, i) => Text('项目 $i'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scrollbar = find.byType(f.Scrollbar);
    final paint = find.descendant(
      of: scrollbar,
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.foregroundPainter is ScrollbarPainter,
      ),
    );
    final painter =
        tester.widget<CustomPaint>(paint).foregroundPainter!
            as ScrollbarPainter;
    double opacity() => painter.fadeoutOpacityAnimation.value;
    final rect = tester.getRect(scrollbar);
    expect(opacity(), 0);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: rect.center);
    await mouse.moveTo(Offset(rect.right - 1, rect.top + 20));
    await tester.pumpAndSettle();
    expect(opacity(), 1);
    await mouse.moveTo(rect.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1900));
    expect(opacity(), 1);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(opacity(), 0);

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: rect.center,
        scrollDelta: const Offset(0, 120),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(opacity(), 1);
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pumpAndSettle();
    expect(opacity(), 0);
    await mouse.removePointer();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Fluent 滚动条：0.4 s 后展开、0.5 s 后收起，箭头每次滚 16', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      f.FluentApp(
        theme: buildFluentTheme(Brightness.light, null, false),
        home: ListView.builder(
          controller: controller,
          itemCount: 100,
          itemExtent: 40,
          itemBuilder: (_, i) => Text('项目 $i'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scrollbar = find.byType(f.Scrollbar);
    final painter =
        tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: scrollbar,
                    matching: find.byWidgetPredicate(
                      (w) =>
                          w is CustomPaint &&
                          w.foregroundPainter is ScrollbarPainter,
                    ),
                  ),
                )
                .foregroundPainter!
            as ScrollbarPainter;
    final up = find.byIcon(f.WindowsIcons.caret_up_solid8);
    final down = find.byIcon(f.WindowsIcons.caret_down_solid8);
    final rect = tester.getRect(scrollbar);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: rect.center);
    await mouse.moveTo(Offset(rect.right - 11, rect.center.dy));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 390));
    expect(painter.thickness, 2);
    expect(down, findsNothing);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 42));
    expect(painter.trackColor.a, closeTo(.5, .02));
    expect(painter.thickness, inExclusiveRange(2, 6));
    await tester.pump(const Duration(milliseconds: 41));
    expect(painter.trackColor.a, closeTo(1, .01));
    await tester.pump(const Duration(milliseconds: 90));
    expect(painter.thickness, 6);
    expect(tester.getCenter(up), Offset(rect.right - 6, rect.top + 8));
    expect(tester.getCenter(down), Offset(rect.right - 6, rect.bottom - 8));

    await mouse.moveTo(Offset(rect.right - 6, rect.bottom - 6));
    await mouse.down(Offset(rect.right - 6, rect.bottom - 6));
    await tester.pump();
    expect(controller.offset, 16);
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.offset, 16);
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.offset, 48);
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.offset, 48);

    await mouse.moveTo(rect.center);
    await tester.pump(const Duration(milliseconds: 490));
    expect(painter.thickness, 6);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 170));
    await tester.pump();
    expect(painter.thickness, 2);
    expect(down, findsNothing);
    await mouse.removePointer();
    await tester.pumpAndSettle(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  for (final platform in [
    TargetPlatform.iOS,
    TargetPlatform.android,
    TargetPlatform.windows,
  ]) {
    testWidgets('${platform.name} uses platform overscroll', (tester) async {
      const child = SizedBox();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          scrollBehavior: const AppScrollBehavior(),
          home: child,
        ),
      );

      final context = tester.element(find.byWidget(child));
      final behavior = ScrollConfiguration.of(context);
      expect(behavior.getPlatform(context), platform);
      expect(
        behavior.getScrollPhysics(context),
        platform == TargetPlatform.iOS
            ? isA<BouncingScrollPhysics>()
            : isA<ClampingScrollPhysics>(),
      );
      expect(
        behavior.buildOverscrollIndicator(
          context,
          child,
          const ScrollableDetails(direction: AxisDirection.down),
        ),
        platform == TargetPlatform.android
            ? isA<StretchingOverscrollIndicator>()
            : same(child),
      );
    });
  }
}
