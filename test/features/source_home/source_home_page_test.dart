import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/widgets/skeleton.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/source.dart';

import '../../sources/runtime/runtime_support.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';
import '../../support/l10n.dart';

const _id = 'com.example.home';
const _other = 'com.example.other';
const _categoryOne = ExploreCategory(id: 'latest', name: '最新');
const _categoryTwo = ExploreCategory(id: 'ranking', name: '排行');
const _search = ValueKey('source-home-search');
const _grid = ValueKey('source-home-grid');

PageResult<SearchItem> _page(
  String title, {
  int count = 1,
  bool more = false,
}) => PageResult(
  items: List.generate(
    count,
    (i) => SearchItem(id: '/books/$i', title: '$title$i'),
  ),
  hasMore: more,
);

List<ExploreCategory> _categories(SourceManifest manifest) => [
  _categoryOne,
  _categoryTwo,
  if (manifest.version == '2.0.0')
    const ExploreCategory(id: 'new', name: '新分类'),
];

FakeSource _source(SourceManifest manifest) => FakeSource(
  manifest,
  onExplore: () async => _categories(manifest),
  onExploreList: (id, page) async => _page('$id-'),
);

class _LoadingExplorePreferences extends MemoryExplorePreferencesStore {
  final loading = Completer<ExplorePreferences>();

  @override
  Future<ExplorePreferences> load() => loading.future;
}

Future<AppHarness> _open(
  WidgetTester tester, {
  FakeSource Function(SourceManifest) build = _source,
  Size size = const Size(390, 700),
  bool explore = true,
  String? location,
  MemoryExplorePreferencesStore? preferences,
}) async {
  final app = AppHarness(FakeFactory(build), explorePreferences: preferences);
  await app.install(tester, [
    fakeManifestJson(_id, name: '源甲', explore: explore),
    fakeManifestJson(_other, name: '源乙'),
  ]);
  await app.pump(tester);
  tester.view.physicalSize = size;
  app.router.go(location ?? SourceHomeRoutes.path(_id));
  await tester.pumpAndSettle();
  return app;
}

Finder _category(String id) => find.byKey(ValueKey('source-home-category-$id'));

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(of: find.byKey(_grid), matching: find.byType(Scrollable)),
    )
    .position;

Future<void> _submit(WidgetTester tester, String keyword) async {
  await tester.enterText(find.byKey(_search), keyword);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pump();
}

