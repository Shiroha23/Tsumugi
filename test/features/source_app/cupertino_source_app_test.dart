import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoActivityIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/common/search_item_card.dart';
import 'package:tsumugi/features/common/search_item_tile.dart';
import 'package:tsumugi/features/source_app/touch_cover_row.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/theme/app_tokens.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/empty_state.dart';
import 'package:tsumugi/shared/widgets/skeleton.dart';
import 'package:tsumugi/sources/model/app_structure.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/source.dart';

import '../../sources/runtime/runtime_support.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';

const _id = 'com.example.app';
const _phone = Size(390, 844);
const _portrait = Size(820, 1600);
const _landscape = Size(1366, 1600);

typedef _Json = Map<String, dynamic>;

_Json _rule(String name, String kind) => {
  'request': {'url': '/$name'},
  'list': 'css:.item',
  'fields': switch (kind) {
    'banner' => {'image': 'css:img@src'},
    'links' => {
      'title': 'css:a@text',
      'link': {'item': 'css:a@href'},
    },
    _ => {'id': 'css:a@href', 'title': 'css:a@text'},
  },
};

_Json _section(String type, {String? title, int? limit}) => {
  'type': type,
  'title': ?title,
  'data': _rule(type, type),
  'limit': ?limit,
};

_Json _filter(String key, String name, List<String> options) => {
  'key': key,
  'name': name,
  'options': [
    for (final option in options) {'name': option, 'value': option},
  ],
};

_Json _app(List<_Json> sections, {_Json? feed}) => {
  'version': 1,
  'tabs': [
    {'page': 'home', 'title': '首页', 'icon': 'home'},
    if (feed != null) {'page': 'browse', 'title': '分类', 'icon': 'category'},
  ],
  'pages': {
    'home': {'sections': sections},
    'browse': ?feed,
  },
};

_Json _feed({String layout = 'grid'}) => {
  'type': 'feed',
  'layout': layout,
  'data': _rule('feed', 'feed'),
  'filters': [
    _filter('genre', '题材', ['全部', '奇幻']),
    _filter('status', '状态', ['不限', '连载中']),
    _filter('sort', '排序', ['人气', '最新更新']),
  ],
};

List<SearchItem> _items(String prefix, int count) => [
  for (var i = 0; i < count; i++)
    SearchItem(
      id: '/$prefix/$i',
      title: '$prefix$i',
      subtitle: '连载中',
      tags: const ['奇幻'],
    ),
];

Future<AppDataResult> _data(AppDataRequest request) async {
  final name =
      ((request.rule as DeclarativeAppDataRule).json['request'] as Map)['url']
          as String;
  return switch (name) {
    '/banner' => AppBannersResult([
      for (var i = 0; i < 3; i++)
        BannerItem(
          image: 'https://img.example.com/$i.jpg',
          title: '横幅$i',
          link: ItemLink('/item/$i'),
        ),
    ]),
    '/links' => AppLinksResult([
      LinkItem(title: '全部分类', link: const ItemLink('/x')),
    ]),
    _ => AppSearchItemsResult(_items(name.substring(1), 12), false),
  };
}

Future<AppHarness> _open(
  WidgetTester tester,
  _Json structure, {
  Size size = _phone,
  Future<AppDataResult> Function(AppDataRequest) onData = _data,
  Future<PageResult<SearchItem>> Function(String keyword, int page)? onSearch,
  String? search,
  bool settle = true,
}) async {
  final app = AppHarness(
    FakeFactory(
      (manifest) => FakeSource(manifest, onAppData: onData, onSearch: onSearch),
    ),
    style: AppPlatformStyle.cupertino,
  );
  await app.install(tester, [
    jsonEncode({
      ...jsonDecode(fakeManifestJson(_id, name: '示例漫画')) as _Json,
      'app': structure,
    }),
  ]);
  await app.pump(tester);
  app.router.go(SourceHomeRoutes.path(_id, search: search));
  tester.view.physicalSize = size;
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
  return app;
}

Finder _cover(String title) => find.descendant(
  of: find.widgetWithText(SearchItemCard, title),
  matching: find.byType(CoverImage),
);

