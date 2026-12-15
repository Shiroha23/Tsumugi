import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Dark Fluent Acrylic uses srcOver for its backdrop', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: f.FluentTheme(
          data: f.FluentThemeData(brightness: Brightness.dark),
          child: const Center(
            child: f.Acrylic(
              tint: Color(0xCC202020),
              child: SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      ),
    );

    final backdrop = tester.widget<BackdropFilter>(
      find.descendant(
        of: find.byType(f.Acrylic),
        matching: find.byType(BackdropFilter),
      ),
    );

    expect(backdrop.blendMode, BlendMode.srcOver);
  });
}
