import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/theme/app_tokens.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/skeleton.dart';

void main() {
  for (final (brightness, style) in [
    for (final brightness in Brightness.values)
      for (final style in [
        AppPlatformStyle.material,
        AppPlatformStyle.cupertino,
      ])
        (brightness, style),
  ]) {
    testWidgets('关闭动效时骨架保持主题灰阶与尺寸 ($brightness, $style)', (tester) async {
      final material = style == AppPlatformStyle.material;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: AppPlatformStyleScope(
            style: style,
            child: const MediaQuery(
              data: MediaQueryData(disableAnimations: true),
              child: Center(child: SkeletonCover(width: 90)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cover = find.byType(SkeletonCover);
      expect(tester.getSize(cover), const Size(90, 120));
      final box = find.descendant(
        of: cover,
        matching: find.byType(DecoratedBox),
      );
      BoxDecoration decoration() =>
          tester.widget<DecoratedBox>(box).decoration as BoxDecoration;
      final initial = decoration();
      final context = tester.element(cover);
      expect(
        initial.color,
        material
            ? Theme.of(context).colorScheme.surfaceContainerHighest
            : AppColors.of(context).selected,
      );
      expect(initial.borderRadius, BorderRadius.circular(material ? 12 : 10));
      expect(initial.boxShadow, isNull);
      await tester.pump(const Duration(milliseconds: 600));
      expect(decoration(), initial);
      await tester.pump(const Duration(milliseconds: 600));
      expect(decoration(), initial);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }
}
