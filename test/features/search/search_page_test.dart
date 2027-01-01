import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/features/common/search_item_card.dart';
import 'package:tsumugi/features/library/open_item.dart';
import 'package:tsumugi/features/search/search_routes.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/source.dart';
import 'package:tsumugi/shared/ui/fluent_info_bar.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

const _star = SearchItem(
  id: '/comic/book/1',
  title: '星之栖处',
  subtitle: '虚构作者甲',
  cover: 'http://img.example.com/covers/1.png',
  coverHeaders: {'Referer': 'http://comic.example.com/'},
);

FakeSource _build(SourceManifest m) => switch (m.id) {
  'com.example.a' => FakeSource(
    m,
    onSearch: (kw, page) async => page == 1
        ? const PageResult(items: [_star], hasMore: true)
        : const PageResult(
            items: [SearchItem(id: '/comic/book/3', title: '灯塔与猫')],
            hasMore: false,
          ),
    onDetail: (id) async => Detail(id: id, title: '星之栖处', author: '虚构作者甲'),
  ),
  'com.example.b' => FakeSource(
    m,
    onSearch: (_, _) =>
        Future.error(const SourceException(SourceErrorCode.challenge)),
  ),
  'com.example.d' => FakeSource(
    m,
    onSearch: (_, _) async => const PageResult(items: [], hasMore: false),
  ),
  _ => FakeSource(
    m,
    onSearch: (_, _) =>
        Future.error(const SourceException(SourceErrorCode.http, null, 502)),
  ),
};

