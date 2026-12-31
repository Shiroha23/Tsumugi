import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app_scroll_behavior.dart';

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
    await tester.pump(const Duration(milliseconds: 600));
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
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(opacity(), 0);
    await mouse.removePointer();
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
