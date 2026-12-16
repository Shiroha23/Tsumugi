import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/settings/appearance_page.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/appearance/system_accent.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

void main() {
  const fakeAccent = (light: Color(0xFF008574), dark: Color(0xFF8BE3D9));
  const switchKey = ValueKey('appearance-follow-system-accent');

  testWidgets('外观 aligns its groups with the 36px page inset at width 1200', (
    tester,
  ) async {
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.fluent,
      overrides: [
        repositoryUpdateSchedulerProvider.overrideWith((ref) {}),
        systemAccentProvider.overrideWith((ref) async => fakeAccent),
        initialAppearanceProvider.overrideWithValue(
          const AppearancePreferences(
            followSystemAccent: false,
            accent: AccentColor.red,
          ),
        ),
      ],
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
      expect(find.byType(f.FluentApp), findsOneWidget);
      expect(
        Theme.of(tester.element(scaffold)).colorScheme.primary,
        f.FluentTheme.of(tester.element(scaffold)).accentColor.dark,
      );
      expect(find.text('强调色'), findsNothing);
      expect(find.byKey(switchKey), findsNothing);
      await tester.tap(find.byType(f.ComboBox<ThemeMode>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('深色').hitTestable());
      await tester.pumpAndSettle();
      expect(
        (await app.appearancePreferences.load()).themeMode,
        ThemeMode.dark,
      );
      final pageLeft = tester.getTopLeft(scaffold).dx;
      final card = find.byKey(const ValueKey('appearance-theme-mode'));
      expect(tester.getTopLeft(card).dx - pageLeft, 36);
      expect(
        find.descendant(of: card, matching: find.text('主题')),
        findsOneWidget,
      );
    } finally {
      await app.dispose(tester);
    }
  });

  testWidgets('外观 changes and saves the theme mode and accent', (tester) async {
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.cupertino,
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

  testWidgets('外观 toggles and saves the system accent', (tester) async {
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.cupertino,
      overrides: [
        repositoryUpdateSchedulerProvider.overrideWith((ref) {}),
        systemAccentProvider.overrideWith((ref) async => fakeAccent),
      ],
    );
    try {
      app.router.go(MeRoutes.appearance);
      await app.pump(tester, app: const TsumugiApp());
      final swatch = find.byKey(const ValueKey('appearance-accent-teal'));
      final tile = find.byKey(switchKey);
      final row = find.ancestor(of: swatch, matching: find.byType(Opacity));
      Color lightAccent() => tester
          .widget<MaterialApp>(find.byType(MaterialApp))
          .theme!
          .colorScheme
          .primary;
      Color darkAccent() => tester
          .widget<MaterialApp>(find.byType(MaterialApp))
          .darkTheme!
          .colorScheme
          .primary;

      expect(find.text('使用系统的强调色（Android 为壁纸色）'), findsOneWidget);
      await tester.tap(swatch);
      await tester.pumpAndSettle();
      expect(lightAccent(), AccentColor.teal.light);
      await tester.tap(tile);
      await tester.pumpAndSettle();

      expect(lightAccent(), fakeAccent.light);
      expect(darkAccent(), fakeAccent.dark);
      expect(
        (await app.appearancePreferences.load()).followSystemAccent,
        isTrue,
      );
      expect(tester.widget<Opacity>(row).opacity, 0.4);
      expect(tester.widget<InkWell>(swatch).onTap, isNull);
      expect(find.text('正在使用系统强调色。'), findsOneWidget);

      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(lightAccent(), AccentColor.teal.light);
      expect(darkAccent(), AccentColor.teal.dark);
      expect(
        (await app.appearancePreferences.load()).followSystemAccent,
        isFalse,
      );
      expect(tester.widget<Opacity>(row).opacity, 1);
      expect(tester.widget<InkWell>(swatch).onTap, isNotNull);
    } finally {
      await app.dispose(tester);
    }
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('外观 hides an unavailable system accent on $platform', (
      tester,
    ) async {
      final app = AppHarness(
        FakeFactory(),
        style: AppPlatformStyle.cupertino,
        overrides: [
          repositoryUpdateSchedulerProvider.overrideWith((ref) {}),
          initialAppearanceProvider.overrideWithValue(
            const AppearancePreferences(followSystemAccent: true),
          ),
          systemAccentProvider.overrideWith(
            (ref) async => platform == TargetPlatform.iOS ? fakeAccent : null,
          ),
        ],
      );
      try {
        app.router.go(MeRoutes.appearance);
        await app.pump(tester, app: const TsumugiApp());
        expect(find.byKey(switchKey), findsNothing);
        final swatch = find.byKey(const ValueKey('appearance-accent-blue'));
        expect(tester.widget<InkWell>(swatch).onTap, isNotNull);
        expect(
          Theme.of(tester.element(swatch)).colorScheme.primary,
          AccentColor.blue.light,
        );
      } finally {
        await app.dispose(tester);
      }
    }, variant: TargetPlatformVariant({platform}));
  }
}
