import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app_scroll_behavior.dart';

void main() {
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
      expect(behavior.getScrollPhysics(context), isA<ClampingScrollPhysics>());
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
