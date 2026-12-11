import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

void main() {
  testWidgets('外观 changes and saves the theme mode and accent', (tester) async {
    final app = AppHarness(
      FakeFactory(),
      overrides: [repositoryUpdateSchedulerProvider.overrideWith((ref) {})],
    );
    try {
      app.router.go(MeRoutes.root);
      await app.pump(tester, app: const TsumugiApp());
      await tester.tap(find.text('外观'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, MeRoutes.appearance);

      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(materialApp.themeMode, ThemeMode.dark);
      expect(
        app.container.read(appearanceSettingsProvider).themeMode,
        ThemeMode.dark,
      );
      expect(
        (await app.appearancePreferences.load()).themeMode,
        ThemeMode.dark,
      );

      final swatch = find.byKey(const ValueKey('appearance-accent-teal'));
      expect(
        Theme.of(tester.element(swatch)).colorScheme.primary,
        AccentColor.blue.dark,
      );
      await tester.tap(swatch);
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(swatch)).colorScheme.primary,
        AccentColor.teal.dark,
      );
      expect((await app.appearancePreferences.load()).accent, AccentColor.teal);
    } finally {
      await app.dispose(tester);
    }
  });
}
