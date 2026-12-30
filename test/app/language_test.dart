import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoAlertDialog;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/sources/repository/repositories_page.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/history/history_repository.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/library/library_repository.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/repository/providers.dart';
import 'package:tsumugi/sources/source.dart';

import '../features/app_harness.dart';
import '../fixtures/sources/screenshot_source.dart';
import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';

const _source = 'com.example.comic';

const _pages = {
  '收藏': '/library',
  '源': SourcesRoutes.launcher,
  '源管理': SourcesRoutes.manage,
  '规则仓库': SourcesRoutes.repositories,
  '源应用': '/source/$_source',
  '搜索结果': '/search?q=star',
  '详情': '/comic/$_source/a',
  '搜索': '/search',
  '我的': MeRoutes.root,
  '历史': MeRoutes.history,
  '下载': MeRoutes.downloads,
  '外观': MeRoutes.appearance,
  '语言': MeRoutes.language,
  '视频': '/me/video',
  '同步': '/me/sync',
  '关于': MeRoutes.about,
};

Future<AppHarness> _open(
  WidgetTester tester,
  AppPlatformStyle style,
  Size size, {
  AppLanguage language = AppLanguage.system,
}) async {
  const results = [
    SearchItem(id: 'a', title: 'Example title'),
    SearchItem(id: 'b', title: 'Another title'),
  ];
  final app = AppHarness(
    FakeFactory(
      (manifest) => FakeSource(
        manifest,
        onSearch: (_, _) async =>
            const PageResult(items: results, hasMore: false),
        onAppData: (_) async => AppSearchItemsResult(results, false),
        onDetail: (id) async => Detail(
          id: id,
          title: results.first.title,
          author: 'Author',
          description: 'Description ' * 30,
          status: SeriesStatus.ongoing,
          units: [
            for (var i = 1; i <= 8; i++) Unit(id: 'c$i', title: 'Unit $i'),
          ],
        ),
      ),
    ),
    style: style,
    overrides: [
      repositoryUpdateSchedulerProvider.overrideWith((ref) {}),
      initialAppearanceProvider.overrideWithValue(
        AppearancePreferences(language: language),
      ),
    ],
  );
  await app.install(tester, [
    // 示例源的名称也换成英文，页面上剩下的中文就都是漏译。
    screenshotSource(
      _source,
      fluent: true,
    ).replaceAll(RegExp('[\u3400-\u9fff]+'), 'Sample'),
    fakeManifestJson('com.example.other', name: 'Other source', explore: true),
  ]);
  await tester.runAsync(() async {
    for (final item in results) {
      final entry = LibraryItem(
        sourceId: _source,
        itemId: item.id,
        title: item.title,
        mediaType: MediaType.comic,
      );
      await LibraryRepository(app.db).add(entry);
      await HistoryRepository(app.db).recordProgress(
        entry,
        unitId: 'c1',
        unitTitle: 'Unit 1',
        page: 3,
        pageCount: 20,
      );
    }
  });
  await app.pump(tester, size: size, app: const TsumugiApp());
  return app;
}

TargetPlatform _platform(AppPlatformStyle style) => switch (style) {
  AppPlatformStyle.fluent => TargetPlatform.windows,
  AppPlatformStyle.cupertino => TargetPlatform.iOS,
  AppPlatformStyle.material => TargetPlatform.android,
};

Size _size(AppPlatformStyle style) => style == AppPlatformStyle.fluent
    ? const Size(1280, 800)
    : const Size(360, 780);

