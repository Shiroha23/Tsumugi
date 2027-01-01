import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/settings/appearance_page.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/appearance/system_accent.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

void main() {
  const fakeAccent = (
    light: Color(0xFF008574),
    dark: Color(0xFF8BE3D9),
    shades: null,
  );
  const switchKey = ValueKey('appearance-follow-system-accent');

  testWidgets('外观 aligns its groups with the 24px page inset at width 1200', (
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
      expect(tester.getTopLeft(card).dx - pageLeft, 24);
      expect(
        find.descendant(of: card, matching: find.text('主题')),
        findsOneWidget,
      );
    } finally {
      await app.dispose(tester);
    }
  });

  testWidgets('iOS 外观为主题勾选列表，没有强调色选项', (tester) async {
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.cupertino,
      overrides: [repositoryUpdateSchedulerProvider.overrideWith((ref) {})],
    );
    final semantics = tester.ensureSemantics();
    try {
      app.router.go(MeRoutes.root);
      await app.pump(tester, app: const TsumugiApp());
      await tester.tap(find.text('外观'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, MeRoutes.appearance);
      expect(find.text('强调色'), findsNothing);
      expect(find.byKey(switchKey), findsNothing);
      expect(
        find.byKey(const ValueKey('appearance-accent-blue')),
        findsNothing,
      );
      void expectSelected(String label) {
        for (final other in ['自动', '浅色', '深色']) {
          expect(
            tester.getSemantics(find.text(other)),
            isSemantics(
              label: other,
              isButton: true,
              isSelected: other == label,
              hasSelectedState: true,
              isInMutuallyExclusiveGroup: true,
              hasTapAction: true,
            ),
          );
        }
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('appearance-theme-mode')),
            matching: find.byIcon(Icons.check_rounded),
          ),
          findsOneWidget,
        );
      }

      expectSelected('自动');
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expectSelected('深色');
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      expect(
        (await app.appearancePreferences.load()).themeMode,
        ThemeMode.dark,
      );
    } finally {
      semantics.dispose();
      await app.dispose(tester);
    }
  });

  testWidgets('安卓外观切换并保存壁纸颜色与预设颜色', (tester) async {
    final wallpaper = (
      light: ColorScheme.fromSeed(seedColor: fakeAccent.light),
      dark: ColorScheme.fromSeed(
        seedColor: fakeAccent.light,
        brightness: Brightness.dark,
      ),
    );
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.material,
      overrides: [
        repositoryUpdateSchedulerProvider.overrideWith((ref) {}),
        systemAccentProvider.overrideWith((ref) async => fakeAccent),
        wallpaperSchemesProvider.overrideWith((ref) async => wallpaper),
        initialAppearanceProvider.overrideWithValue(
          const AppearancePreferences(followSystemAccent: false),
        ),
      ],
    );
    try {
      app.router.go(MeRoutes.appearance);
      await app.pump(tester, app: const TsumugiApp());
      final swatch = find.byKey(const ValueKey('appearance-accent-teal'));
      Color primary() => tester
          .widget<MaterialApp>(find.byType(MaterialApp))
          .theme!
          .colorScheme
          .primary;
      final preset = primary();
      await tester.tap(swatch);
      await tester.pumpAndSettle();
      final teal = primary();
      expect(teal, isNot(preset));
      expect((await app.appearancePreferences.load()).accent, AccentColor.teal);

      await tester.tap(find.byKey(switchKey));
      await tester.pumpAndSettle();
      expect(primary(), wallpaper.light.primary);
      expect(
        (await app.appearancePreferences.load()).followSystemAccent,
        isTrue,
      );
      expect(tester.widget<AppSwatchButton>(swatch).onTap, isNull);

      await tester.tap(find.byKey(switchKey));
      await tester.pumpAndSettle();
      expect(primary(), teal);
      expect(tester.widget<AppSwatchButton>(swatch).onTap, isNotNull);
    } finally {
      await app.dispose(tester);
    }
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));
}
