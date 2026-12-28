import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/appearance/system_accent.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/app_page.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/material_page_motion.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

void main() {
  const material = AppPlatformStyle.material;
  testWidgets(
    '壁纸颜色缺省值仅在 Android 开启，保留显式选择',
    (tester) async {
      expect(
        AppearancePreferences.fromJson({}).followSystemAccent,
        defaultTargetPlatform == TargetPlatform.android,
      );
      for (final saved in [true, false]) {
        expect(
          AppearancePreferences.fromJson({'followSystemAccent': saved})
              .followSystemAccent,
          saved,
        );
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.windows,
    }),
  );
  testWidgets('动态颜色关闭后恢复种子色和色块', (tester) async {
    final wallpaper = (
      light: ColorScheme.fromSeed(seedColor: const Color(0xff116633))
          .copyWith(secondary: const Color(0xff773355)),
      dark: ColorScheme.fromSeed(
        seedColor: const Color(0xff99dd88),
        brightness: Brightness.dark,
      ),
    );
    final app = AppHarness(
      FakeFactory(),
      style: material,
      overrides: [
        repositoryUpdateSchedulerProvider.overrideWith((ref) {}),
        wallpaperSchemesProvider.overrideWith((ref) async => wallpaper),
        initialAppearanceProvider.overrideWithValue(
          const AppearancePreferences(
            accent: AccentColor.red,
            followSystemAccent: true,
          ),
        ),
      ],
    );
    try {
      app.router.go('/me/appearance');
      await app.pump(tester, app: const TsumugiApp());
      final swatch = find.byKey(const ValueKey('appearance-accent-red'));
      // 使用壁纸颜色时色块仍显示，但不可点（画板 A1-15）。
      expect(tester.widget<AppSwatchButton>(swatch).onTap, isNull);
      expect(find.byType(AppSegmented<ThemeMode>), findsOneWidget);
      // 按钮组选中项不加对勾（android.md §9.1）。
      expect(
        find.descendant(
          of: find.byType(AppSegmented<ThemeMode>),
          matching: find.byIcon(Icons.check),
        ),
        findsNothing,
      );
      expect(
        Theme.of(tester.element(find.byType(AppSwitchTile))).colorScheme,
        wallpaper.light,
      );
      await tester.tap(find.text('使用壁纸颜色'));
      await tester.pumpAndSettle();
      expect(tester.widget<AppSwatchButton>(swatch).onTap, isNotNull);
      expect(tester.widget<AppSwatchButton>(swatch).selected, isTrue);
      expect(
        Theme.of(tester.element(swatch)).colorScheme.primary,
        ColorScheme.fromSeed(seedColor: AccentColor.red.light).primary,
      );
    } finally {
      await app.dispose(tester);
    }
  });
  for (final (width, rail) in [(599, null), (600, 96), (839, 96), (840, 280)]) {
    testWidgets('Material navigation at $width', (tester) async {
      final app = AppHarness(FakeFactory(), style: material);
      try {
        await app.pump(tester, size: Size(width.toDouble(), 850));
        final bar = find.byType(AppNavigationBar);
        final side = find.byType(AppAdaptiveRail);
        // 窄屏的搜索入口固定在页面顶部，更宽时在导航轨里；顶层页没有标题栏。
        expect(bar, rail == null ? findsOneWidget : findsNothing);
        expect(side, rail == null ? findsNothing : findsOneWidget);
        expect(
          find.byKey(const ValueKey('search-entry')),
          rail == null ? findsOneWidget : findsNothing,
        );
        expect(find.byType(AppBar), findsNothing);
        if (rail != null) expect(tester.getSize(side).width, rail);
        app.router.go('/sources');
        await tester.pumpAndSettle();
        expect(find.byType(RefreshIndicator), findsOneWidget);
      } finally {
        await app.dispose(tester);
      }
    });
  }
  testWidgets('顶层页的内容不足一屏也能下拉刷新', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      AppPlatformStyleScope(
        style: material,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(400, 800)),
            child: AppPage(
              title: '源',
              largeTitle: true,
              search: (hint: '搜索', onTap: () {}, trailing: null),
              onRefresh: () async {
                calls++;
              },
              body: ListView(children: const [Text('条目')]),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(AppSearchHeader), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(calls, 1);
  });
  testWidgets('Material 控件、次级标题和菜单', (tester) async {
    final theme = buildTheme(Brightness.dark, style: material);
    expect(theme.filledButtonTheme.variant, StyleVariant.material3Expressive);
    expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
    expect(
      theme.extension<AppColors>()!.card,
      theme.colorScheme.surfaceContainer,
    );
    expect(
      theme.pageTransitionsTheme.builders[TargetPlatform.android],
      isA<MaterialAxisPageTransitionsBuilder>(),
    );
    // 开关、按钮组、芯片见 android_controls_test.dart。
    var invoked = false;
    await tester.pumpWidget(
      AppPlatformStyleScope(
        style: material,
        child: MaterialApp(
          theme: theme,
          home: AppPage(
            title: '设置',
            actions: [
              AppPageAction(
                icon: Icons.add,
                label: '添加',
                overflow: true,
                onPressed: () => invoked = true,
              ),
            ],
            body: SingleChildScrollView(
              child: Column(
                children: [
                  AppSwitch(value: true, onChanged: (_) {}),
                  AppSlider(value: .5, onChanged: (_) {}),
                  AppSegmented<int>(
                    selected: 1,
                    onChanged: (_) {},
                    segments: const [
                      AppSegment(value: 1, label: Text('甲')),
                      AppSegment(value: 2, label: Text('乙')),
                    ],
                  ),
                  for (final variant in AppButtonVariant.values)
                    AppButton(
                      variant: variant,
                      onPressed: () {},
                      child: Text(variant.name),
                    ),
                  const AppTextField(),
                  AppDropdown<int>(
                    value: 1,
                    items: const [AppDropdownItem(value: 1, label: '选项')],
                    onChanged: (_) {},
                  ),
                  AppRadioGroup<int>(
                    value: 1,
                    options: const [AppRadioOption(value: 1, label: '单选')],
                    onChanged: (_) {},
                  ),
                  AppChoiceChip(
                    label: const Text('筛选'),
                    selected: true,
                    onSelected: (_) {},
                  ),
                  AppFilterChip(
                    label: const Text('分类'),
                    selected: false,
                    onSelected: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    for (final type in [
      AppBar,
      IconButton,
      MenuAnchor,
      Slider,
      FilledButton,
      OutlinedButton,
      TextButton,
      DropdownMenu<int>,
      RadioListTile<int>,
    ]) {
      expect(find.byType(type), findsWidgets, reason: type.toString());
    }
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byType(AppTextField),
              matching: find.byType(TextField),
            ),
          )
          .decoration!
          .filled,
      isTrue,
    );
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(invoked, isTrue);
    final context = tester.element(find.byType(AppPage));
    showAppDialog<void>(
      context: context,
      title: const Text('标题'),
      content: const Text('正文'),
      actions: [],
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    showAppActionSheet<void>(context: context, actions: []);
    await tester.pumpAndSettle();
    expect(
      tester.widget<BottomSheet>(find.byType(BottomSheet)).enableDrag,
      isTrue,
    );
  });
}
