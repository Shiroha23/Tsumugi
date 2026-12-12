import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/settings/appearance_page.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

void main() {
  testWidgets('外观 aligns its groups with the 24px page inset at width 1200', (
    tester,
  ) async {
    final app = AppHarness(
      FakeFactory(),
      overrides: [repositoryUpdateSchedulerProvider.overrideWith((ref) {})],
    );
    try {
      app.router.go(MeRoutes.appearance);
      await app.pump(
        tester,
        size: const Size(1200, 800),
        app: const TsumugiApp(),
      );

      final scaffold = find.descendant(
        of: find.byType(AppearancePage),
        matching: find.byType(Scaffold),
      );
      final pageLeft = tester.getTopLeft(scaffold).dx;
      for (final group in [
        find.byKey(const ValueKey('appearance-theme-mode')),
        find.byKey(const ValueKey('appearance-accent-card')),
        find.text('主题'),
        find.text('强调色'),
      ]) {
        expect(tester.getTopLeft(group).dx - pageLeft, 24);
      }
    } finally {
      await app.dispose(tester);
    }
  });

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