void main() {
  testWidgets('Fluent 搜索结果切换类型时从右滑入', (tester) async {
    final app = AppHarness(FakeFactory(_build), style: AppPlatformStyle.fluent);
    await app.pump(tester, size: const Size(1200, 900));
    app.router.go(SearchRoutes.location('星'));
    await tester.pumpAndSettle();
    final title = find.text('“星”的搜索结果');
    final selector = find.text('小说');
    final stationary = [title, selector].map(tester.getTopLeft).toList();
    await tester.tap(selector);
    await tester.pump();
    final result = find.textContaining('没有已启用的小说源');
    await tester.pump(const Duration(milliseconds: 150));
    final entering = tester.getTopLeft(result);
    await tester.pump(const Duration(milliseconds: 300));
    expect(entering - tester.getTopLeft(result), const Offset(200, 0));
    expect([title, selector].map(tester.getTopLeft), stationary);
    await app.dispose(tester);
  });

  testWidgets('Fluent 搜索按源撑满 InfoBar，显示原因和对应操作', (tester) async {
    final app = AppHarness(FakeFactory(_build), style: AppPlatformStyle.fluent);
    await app.install(tester, [
      fakeManifestJson('com.example.b', name: '源乙'),
      fakeManifestJson('com.example.c', name: '源丙'),
    ]);
    await tester.runAsync(
      () => app.container
          .read(libraryRepositoryProvider)
          .add(
            const LibraryItem(
              sourceId: 'com.example.b',
              itemId: 'book',
              title: '星海',
              mediaType: MediaType.comic,
            ),
          ),
    );
    await app.pump(tester, size: const Size(1600, 900));
    app.router.go(SearchRoutes.location('星'));
    await tester.pumpAndSettle();

    final selector = find.descendant(
      of: find.byWidgetPredicate((widget) => widget is FluentSelectorBar),
      matching: find.text('漫画'),
    );
    final title = find.text('“星”的搜索结果');
    expect(
      tester.getCenter(selector).dy - tester.getCenter(title).dy,
      closeTo(43, 0.5),
    );
    expect(
      DefaultTextStyle.of(tester.element(selector)).style.fontWeight,
      FontWeight.w400,
    );

    final contentCard = find.byType(FluentContentCard);
    final card = tester.widget<f.Card>(
      find.descendant(of: contentCard, matching: find.byType(f.Card)),
    );
    expect(card.borderRadius, BorderRadius.circular(8));
    expect(
      find.descendant(of: contentCard, matching: find.byType(CustomPaint)),
      findsNothing,
    );
    final warning = find.widgetWithText(FluentInfoBar, '需要验证');
    final error = find.widgetWithText(FluentInfoBar, '加载失败');
    // 内容区 1600 − 窗格 320，左右内边距各 24。
    expect(tester.getSize(warning).width, 1600 - 320 - 48);
    expect(tester.getSize(error).width, 1600 - 320 - 48);
    expect(find.text('站点要求人机验证，请打开验证页手动完成后重试。'), findsOneWidget);
    expect(find.text('服务器返回错误（HTTP 502）'), findsOneWidget);
    expect(find.widgetWithText(f.Button, '打开验证页'), findsOneWidget);
    expect(find.text('去验证'), findsNothing);
    for (final (bar, variant) in [
      (warning, AppButtonVariant.subtle),
      (error, AppButtonVariant.secondary),
    ]) {
      final retry = find.descendant(
        of: bar,
        matching: find.widgetWithText(AppButton, '重试'),
      );
      expect(tester.widget<AppButton>(retry).variant, variant);
    }
    await app.dispose(tester);
  });

  testWidgets('结果按源分组；失败只显示在该分组；无结果的源折叠；「全部」进入源内搜索；点击进入详情', (tester) async {
    final app = AppHarness(FakeFactory(_build));
    await app.install(tester, [
      fakeManifestJson('com.example.a', name: '源甲'),
      fakeManifestJson('com.example.b', name: '源乙'),
      fakeManifestJson('com.example.c', name: '源丙'),
      fakeManifestJson('com.example.d', name: '源丁'),
      fakeManifestJson('com.example.novel', name: '小说源', type: MediaType.novel),
    ]);
    await app.pump(tester);
    app.router.go('/search');
    await tester.pumpAndSettle();
    expect(find.text('输入关键词后，各个源的结果会分别列出。'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('search-field')), '星');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text('源甲'), findsOneWidget);
    expect(find.text('源乙'), findsOneWidget);
    expect(find.text('源丙'), findsOneWidget);
    expect(find.text('小说源'), findsOneWidget, reason: '默认搜索全部类型');
    await tester.tap(find.widgetWithText(AppChoiceChip, '漫画'));
    await tester.pumpAndSettle();
    expect(find.text('小说源'), findsNothing);
    expect(find.text('星之栖处'), findsOneWidget);
    expect(find.textContaining('站点要求人机验证'), findsOneWidget);
    expect(find.text('打开验证页'), findsOneWidget);
    expect(find.text('服务器返回错误（HTTP 502）'), findsOneWidget);
    expect(find.text('重试'), findsNWidgets(2));

    // E_CHALLENGE：打开该源的验证页，用户完成后自动重试该分组。
    final b = app.factory.created.singleWhere(
      (s) => s.manifest.id == 'com.example.b',
    );
    expect(b.searches, hasLength(1));
    await tester.tap(find.text('打开验证页'));
    await tester.pumpAndSettle();
    expect(app.verification.calls, ['com.example.b']);
    expect(b.searches, hasLength(2));

    // 没有结果的源折叠在末尾一行，点开可见。
    expect(find.text('1 个源没有结果'), findsOneWidget);
    expect(find.text('源丁'), findsNothing);
    await tester.tap(find.text('1 个源没有结果'));
    await tester.pumpAndSettle();
    expect(find.text('源丁'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('源丁')).dy,
      greaterThan(tester.getTopLeft(find.text('源丙')).dy),
    );

    final a = app.factory.created.singleWhere(
      (s) => s.manifest.id == 'com.example.a',
    );
    expect(a.searches, [('星', 1)]);
    // 出错的源没有「全部」。
    expect(
      find.byKey(const ValueKey('search-all-com.example.b')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('search-all-com.example.a')));
    await tester.pumpAndSettle();
    expect(
      app.router.state.uri.toString(),
      SourceHomeRoutes.path('com.example.a', search: '星'),
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/search');

    await tester.tap(find.text('星之栖处'));
    await tester.pumpAndSettle();
    expect(
      app.router.state.uri.toString(),
      ComicRoutes.detail('com.example.a', '/comic/book/1'),
    );
    expect(a.details, ['/comic/book/1']);
    expect(find.text('虚构作者甲'), findsOneWidget);

    await app.dispose(tester);
  });

  testWidgets('没有已启用的源时提示导入', (tester) async {
    final app = AppHarness(FakeFactory(_build));
    await app.pump(tester);
    app.router.go('/search');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('search-field')), '星');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('没有已启用的源'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('「收藏中」分组在最前：本地匹配标题，有进度时可继续', (tester) async {
    final opened = <(LibraryItem, ItemProgress?)>[];
    final app = AppHarness(
      FakeFactory(_build),
      overrides: [
        openItemProvider.overrideWithValue(
          (context, item, {progress}) => opened.add((item, progress)),
        ),
      ],
    );
    await app.install(tester, [fakeManifestJson('com.example.a', name: '源甲')]);
    const coverHeaders = {'Referer': 'http://comic.example.com/'};
    const matchingItem = LibraryItem(
      sourceId: 'com.example.a',
      itemId: 's1',
      title: '星海旅人',
      mediaType: MediaType.comic,
      cover: 'http://img.example.com/c.png',
      coverHeaders: coverHeaders,
    );
    LibraryItem shelf(String id, String title, [MediaType? type]) =>
        LibraryItem(
          sourceId: 'com.example.a',
          itemId: id,
          title: title,
          mediaType: type ?? MediaType.comic,
        );
    await tester.runAsync(() async {
      final library = app.container.read(libraryRepositoryProvider);
      await library.add(matchingItem);
      await library.add(shelf('s2', '月下小镇'));
      await library.add(shelf('s3', '星星小说', MediaType.novel));
      await app.container
          .read(historyRepositoryProvider)
          .recordProgress(matchingItem, unitId: 'u2', unitTitle: '第 2 话');
    });
    await app.pump(tester);
    app.router.go('/search?q=%E6%98%9F');
    await tester.pumpAndSettle();

    final group = find.byKey(const ValueKey('search-shelf'));
    final covers = tester.widgetList<CoverImage>(
      find.descendant(of: group, matching: find.byType(CoverImage)),
    );
    expect(covers.map((c) => c.headers), contains(equals(coverHeaders)));
    expect(
      find.descendant(of: group, matching: find.text('星海旅人')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: group, matching: find.text('星星小说')),
      findsOneWidget,
      reason: '全部类型都匹配',
    );
    expect(find.text('月下小镇'), findsNothing);
    expect(
      tester.getTopLeft(group).dy,
      lessThan(
        tester
            .getTopLeft(
              find.byKey(const ValueKey('search-group-com.example.a')),
            )
            .dy,
      ),
    );

    await tester.tap(find.descendant(of: group, matching: find.text('继续')));
    await tester.pumpAndSettle();
    expect(opened.single.$1.itemId, 's1');
    expect(opened.single.$2?.unitId, 'u2');
    await app.dispose(tester);
  });

  for (final (label, size, scrolls) in [
    ('窄屏横向一行', const Size(400, 900), true),
    ('宽屏一行网格', const Size(1200, 900), false),
  ]) {
    testWidgets('源分组为封面卡片：$label', (tester) async {
      final app = AppHarness(
        FakeFactory(
          (m) => FakeSource(
            m,
            onSearch: (kw, page) async => PageResult(
              items: [
                for (var i = 0; i < 20; i++)
                  SearchItem(id: '/b/$i', title: '结果$i'),
              ],
              hasMore: true,
            ),
          ),
        ),
      );
      await app.install(tester, [
        fakeManifestJson('com.example.a', name: '源甲'),
      ]);
      await app.pump(tester, size: size);
      app.router.go('/search?q=x');
      await tester.pumpAndSettle();
      final group = find.byKey(const ValueKey('search-group-com.example.a'));
      final cards = find.descendant(
        of: group,
        matching: find.byType(SearchItemCard),
      );
      final rows = {
        for (final e in cards.evaluate())
          tester.getTopLeft(find.byWidget(e.widget)).dy,
      };
      expect(rows, hasLength(1), reason: '只占一行');
      expect(
        find.descendant(of: group, matching: find.byType(ListView)),
        scrolls ? findsOneWidget : findsNothing,
      );
      if (!scrolls) {
        // 宽屏只显示一行放得下的数量。
        expect(cards.evaluate().length, lessThan(20));
        expect(cards.evaluate().length, greaterThan(3));
      }
      await app.dispose(tester);
    });
  }
}
