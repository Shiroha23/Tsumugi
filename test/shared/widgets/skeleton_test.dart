import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/theme/app_tokens.dart';
import 'package:tsumugi/shared/widgets/skeleton.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('关闭动效时骨架保持主题灰阶与尺寸 ($brightness)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Center(child: SkeletonCover(width: 90)),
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
      expect(initial.color, AppColors.of(tester.element(cover)).selected);
      expect(initial.borderRadius, BorderRadius.circular(8));
      expect(initial.boxShadow, isNull);
      await tester.pump(const Duration(milliseconds: 600));
      expect(decoration(), initial);
      await tester.pump(const Duration(milliseconds: 600));
      expect(decoration(), initial);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }
}