void main() {
  for (final wide in [false, true]) {
    testWidgets(wide ? '宽屏源页在原位显示分类与封面' : '窄屏源页在原位显示分类与封面', (tester) async {
      final categories = Completer<List<ExploreCategory>>();
      final items = Completer<PageResult<SearchItem>>();
      final app = await _open(
        tester,
        size: Size(wide ? 900 : 390, 700),
        build: (manifest) => FakeSource(
          manifest,
          onExplore: () => categories.future,
          onExploreList: (_, _) => items.future,
        ),
      );

      final placeholder = find.byType(SkeletonCover).first;
      final position = tester.getTopLeft(placeholder);
      final size = tester.getSize(placeholder);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      categories.complete([_categoryOne, _categoryTwo]);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.getTopLeft(placeholder), position);

      items.complete(_page('分类封面'));
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonCover), findsNothing);
      expect(find.text('分类封面0'), findsOneWidget);
      final cover = find.byType(CoverImage).first;
      expect(tester.getTopLeft(cover), position);
      expect(tester.getSize(cover), size);
      await app.dispose(tester);
    });

    testWidgets('分类切换使用${wide ? '宽屏列表' : '窄屏标签栏'}', (tester) async {
      final app = await _open(tester, size: Size(wide ? 900 : 390, 700));
      expect(find.byType(AppTabBar), wide ? findsNothing : findsOneWidget);
      if (wide) {
        expect(
          tester.widget<AppListTile>(_category('latest')).selected,
          isTrue,
        );
      } else {}
      expect(find.text('latest-0'), findsOneWidget);

      await tester.tap(_category('ranking'));
      await tester.pumpAndSettle();
      if (wide) {
        expect(
          tester.widget<AppListTile>(_category('ranking')).selected,
          isTrue,
        );
      } else {
        expect(
          tester.widget<AppTabBar>(find.byType(AppTabBar)).controller.index,
          1,
        );
      }
      expect(find.text('ranking-0'), findsOneWidget);
      expect(app.explorePreferences.value.categoryOf(_id), 'ranking');
      expect(app.factory.created.single.exploreLists, [
        ('latest', 1),
        ('ranking', 1),
      ]);
      await app.dispose(tester);
    });
  }

  testWidgets('偏好加载前不选分类，加载后直接恢复上次分类', (tester) async {
    final preferences = _LoadingExplorePreferences();
    final app = await _open(
      tester,
      location: '/sources/manage',
      preferences: preferences,
    );
    app.router.go(SourceHomeRoutes.path(_id));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final source = app.factory.created.single;
    expect(source.explores, 1);
    expect(source.exploreLists, isEmpty);
    expect(find.text('latest-0'), findsNothing);

    preferences.loading.complete(
      ExplorePreferences().withCategory(_id, 'ranking'),
    );
    await tester.pumpAndSettle();
    expect(find.text('ranking-0'), findsOneWidget);
    expect(source.exploreLists, [('ranking', 1)]);
    await app.dispose(tester);
  });

  testWidgets('保存的分类不存在时选择第一个', (tester) async {
    final app = await _open(
      tester,
      preferences: MemoryExplorePreferencesStore(
        ExplorePreferences().withCategory(_id, 'missing'),
      ),
    );
    expect(find.text('latest-0'), findsOneWidget);
    expect(app.factory.created.single.exploreLists, [('latest', 1)]);
    await app.dispose(tester);
  });

  testWidgets('从源启动台打开后，它排在首位', (tester) async {
    var clockReads = 0;
    final app = AppHarness(
      FakeFactory(_source),
      explorePreferences: MemoryExplorePreferencesStore(
        ExplorePreferences().opened(_other, 100),
      ),
      overrides: [
        exploreNowProvider.overrideWithValue(
          () => DateTime.fromMillisecondsSinceEpoch(500 + clockReads++),
        ),
      ],
    );
    await app.install(tester, [
      fakeManifestJson(_other, name: '源乙', explore: true),
      fakeManifestJson(_id, name: '源甲', explore: true),
    ]);
    await app.pump(tester);
    app.router.go('/sources');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('launcher-source-$_id')));
    await tester.pumpAndSettle();
    expect(
      app.explorePreferences.value.recent.first,
      const ExploreRecent(sourceId: _id, openedAt: 500),
    );
    await tester.tap(_category('ranking'));
    await tester.pumpAndSettle();
    await app.install(tester, [
      fakeManifestJson(_id, name: '源甲', version: '2.0.0', explore: true),
    ]);
    await tester.pumpAndSettle();
    expect(clockReads, 1);
    expect(app.explorePreferences.value.recent.first.openedAt, 500);

    app.router.go('/explore');
    await tester.pumpAndSettle();
    // 图块在同一行：排在首位即更靠左。
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('launcher-source-$_id'))).dx,
      lessThan(
        tester
            .getTopLeft(find.byKey(const ValueKey('launcher-source-$_other')))
            .dx,
      ),
    );
    await app.dispose(tester);
  });

  testWidgets('滚动触发翻页，失败保留条目并可重试', (tester) async {
    var secondPageCalls = 0;
    final app = await _open(
      tester,
      build: (manifest) => FakeSource(
        manifest,
        onExplore: () async => [_categoryOne],
        onExploreList: (_, page) async {
          if (page == 1) return _page('首屏', count: 45, more: true);
          if (secondPageCalls++ == 0) {
            throw const SourceException(SourceErrorCode.network);
          }
          return _page('第二页');
        },
      ),
    );
    final source = app.factory.created.single;
    expect(source.exploreLists, [('latest', 1)]);

    final position = _position(tester);
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(source.exploreLists, [('latest', 1), ('latest', 2)]);
    expect(find.text('首屏44'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('第二页0'), findsOneWidget);
    expect(source.exploreLists, [('latest', 1), ('latest', 2), ('latest', 2)]);
    await app.dispose(tester);
  });

  testWidgets('首屏不足一屏时自动请求下一页', (tester) async {
    final app = await _open(
      tester,
      build: (manifest) => FakeSource(
        manifest,
        onExplore: () async => [_categoryOne],
        onExploreList: (_, page) async => _page('第$page页', more: page == 1),
      ),
    );
    expect(find.text('第1页0'), findsOneWidget);
    expect(find.text('第2页0'), findsOneWidget);
    expect(app.factory.created.single.exploreLists, [
      ('latest', 1),
      ('latest', 2),
    ]);
    await app.dispose(tester);
  });

  testWidgets('源内搜索丢弃旧结果，退出保留分类内容、请求与滚动位置', (tester) async {
    final pending = Completer<PageResult<SearchItem>>();
    final app = await _open(
      tester,
      build: (manifest) => FakeSource(
        manifest,
        onExplore: () async => [_categoryOne],
        onExploreList: (_, page) async => _page('分类条目', count: 30),
        onSearch: (keyword, page) =>
            keyword == '旧词' ? pending.future : Future.value(_page('新结果')),
      ),
    );
    final position = _position(tester);
    position.jumpTo(350);
    await tester.pumpAndSettle();
    final offset = position.pixels;

    await tester.tap(findTooltip('在此源中搜索'));
    await tester.pumpAndSettle();
    await _submit(tester, '旧词');
    await _submit(tester, '新词');
    await tester.pumpAndSettle();
    pending.complete(_page('旧结果'));
    await tester.pumpAndSettle();
    expect(find.text('新结果0'), findsOneWidget);
    expect(find.text('旧结果0'), findsNothing);
    final source = app.factory.created.single;
    expect(source.manifest.id, _id);
    expect(source.searches, [('旧词', 1), ('新词', 1)]);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(_search), findsNothing);
    expect(find.text('分类条目6'), findsOneWidget);
    expect(_position(tester).pixels, offset);
    expect(source.explores, 1);
    expect(source.exploreLists, [('latest', 1)]);
    await app.dispose(tester);
  });

  testWidgets('搜索期间完成的分类翻页在退出搜索后仍然可见', (tester) async {
    final pending = Completer<PageResult<SearchItem>>();
    final app = await _open(
      tester,
      build: (manifest) => FakeSource(
        manifest,
        onExplore: () async => [_categoryOne],
        onExploreList: (_, page) => page == 1
            ? Future.value(_page('分类条目', count: 45, more: true))
            : pending.future,
        onSearch: (_, _) async => _page('搜索结果'),
      ),
    );
    final source = app.factory.created.single;
    final position = _position(tester);
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(source.exploreLists, [('latest', 1), ('latest', 2)]);

    await tester.tap(findTooltip('在此源中搜索'));
    await tester.pumpAndSettle();
    await _submit(tester, '关键词');
    await tester.pumpAndSettle();
    expect(find.text('搜索结果0'), findsOneWidget);
    pending.complete(_page('分类下一页'));
    await tester.pumpAndSettle();

    await tester.tap(findTooltip('返回'));
    await tester.pumpAndSettle();
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('分类下一页0'), findsOneWidget);
    expect(source.exploreLists, [('latest', 1), ('latest', 2)]);
    await app.dispose(tester);
  });

  testWidgets('分类出错可重试，打开验证页后自动重试', (tester) async {
    var attempts = 0;
    final app = await _open(
      tester,
      build: (manifest) => FakeSource(
        manifest,
        onExplore: () async {
          if (attempts++ == 0) {
            throw const SourceException(SourceErrorCode.http, null, 502);
          }
          if (attempts == 2) {
            throw const SourceException(SourceErrorCode.challenge);
          }
          return [_categoryOne];
        },
        onExploreList: (_, _) async => _page('验证成功'),
      ),
    );
    expect(find.text('服务器返回错误（HTTP 502）'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开验证页'));
    await tester.pumpAndSettle();
    expect(app.verification.calls, [_id]);
    expect(find.text('验证成功0'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('无发现页时直接搜索，未配置设置时隐藏菜单项', (tester) async {
    final app = await _open(
      tester,
      explore: false,
      build: (manifest) => FakeSource(
        manifest,
        onSearch: (_, page) async => _page('搜索结果', more: page == 1),
      ),
    );
    expect(app.explorePreferences.value.recent.single.sourceId, _id);
    expect(app.factory.created, isEmpty);
    expect(find.byKey(_search), findsOneWidget);
    await _submit(tester, '关键词');
    await tester.pumpAndSettle();
    expect(app.factory.created.single.searches, [('关键词', 1), ('关键词', 2)]);

    await tester.tap(findTooltip('源菜单'));
    await tester.pumpAndSettle();
    expect(find.text('源设置'), findsNothing);
    expect(find.text('登录 / 打开网页'), findsOneWidget);
    expect(find.text('清除 Cookie 与登录状态'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('禁用、删除及未知 id 显示说明和返回按钮', (tester) async {
    final app = await _open(tester);
    await tester.runAsync(() => app.registry.setEnabled(_id, false));
    await tester.pumpAndSettle();
    expect(find.text('这个源已禁用'), findsOneWidget);
    expect(find.widgetWithText(AppButton, '返回'), findsOneWidget);
    await tester.runAsync(() => app.registry.remove(_id));
    await tester.pumpAndSettle();
    expect(find.text('源不存在'), findsOneWidget);
    app.router.go(SourceHomeRoutes.path('com.example.unknown/测试'));
    await tester.pumpAndSettle();
    expect(find.text('源不存在'), findsOneWidget);
    await tester.tap(find.widgetWithText(AppButton, '返回'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/sources');
    await app.dispose(tester);
  });

  testWidgets('运行时驱逐后重新加载分类并保留选择，也重跑当前搜索', (tester) async {
    final app = await _open(
      tester,
      build: (manifest) => FakeSource(
        manifest,
        onExplore: () async => _categories(manifest),
        onExploreList: (id, _) async => _page('$id-'),
        onSearch: (_, _) async => _page('版本${manifest.version}'),
      ),
    );
    await tester.tap(_category('ranking'));
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('在此源中搜索'));
    await tester.pumpAndSettle();
    await _submit(tester, '关键词');
    await tester.pumpAndSettle();

    await app.install(tester, [
      fakeManifestJson(_id, name: '源甲', version: '2.0.0', explore: true),
    ]);
    await tester.pumpAndSettle();
    expect(app.factory.created, hasLength(2));
    final source = app.factory.created.last;
    expect(source.explores, 1);
    expect(source.exploreLists, [('ranking', 1)]);
    expect(source.searches, [('关键词', 1)]);
    expect(find.text('版本2.0.00'), findsOneWidget);
    await tester.tap(findTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('新分类'), findsOneWidget);
    expect(find.text('ranking-0'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('源页行打开顶层源主页，清单损坏的行不可打开', (tester) async {
    final app = await _open(tester, location: '/sources/manage');
    await tester.runAsync(
      () =>
          (app.db.update(
            app.db.installedSources,
          )..where((row) => row.id.equals(_other))).write(
            const InstalledSourcesCompanion(manifestJson: Value('{}')),
          ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('源乙'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/sources/manage');

    final broken = await tester.runAsync(() => app.registry.get(_other));
    app.router.go(SourceHomeRoutes.path(_other));
    await tester.pumpAndSettle();
    expect(find.text(zhText(broken!.loadError!)), findsOneWidget);
    await tester.tap(find.widgetWithText(AppButton, '返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('源甲'));
    await tester.pumpAndSettle();
    expect(find.byType(AppNavigationBar), findsNothing);
    expect(app.router.state.uri.path, SourceHomeRoutes.path(_id));
    await app.dispose(tester);
  });
}