/// iOS 的源应用（docs/design/ios.md §5.17–§5.19、§5.24）。
void main() {
  final home = [
    _section('banner'),
    _section('row', title: '本周热门'),
    _section('ranking', title: '人气排行', limit: 5),
    _section('grid', title: '新作'),
  ];

  testWidgets('手机首页：横幅 180，横排、排行与网格都是 104 宽的一行', (tester) async {
    final app = await _open(tester, _app(home), size: const Size(390, 2000));

    final banner = tester.getRect(find.byType(PageView));
    expect(banner.size, const Size(358, 180));
    expect(banner.left, 16);
    final dots = find.descendant(
      of: find.byKey(const ValueKey('source-app-banner-indicators')),
      matching: find.byType(DecoratedBox),
    );
    expect(dots, findsNWidgets(3));
    expect(tester.getSize(dots.first), const Size.square(8));
    // 页码点居中放在底部，标题在它上方（HIG「Page controls」）。
    final dotsRect = tester
        .getRect(dots.first)
        .expandToInclude(tester.getRect(dots.last));
    expect(dotsRect.center.dx, closeTo(banner.center.dx, .01));
    expect(dotsRect.bottom, banner.bottom - 12);
    final title = tester.getRect(find.text('横幅0'));
    expect(title.left, banner.left + 16);
    expect(title.bottom, lessThanOrEqualTo(dotsRect.top - 8));

    expect(find.byType(TouchCoverRow), findsNWidgets(3));
    expect(find.byType(SearchItemTile), findsNothing);
    for (final type in ['row', 'ranking', 'grid']) {
      final first = tester.getRect(_cover('${type}0'));
      expect(first.left, 16);
      expect(first.width, 104);
      expect(first.height, closeTo(139, .5));
      expect(tester.getRect(_cover('${type}1')).left - first.right, 12);
    }
    final card = find.widgetWithText(SearchItemCard, 'ranking0');
    Finder text(String value) =>
        find.descendant(of: card, matching: find.text(value));
    expect(tester.widget<Text>(text('ranking0')).maxLines, 1);
    final rank = tester.widget<Text>(text('1')).style!;
    expect(rank.fontSize, 17);
    expect(rank.color, AppColors.of(tester.element(card)).accent);
    expect(
      tester.getRect(text('ranking0')).left - tester.getRect(text('1')).right,
      6,
    );
    expect(
      tester.getSemantics(card).label,
      allOf(contains('第 1 名'), contains('ranking0')),
    );
    await app.dispose(tester);
  });

  testWidgets('手机只有排行时为行高 72 的列表，骨架为三行；只有网格时为多行', (tester) async {
    final gate = Completer<void>();
    var app = await _open(
      tester,
      _app([_section('ranking', limit: 5), _section('links')]),
      size: const Size(390, 2000),
      settle: false,
      onData: (request) async {
        await gate.future;
        return _data(request);
      },
    );
    final skeleton = find.byType(SearchItemRowSkeleton);
    expect(skeleton, findsNWidgets(3));
    final box = tester.getRect(skeleton.first);
    gate.complete();
    await tester.pumpAndSettle();
    final rows = find.byType(SearchItemTile);
    expect(rows, findsNWidgets(5));
    expect(tester.getRect(rows.first), box);
    // 按下的底色铺满屏宽，内容留出页面边距。
    expect(box.size, const Size(390, 72));
    expect(
      find.ancestor(of: rows.first, matching: find.byType(ClipRSuperellipse)),
      findsNothing,
    );
    final accent = AppColors.of(tester.element(rows.first)).accent;
    for (final (rank, top) in [('3', true), ('4', false)]) {
      final number = find.descendant(of: rows, matching: find.text(rank));
      expect(tester.widget<Text>(number).style!.color == accent, top);
    }
    final number = find.descendant(of: rows, matching: find.text('1'));
    final cover = find.descendant(
      of: rows.first,
      matching: find.byType(CoverImage),
    );
    expect(tester.getRect(number).left, 16);
    expect(tester.getSize(cover), const Size(56, 56));
    expect(tester.getRect(cover).left, 16 + 20 + 12);
    expect(find.text('连载中 · 奇幻'), findsNWidgets(5));
    expect(
      tester.getSemantics(rows.first).label,
      allOf(contains('第 1 名'), contains('ranking0')),
    );

    await app.dispose(tester);

    app = await _open(
      tester,
      _app([_section('grid')]),
      size: const Size(390, 2000),
    );
    expect(find.byType(TouchCoverRow), findsNothing);
    expect(
      tester.getRect(_cover('grid3')).top,
      greaterThan(tester.getRect(_cover('grid0')).bottom),
    );
    await app.dispose(tester);
  });

  for (final (name, size, gutter, cardWidth) in [
    ('竖屏', _portrait, 20.0, 183.0),
    ('横屏', _landscape, 20.0, null),
  ]) {
    testWidgets('iPad $name：横幅 220，排行与网格都是一行，三行逐列对齐', (tester) async {
      final app = await _open(tester, _app(home), size: size);
      expect(tester.getSize(find.byType(PageView)).height, 220);
      final rows = find.byType(TouchCoverRow);
      expect(rows, findsNWidgets(3));
      expect(find.byType(SearchItemTile), findsNothing);
      final row = tester.getRect(rows.first);
      expect(row.right, size.width);
      for (final i in [0, 1]) {
        final reference = tester.getRect(_cover('row$i'));
        for (final type in ['ranking', 'grid']) {
          final rect = tester.getRect(_cover('$type$i'));
          expect(rect.left, closeTo(reference.left, .01));
          expect(rect.width, closeTo(reference.width, .01));
        }
      }
      final first = tester.getRect(_cover('row0'));
      expect(first.left - row.left, gutter);
      expect(tester.getRect(_cover('row1')).left - first.right, 16);
      if (cardWidth != null) expect(first.width, cardWidth);
      expect(tester.getRect(_cover('ranking0')).width, first.width);
      final rank = find.descendant(
        of: find.widgetWithText(SearchItemCard, 'ranking0'),
        matching: find.text('1'),
      );
      expect(tester.widget<Text>(rank).style!.fontSize, 17);

      // 滑到末尾时最后一张对齐内容右边缘。
      final list = tester.state<ScrollableState>(
        find.descendant(of: rows.first, matching: find.byType(Scrollable)),
      );
      list.position.jumpTo(list.position.maxScrollExtent);
      await tester.pump();
      expect(
        tester.getRect(_cover('row11')).right,
        closeTo(size.width - gutter, .01),
      );
      await app.dispose(tester);
    });
  }

  testWidgets('iPad 只有排行时仍是卡片列表，links 不算其他分区', (tester) async {
    final app = await _open(
      tester,
      _app([_section('ranking', title: '排行'), _section('links')]),
      size: _portrait,
    );
    expect(find.byType(TouchCoverRow), findsNothing);
    expect(find.byType(SearchItemTile), findsWidgets);
    await app.dispose(tester);
  });

  testWidgets('骨架：横幅与封面行同成品尺寸，排行留出名次的位置', (tester) async {
    final gate = Completer<void>();
    final app = await _open(
      tester,
      _app(home),
      size: const Size(390, 2000),
      settle: false,
      onData: (request) async {
        await gate.future;
        return _data(request);
      },
    );
    Rect box(double width, double height) => tester.getRect(
      find
          .byWidgetPredicate((widget) => widget is SkeletonBox)
          .at(
            find
                .byType(SkeletonBox)
                .evaluate()
                .toList()
                .indexWhere((e) => e.size == Size(width, height)),
          ),
    );
    final banner = box(358, 180);
    final ranked = find.byWidgetPredicate(
      (widget) => widget is SearchItemCardSkeleton && widget.ranked,
    );
    expect(ranked, findsWidgets);
    final rankedCover = tester.getRect(
      find.descendant(of: ranked.first, matching: find.byType(SkeletonCover)),
    );
    expect(find.text('人气排行'), findsOneWidget);
    final skeleton = tester.getRect(find.byType(SkeletonCover).first);
    gate.complete();
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(PageView)), banner);
    expect(tester.getRect(_cover('row0')), skeleton);
    expect(tester.getRect(_cover('ranking0')), rankedCover);
    await app.dispose(tester);
  });

  testWidgets('分类：第一组作标签，其余进筛选表单，按钮与条件随之更新', (tester) async {
    final requests = <Map<String, String>>[];
    final app = await _open(
      tester,
      _app(home, feed: _feed()),
      onData: (request) {
        requests.add(request.filters);
        return _data(request);
      },
    );
    expect(find.text('筛选'), findsNothing);
    await tester.tap(find.text('分类'));
    await tester.pumpAndSettle();
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('连载中'), findsNothing);

    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle();
    expect(find.text('状态'), findsOneWidget);
    expect(find.text('排序'), findsOneWidget);
    await tester.tap(find.text('连载中'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('最新更新'));
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('筛选 · 2'), findsOneWidget);
    expect(find.text('连载中 · 最新更新'), findsOneWidget);
    expect(requests.last, containsPair('status', '连载中'));

    await tester.tap(find.text('奇幻'));
    await tester.pumpAndSettle();
    expect(find.text('筛选 · 2'), findsOneWidget);
    expect(requests.last, containsPair('genre', '奇幻'));
    await app.dispose(tester);
  });

  testWidgets('iPad 的分区是 420 宽的分段控件，切换时直接换内容', (tester) async {
    final app = await _open(
      tester,
      _app(home, feed: _feed(layout: 'list')),
      size: _portrait,
    );
    final tabs = find.byType(AppSegmented<int>);
    expect(tester.getSize(tabs).width, 420);
    expect(tester.getRect(tabs).left, 20);
    await tester.tap(find.text('分类'));
    await tester.pump();
    await tester.pump();
    expect(tester.widget<AppSegmented<int>>(tabs).selected, 1);
    await tester.pumpAndSettle();
    final row = find.widgetWithText(SearchItemTile, 'feed0');
    // 标签胶囊下方 5 是触控区，再留 8。
    expect(
      tester.getRect(row).top -
          tester.getRect(find.widgetWithText(AppChoiceChip, '全部')).bottom,
      8,
    );
    await app.dispose(tester);
  });

  testWidgets('下拉与菜单都能刷新', (tester) async {
    var calls = 0;
    final app = await _open(
      tester,
      _app([_section('list')]),
      onData: (request) {
        calls++;
        return _data(request);
      },
    );
    expect(calls, 1);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(calls, 2);
    await tester.tap(findTooltip('源菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();
    expect(calls, 3);
    await app.dispose(tester);
  });

  testWidgets('源内搜索：写明源名与数量，翻页时显示活动指示器', (tester) async {
    final next = Completer<PageResult<SearchItem>>();
    final app = await _open(
      tester,
      _app(home),
      search: '星',
      settle: false,
      onSearch: (_, page) async => page == 1
          ? PageResult(items: _items('星', 20), hasMore: true)
          : next.future,
    );
    expect(find.text('在示例漫画中 · 已加载 20 个结果'), findsOneWidget);
    final row = find.widgetWithText(SearchItemTile, '星0');
    expect(tester.getSize(row), const Size(390, 72));
    expect(
      tester.getRect(
        find.descendant(of: row, matching: find.byType(CoverImage)),
      ),
      tester.getTopLeft(row) + const Offset(16, 8) & const Size.square(56),
    );
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -2000),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
    next.complete(PageResult(items: _items('海', 1), hasMore: false));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, 3000),
    );
    await tester.pumpAndSettle();
    expect(find.text('在示例漫画中 · 21 个结果'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('源内搜索没有结果或整页出错时只显示提示', (tester) async {
    for (final fails in [false, true]) {
      final app = await _open(
        tester,
        _app(home),
        search: '星',
        onSearch: (_, _) async => fails
            ? throw const SourceException(SourceErrorCode.network, '无法连接')
            : const PageResult(items: [], hasMore: false),
      );
      expect(find.textContaining('在示例漫画中'), findsNothing);
      expect(find.byType(CupertinoStatusView), findsOneWidget);
      await app.dispose(tester);
    }
  });

  testWidgets('字号 2.8 倍时首页与分类不溢出', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _open(tester, _app(home, feed: _feed()));
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -900),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await app.dispose(tester);
  });
}
