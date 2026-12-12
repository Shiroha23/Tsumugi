import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/ui/adaptive/apple_native.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

void main() {
  testWidgets('iOS appearance has a grouped background in both themes', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    PlatformVersion.debugForceFallbacks = true;
    final app = AppHarness(
      FakeFactory(),
      overrides: [repositoryUpdateSchedulerProvider.overrideWith((ref) {})],
    );
    try {
      app.router.go(MeRoutes.appearance);
      await app.pump(
        tester,
        size: const Size(390, 844),
        app: const TsumugiApp(),
      );
      final appearance = find.ancestor(
        of: find.byKey(const ValueKey('appearance-theme-mode')),
        matching: find.byType(CupertinoPageScaffold),
      );
      Color? background() =>
          tester.widget<CupertinoPageScaffold>(appearance).backgroundColor;
      expect(background(), const Color(0xFFF2F2F7));
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(background(), const Color(0xFF000000));

      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpAndSettle();
      final sidebar = find.byKey(const ValueKey('sidebar-search'));
      expect(sidebar, findsOneWidget);
      await tester.tap(find.byTooltip('隐藏侧栏'));
      await tester.pumpAndSettle();
      expect(sidebar, findsNothing);
      expect(background(), const Color(0xFF000000));
      await tester.tap(find.byTooltip('显示侧栏'));
      await tester.pumpAndSettle();
      expect(sidebar, findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await app.dispose(tester);
      debugDefaultTargetPlatformOverride = null;
      PlatformVersion.reset();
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
