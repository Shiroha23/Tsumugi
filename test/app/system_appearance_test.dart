import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/system_appearance.dart';

void main() {
  testWidgets('应用里选的深浅色传给系统，换了再传', (tester) async {
    final modes = <Object?>[];
    const channel = MethodChannel('io.github.tsumugi/display');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      expect(call.method, 'interfaceStyle');
      modes.add(call.arguments);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    for (final mode in [ThemeMode.system, ThemeMode.dark, ThemeMode.dark]) {
      await tester.pumpWidget(
        SystemAppearance(mode: mode, child: const SizedBox()),
      );
    }
    expect(modes, ['system', 'dark']);
  });
}