void main() {
  for (final style in AppPlatformStyle.values) {
    final platform = TargetPlatformVariant.only(_platform(style));

    testWidgets('${style.name} 选择语言后立即生效并保存', variant: platform, (
      tester,
    ) async {
      final app = await _open(tester, style, _size(style));
      try {
        // 语言不在外观页里；Windows 直接在设置根页，不另开一页。
        app.router.go(MeRoutes.appearance);
        await tester.pumpAndSettle();
        expect(find.text('English'), findsNothing);
        app.router.go(MeRoutes.language);
        await tester.pumpAndSettle();
        expect(
          app.router.state.uri.path,
          style == AppPlatformStyle.fluent ? MeRoutes.root : MeRoutes.language,
        );
        final setting = find.byKey(const ValueKey('language-setting'));

        Future<void> choose(String name) async {
          await tester.ensureVisible(setting);
          await tester.pumpAndSettle();
          if (style == AppPlatformStyle.fluent) {
            await tester.tap(find.byType(f.ComboBox<AppLanguage>));
            await tester.pumpAndSettle();
            await tester.tap(find.text(name).last);
          } else {
            final row = find.descendant(of: setting, matching: find.text(name));
            await tester.ensureVisible(row);
            await tester.pumpAndSettle();
            await tester.tap(row);
          }
          await tester.pumpAndSettle();
        }

        expect(find.text('语言'), findsWidgets);
        for (final (language, name, title) in [
          (AppLanguage.en, 'English', 'Language'),
          (AppLanguage.zhHant, '繁體中文', '語言'),
          (AppLanguage.zhHans, '简体中文', '语言'),
        ]) {
          await choose(name);
          expect(find.text(title), findsWidgets, reason: name);
          expect((await app.appearancePreferences.load()).language, language);
          // 控件库的文字也一起换。
          final context = tester.element(setting);
          expect(Localizations.localeOf(context), language.locale);
        }
        // 系统是简体中文：跟随系统仍是简体；系统语言改变时跟着变。
        await choose('跟随系统');
        expect(find.text('语言'), findsWidgets);
        tester.platformDispatcher.localesTestValue = const [Locale('fr')];
        await tester.pumpAndSettle();
        expect(find.text('Language'), findsWidgets);
      } finally {
        await app.dispose(tester);
      }
    });

    for (final language in [AppLanguage.en, AppLanguage.zhHant]) {
      testWidgets(
        '${style.name} ${language.name} 主要页面不溢出，没有漏译',
        variant: platform,
        (tester) async {
          final app = await _open(
            tester,
            style,
            _size(style),
            language: language,
          );
          final cjk = RegExp('[\u3400-\u9fff]');
          try {
            for (final MapEntry(key: name, value: path) in _pages.entries) {
              // 只有 Windows 有单独的规则仓库页。
              if (path == SourcesRoutes.repositories &&
                  style != AppPlatformStyle.fluent) {
                continue;
              }
              app.router.go(path);
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: name);
              if (language != AppLanguage.en) continue;
              final left = [
                for (final text in tester.widgetList<Text>(find.byType(Text)))
                  if (cjk.hasMatch(text.data ?? text.textSpan!.toPlainText()))
                    text.data ?? text.textSpan!.toPlainText(),
              ];
              expect(
                left.where((t) => !_languageNames.contains(t)),
                isEmpty,
                reason: name,
              );
            }
          } finally {
            await app.dispose(tester);
          }
        },
      );
    }
  }

  for (final (language, title) in [
    (AppLanguage.en, 'Add repository'),
    (AppLanguage.zhHant, '加入儲存庫'),
  ]) {
    testWidgets(
      'cupertino ${language.name} 添加仓库的警告框已翻译，不溢出',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        const style = AppPlatformStyle.cupertino;
        final app = await _open(
          tester,
          style,
          _size(style),
          language: language,
        );
        try {
          await tester.pumpAndSettle();
          Navigator.of(tester.element(find.byType(Scaffold).last)).push(
            MaterialPageRoute<void>(builder: (_) => const RepositoriesPage()),
          );
          await tester.pumpAndSettle();
          await tester.tap(findTooltip(title));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.descendant(
              of: find.byType(CupertinoAlertDialog),
              matching: find.text(title),
            ),
            findsOneWidget,
          );
        } finally {
          await app.dispose(tester);
        }
      },
    );
  }
}

/// 语言名始终用它自己的文字写。
const _languageNames = {'简体中文', '繁體中文'};
