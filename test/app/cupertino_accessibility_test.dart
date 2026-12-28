// iOS 的动态字体、增强对比度与读屏（docs/design/ios.md §8）：逐页检查。
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/l10n/l10n.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/theme/cupertino_tokens.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/source.dart';

import '../features/app_harness.dart';
import '../fixtures/sources/screenshot_source.dart';
import '../sources/runtime/runtime_support.dart';

const _source = 'com.example.comic';

const _pages = {
  '收藏': '/library',
  '源': SourcesRoutes.launcher,
  '源管理': SourcesRoutes.manage,
  '源应用': '/source/$_source',
  '搜索': '/search?q=%E6%98%9F',
  '详情': '/comic/$_source/a',
  '我的': MeRoutes.root,
  '历史': MeRoutes.history,
  '下载': MeRoutes.downloads,
  '外观': '/me/appearance',
  '视频': '/me/video',
  '同步': '/me/sync',
  '关于': MeRoutes.about,
};

Future<AppHarness> _open(
  WidgetTester tester,
  Size size, {
  Locale locale = localeZhHans,
}) async {
  const results = [
    SearchItem(id: 'a', title: '收藏上的长标题适合检查文字放大后还能否正常换行'),
    SearchItem(id: 'b', title: '星空列车'),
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
          author: '示例作者',
          description: '简介' * 60,
          units: [
            for (var i = 1; i <= 8; i++) Unit(id: 'c$i', title: '第 $i 话'),
          ],
        ),
      ),
    ),
    style: AppPlatformStyle.cupertino,
  );
  await app.install(tester, [
    screenshotSource(_source, fluent: true),
    fakeManifestJson('com.example.other', name: '名字很长的另一个示例源', explore: true),
    fakeManifestJson('com.example.plain', name: '仅支持搜索的源'),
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
        unitTitle: '第 1 话',
        page: 3,
        pageCount: 20,
      );
    }
  });
  await app.pump(
    tester,
    size: size,
    app: MaterialApp.router(
      routerConfig: app.router,
      locale: locale,
      supportedLocales: appLocales,
      localizationsDelegates: appLocalizations,
      theme: buildTheme(
        Brightness.light,
        style: AppPlatformStyle.cupertino,
      ).copyWith(platform: TargetPlatform.iOS),
    ),
  );
  return app;
}

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  for (final (size, locale) in [
    for (final size in const [Size(320, 568), Size(390, 844), Size(820, 1180)])
      for (final locale in appLocales) (size, locale),
  ]) {
    testWidgets('最大辅助功能字号（AX5）各页不溢出 $size $locale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 3.1;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _open(tester, size, locale: locale);
      for (final MapEntry(key: name, value: path) in _pages.entries) {
        app.router.go(path);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: name);
      }
      await app.dispose(tester);
    });
  }

  testWidgets('读屏：可操作的元素都有名字，除开关外触控区不小于 44', (tester) async {
    final app = await _open(tester, const Size(390, 844));
    final semantics = tester.ensureSemantics();
    for (final MapEntry(key: name, value: path) in _pages.entries) {
      app.router.go(path);
      await tester.pumpAndSettle();
      void check(SemanticsNode node) {
        final data = node.getSemanticsData();
        final flags = data.flagsCollection;
        // 引擎会让读屏停在有「滚动以外的操作」的元素上。
        final stops =
            data.hasAction(SemanticsAction.tap) ||
            data.hasAction(SemanticsAction.longPress) ||
            data.hasAction(SemanticsAction.customAction);
        if (stops && !node.isMergedIntoParent && !flags.isHidden) {
          expect(
            '${data.label}${data.value}${data.tooltip}',
            isNotEmpty,
            reason: '$name：$node',
          );
          expect(
            data.label + data.tooltip,
            isNot(contains(RegExp('Tab |Move |Dismiss'))),
            reason: name,
          );
        }
        node.visitChildren((child) {
          check(child);
          return true;
        });
      }

      check(
        tester
            .binding
            .renderViews
            .first
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!,
      );
    }

    app.router.go('/search?q=%E6%98%9F');
    await tester.pumpAndSettle();
    final clear = tester.getSemantics(find.bySemanticsLabel('清除文本'));
    expect(clear.rect.size, within(distance: 1, from: const Size(46, 44)));
    // 空与非空时，输入框都只读一次它的用途。
    for (final path in ['/search?q=%E6%98%9F', '/search']) {
      app.router.go(path);
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel('搜索收藏和所有源'), findsOne, reason: path);
    }
    semantics.dispose();
    await app.dispose(tester);
  });

  test('增强对比度时，强调色上的文字与次要文字不低于 4.5 : 1', () {
    for (final brightness in Brightness.values) {
      final colors = AppColors.cupertino(brightness, highContrast: true);
      expect(_contrast(colors.onAccent, colors.accent), greaterThan(4.5));
      expect(
        _contrast(
          colors.onAccent,
          AppleColors.resolve(AppleColors.red, brightness, highContrast: true),
        ),
        greaterThan(4.5),
      );
      expect(
        _contrast(colors.textSecondary, colors.background),
        greaterThan(4.5),
      );
    }
    // 未开启时与系统按钮一样是白字。
    expect(AppColors.cupertino(Brightness.dark).onAccent, Colors.white);
  });

  testWidgets('增强对比度时，旧系统标签栏未选中的文字用次要文字色', (tester) async {
    Future<Color?> inactive({required bool highContrast}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(
            Brightness.light,
            style: AppPlatformStyle.cupertino,
            highContrast: highContrast,
          ),
          themeAnimationDuration: Duration.zero,
          home: AppNavigationBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            destinations: const [
              AppNavigationDestination(icon: Icon(Icons.home), label: '甲'),
              AppNavigationDestination(icon: Icon(Icons.search), label: '乙'),
            ],
          ),
        ),
      );
      await tester.pump();
      return tester
          .renderObject<RenderParagraph>(find.text('乙'))
          .text
          .style
          ?.color;
    }

    final normal = await inactive(highContrast: false);
    final contrast = await inactive(highContrast: true);
    expect(contrast, isNot(normal));
    expect(_contrast(contrast!, const Color(0xFFF9F9F9)), greaterThan(4.5));
  });
}
