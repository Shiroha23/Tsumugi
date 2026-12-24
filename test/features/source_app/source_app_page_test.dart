import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' show PointerDeviceKind;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/back_navigation.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/features/common/search_item_card.dart';
import 'package:tsumugi/features/common/search_item_grid.dart';
import 'package:tsumugi/features/common/search_item_tile.dart';
import 'package:tsumugi/features/common/source_header.dart';
import 'package:tsumugi/features/common/source_search.dart';
import 'package:tsumugi/features/explore/explore_controller.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/source_app/fluent_cover_row.dart';
import 'package:tsumugi/features/source_app/material_source_app.dart';
import 'package:tsumugi/features/source_app/source_app_page.dart';
import 'package:tsumugi/features/source_home/source_home_page.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/app_page.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/skeleton.dart';
import 'package:tsumugi/shared/widgets/source_error_view.dart';
import 'package:tsumugi/sources/model/app_structure.dart' hide AppPage;
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/source.dart';
import 'package:tsumugi/sources/source_call.dart';

import '../../sources/runtime/runtime_support.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';

const _id = 'com.example.source-app';
const _search = ValueKey('source-home-search');
const _indicators = ValueKey('source-app-banner-indicators');
const _fluentWindowSize = Size(1280, 800);

typedef _Json = Map<String, Object?>;

_Json _rule(String name, [String type = 'list']) => {
  'request': {'url': '/$name'},
  'list': 'css:li',
  'fields': switch (type) {
    'links' => {
      'title': 'css:a@text',
      'link': {'item': 'css:a@href'},
    },
    'banner' => {'image': 'css:img@src'},
    'options' => {'name': 'css:a@text', 'value': 'css:a@href'},
    _ => {'id': 'css:a@href', 'title': 'css:a@text'},
  },
};

_Json _section(String name, {String type = 'list', _Json extra = const {}}) => {
  'type': type,
  'title': name,
  'data': _rule(name, type),
  ...extra,
};

_Json _sections(List<_Json> sections, [_Json fields = const {}]) => {
  'sections': sections,
  ...fields,
};

_Json _app(Map<String, _Json> pages, {bool secondTab = false}) => {
  'version': 1,
  'tabs': [
    {'page': 'home', 'title': '首页', 'icon': 'home'},
    if (secondTab) {'page': 'browse', 'title': '分类', 'icon': 'category'},
  ],
  'pages': pages,
};

const _switch = {
  'switch': {
    'key': 'period',
    'options': [
      {'name': '日榜', 'value': 'day'},
      {'name': '周榜', 'value': 'week'},
    ],
    'default': 'day',
  },
};

String _manifest(
  Object? structure, {
  String version = '1.0.0',
  bool search = true,
  bool explore = false,
}) {
  final manifest = jsonDecode(
    fakeManifestJson(_id, name: '示例应用', version: version, explore: explore),
  ) as Map<String, dynamic>;
  if (structure != null) manifest['app'] = structure;
  if (!search) (manifest['rules'] as Map).remove('search');
  return jsonEncode(manifest);
}

String _ruleName(AppDataRequest request) {
  final rule = request.rule as DeclarativeAppDataRule;
  return (rule.json['request'] as Map)['url'] as String;
}

AppSearchItemsResult _items(String title, {int count = 1, bool more = false}) =>
    AppSearchItemsResult([
      for (var i = 0; i < count; i++)
        SearchItem(id: '/item/$i', title: '$title$i'),
    ], more);

Future<AppHarness> _open(
  WidgetTester tester,
  Object? structure, {
  Future<AppDataResult> Function(AppDataRequest)? onData,
  FakeSource Function(SourceManifest)? source,
  Size size = const Size(390, 760),
  bool settle = true,
  bool search = true,
  String? location,
  List<Override> overrides = const [],
  ExplorePreferences? preferences,
  AppPlatformStyle? style,
}) async {
  final app = AppHarness(
    FakeFactory(
      source ??
          (manifest) => FakeSource(
            manifest,
            onAppData: onData,
            onDetail: (id) async => Detail(id: id, title: '详情$id'),
          ),
    ),
    overrides: overrides,
    style: style,
    explorePreferences: preferences == null
        ? null
        : MemoryExplorePreferencesStore(preferences),
  );
  await app.install(tester, [_manifest(structure, search: search)]);
  await app.pump(tester);
  // 先切换路由再改尺寸：初始页面在很小的视口里会溢出，与源应用无关。
  app.router.go(location ?? SourceHomeRoutes.path(_id));
  tester.view.physicalSize = size;
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await _frames(tester);
  }
  return app;
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

_Json _option(String name, String value, [List<_Json> children = const []]) => {
  'name': name,
  'value': value,
  if (children.isNotEmpty) 'children': children,
};

_Json _filter(
  String key,
  String name,
  List<_Json> options, {
  String? initial,
}) => {'key': key, 'name': name, 'options': options, 'default': ?initial};

_Json _dynamic(String key, String name, {String? initial}) => {
  'key': key,
  'name': name,
  'optionsFrom': _rule(key, 'options'),
  'default': ?initial,
};

_Json _feed(List<_Json> filters, {List<String> params = const []}) => {
  'type': 'feed',
  'layout': 'list',
  'data': _rule('feed'),
  'filters': filters,
  'params': params,
};

bool _selected(WidgetTester tester, String label) => tester
    .widget<AppChoiceChip>(find.widgetWithText(AppChoiceChip, label))
    .selected;

void _expectFluentScrollEdge(
  WidgetTester tester,
  Finder firstItem, {
  required double firstItemX,
}) {
  final layer = tester
      .element(find.byType(SourceAppPage))
      .findAncestorWidgetOfExactType<WindowLayer>()!;
  final bounds = tester.getRect(find.byWidget(layer));
  final viewport = find.ancestor(
    of: firstItem,
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  expect(viewport, findsOneWidget);
  expect(tester.getTopLeft(firstItem).dx, firstItemX);
  expect(tester.getRect(viewport).right, bounds.right);
  expect(
    tester.state<ScrollableState>(viewport).position.maxScrollExtent,
    greaterThan(0),
  );
}

/// 安卓的「刷新」在源菜单里。
Future<void> _refresh(WidgetTester tester) async {
  await tester.tap(findTooltip('源菜单'));
  await tester.pumpAndSettle();
  await _tap(tester, '刷新');
}

Finder _card(String title) => find.widgetWithText(SearchItemCard, title);

Finder _cover(String title) =>
    find.descendant(of: _card(title), matching: find.byType(CoverImage));

Finder _rowViewport(int row) => find.descendant(
  of: find.byType(FluentCoverRow).at(row),
  matching: find.byType(ListView),
);

ScrollPosition _rowPosition(WidgetTester tester, [int row = 0]) => tester
    .state<ScrollableState>(
      find.descendant(of: _rowViewport(row), matching: find.byType(Scrollable)),
    )
    .position;

final _backArrow = find.byIcon(f.WindowsIcons.caret_left_solid8);
final _forwardArrow = find.byIcon(f.WindowsIcons.caret_right_solid8);

const _coverSections = [('横排', 'row'), ('排行', 'ranking'), ('网格', 'grid')];

void main() {
  for (final (hasApp, nativeCaption) in [
    (true, true),
    (false, true),
    (false, false),
  ]) {
    testWidgets('历史侧栏进入源不显示返回（app=$hasApp，原生标题栏=$nativeCaption）', (
      tester,
    ) async {
      const channel = MethodChannel('tsumugi/window');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'backdrop'
            ? (nativeCaption ? 'mica' : 'legacy')
            : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final app = AppHarness(
        FakeFactory(
          (manifest) => FakeSource(
            manifest,
            onAppData: (_) async => _items('源作品'),
            onDetail: (id) async => Detail(id: id, title: '作品详情'),
            onExplore: () async => const [],
            onSearch: (_, _) async =>
                PageResult(items: _items('源作品').items, hasMore: false),
          ),
        ),
        style: AppPlatformStyle.fluent,
      );
      await app.install(tester, [
        _manifest(
          hasApp
              ? _app({
                  'home': _sections([_section('作品')]),
                })
              : null,
          explore: !hasApp,
        ),
      ]);
      try {
        await app.pump(
          tester,
          size: _fluentWindowSize,
          app: f.FluentApp.router(
            routerConfig: app.router,
            builder: (_, child) => ScaffoldMessenger(
              child: WindowFrame(
                router: app.router,
                child: BackNavigation(router: app.router, child: child!),
              ),
            ),
          ),
        );
        app.router.go(MeRoutes.history);
        await tester.pumpAndSettle();
        final source = find.byKey(const ValueKey('sidebar-source-$_id'));
        final captionBack = find.ancestor(
          of: find.byWidgetPredicate(
            (widget) =>
                widget is Icon &&
                widget.icon == f.WindowsIcons.back &&
                widget.semanticLabel == '返回',
          ),
          matching: find.byType(f.IconButton),
        );
        final pageBack = find.byWidgetPredicate(
          (widget) => widget is AppIconButton && widget.label == '返回',
        );
        Future<void> openSource() async {
          await tester.tap(source);
          await tester.pumpAndSettle();
          expect(app.router.state.uri.path, SourceHomeRoutes.path(_id));
          expect(app.router.canPop(), isTrue);
          expect(captionBack, findsNothing);
          expect(pageBack, findsNothing);
        }

        await openSource();
        expect(
          find.byType(hasApp ? SourceAppPage : SourceHomePage),
          findsOneWidget,
        );
        if (!hasApp) {
          await tester.tap(findTooltip('在此源中搜索'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byKey(_search), '作品');
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pumpAndSettle();
          expect(captionBack, findsNothing);
          expect(pageBack, findsNothing);
        }
        await _tap(tester, '源作品0');
        expect(
          app.router.state.uri.toString(),
          ComicRoutes.detail(_id, '/item/0'),
        );
        final detailBack = nativeCaption ? captionBack : pageBack;
        expect(detailBack, findsOneWidget);
        await tester.tap(detailBack);
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, SourceHomeRoutes.path(_id));
        expect(captionBack, findsNothing);
        expect(pageBack, findsNothing);

        if (!hasApp) {
          // 没有返回箭头时，只用鼠标也能退出搜索。
          expect(find.byType(SourceSearchField), findsOneWidget);
          await tester.tap(find.byType(SourceMenu));
          await tester.pumpAndSettle();
          await tester.tap(find.text('退出源内搜索'));
          await tester.pumpAndSettle();
          expect(find.byType(SourceSearchField), findsNothing);
          expect(app.router.state.uri.path, SourceHomeRoutes.path(_id));
        }
        final sourceTitle = find.widgetWithText(SourceTitle, '示例应用');
        await tester.tapAt(
          tester.getCenter(sourceTitle),
          kind: PointerDeviceKind.mouse,
          buttons: kBackMouseButton,
        );
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, MeRoutes.history);

        await openSource();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, MeRoutes.history);

        await openSource();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, MeRoutes.history);

        if (!hasApp) {
          unawaited(
            app.router.push<void>(SourceHomeRoutes.path('com.example.missing')),
          );
          await tester.pumpAndSettle();
          expect(find.text('源不存在'), findsOneWidget);
          expect(captionBack, findsNothing);
          expect(pageBack, findsNothing);
        }
      } finally {
        await app.dispose(tester);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  testWidgets('Fluent 压栈的源应用主页面各状态都不显示返回，子页可以返回', (tester) async {
    final installed = Completer<List<InstalledSource>>();
    final app = AppHarness(
      FakeFactory(
        (manifest) => FakeSource(
          manifest,
          onAppData: (request) async => _ruleName(request) == '/entry'
              ? AppLinksResult([
                  LinkItem(title: '作者入口', link: PageLink('author')),
                  const LinkItem(title: '搜专题', link: SearchLink('专题关键词')),
                ])
              : _items('首页条目'),
          onSearch: (_, _) async =>
              PageResult(items: _items('结果').items, hasMore: false),
        ),
      ),
      style: AppPlatformStyle.fluent,
      overrides: [
        installedSourcesProvider().overrideWith(
          (_) => Stream.fromFuture(installed.future),
        ),
      ],
    );
    await app.install(tester, [
      _manifest(
        _app({
          'home': _sections([_section('entry', type: 'links')]),
          'author': _sections([_section('author')], {'title': '子页'}),
        }),
      ),
    ]);
    await app.pump(tester, size: _fluentWindowSize);
    unawaited(app.router.push<void>(SourceHomeRoutes.path(_id)));
    await _frames(tester);
    expect(app.router.canPop(), isTrue);
    expect(find.byType(SearchItemGridSkeleton), findsOneWidget);
    expect(find.text('源主页'), findsOneWidget);

    final back = find.byWidgetPredicate(
      (widget) => widget is AppIconButton && widget.label == '返回',
    );
    final backCounts = <String, int>{};
    final titlePositions = <double>[];
    void recordHeader(String state) {
      backCounts[state] = back.evaluate().length;
      titlePositions.add(tester.getTopLeft(find.byType(SourceTitle)).dx);
    }

    recordHeader('加载中');
    installed.complete((await tester.runAsync(app.registry.getAll))!);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SourceTitle, '示例应用'), findsOneWidget);
    recordHeader('加载后');

    await tester.tap(findTooltip('源菜单'));
    await tester.pumpAndSettle();
    final header = find.descendant(
      of: find.byType(SourceAppPage),
      matching: find.byType(AppPage),
    );
    tester.element(header).markNeedsBuild();
    await tester.pumpAndSettle();
    expect(find.text('登录 / 打开网页'), findsOneWidget);
    recordHeader('源菜单打开');
    await _tap(tester, '刷新');

    await _tap(tester, '搜专题');
    expect(find.text('结果0'), findsOneWidget);
    recordHeader('源内搜索');
    await tester.tap(findTooltip('源菜单'));
    await tester.pumpAndSettle();
    await _tap(tester, '退出源内搜索');
    expect(find.text('结果0'), findsNothing);

    await _tap(tester, '作者入口');
    expect(find.byType(SourceAppSubpage), findsOneWidget);
    expect(back, findsOneWidget);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.byType(SourceAppSubpage), findsNothing);
    expect(find.byType(SourceAppPage), findsOneWidget);
    recordHeader('子页返回后');

    await app.dispose(tester);
    expect(backCounts, {'加载中': 0, '加载后': 0, '源菜单打开': 0, '源内搜索': 0, '子页返回后': 0});
    expect(titlePositions, everyElement(titlePositions.first));
  });

  for (final (width, columns, peek) in [
    (1280.0, 6, 20.0),
    (900.0, 6, 8.0),
    (600.0, 4, 8.0),
  ]) {
    testWidgets('Fluent $width 三种封面行与独立网格共用列宽和内容边缘', (tester) async {
      final app = await _open(
        tester,
        _app({
          'home': _sections([
            for (final (title, type) in _coverSections)
              _section(
                title,
                type: type,
                extra: {
                  'more': {'page': 'browse'},
                },
              ),
          ]),
          'browse': _sections([_section('独立网格', type: 'grid')]),
        }, secondTab: true),
        size: Size(width, 1200),
        style: AppPlatformStyle.fluent,
        onData: (request) async =>
            _items(_ruleName(request).substring(1), count: 10),
      );
      await _tap(tester, '分类');
      expect(find.byType(GridView), findsOneWidget);
      final gridCards = [
        for (var i = 0; i < columns; i++)
          (
            tester.getRect(_cover('独立网格$i')),
            tester.getSize(_card('独立网格$i')).height,
            tester.getRect(find.text('独立网格$i')).top,
          ),
      ];
      final gridRight = gridCards.last.$1.right;
      await _tap(tester, '首页');
      expect(find.byType(FluentCoverRow), findsNWidgets(3));
      for (final (prefix, _) in _coverSections) {
        for (final (i, (grid, cardHeight, titleTop)) in gridCards.indexed) {
          final title = '$prefix$i';
          final cover = tester.getRect(_cover(title));
          expect(cover.left, closeTo(grid.left, .01));
          expect(cover.width, closeTo(grid.width, .01));
          expect(cover.height, closeTo(grid.height, .01));
          expect(tester.getSize(_card(title)).height, closeTo(cardHeight, .01));
          expect(
            tester.getRect(find.text(title)).top - cover.bottom,
            closeTo(titleTop - grid.bottom, .01),
          );
        }
      }
      for (var row = 0; row < _coverSections.length; row++) {
        final prefix = _coverSections[row].$1;
        final viewport = tester.getRect(_rowViewport(row));
        expect(
          viewport.right - tester.getRect(_cover('$prefix$columns')).left,
          closeTo(peek, .01),
        );
        final position = _rowPosition(tester, row);
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(_cover('${prefix}9')).right,
          closeTo(gridRight, .01),
        );
      }
      for (var i = 0; i < _coverSections.length; i++) {
        final more = find.text('查看全部').at(i);
        expect(tester.getRect(more).right, closeTo(gridRight, .01));
        final heading = find
            .ancestor(of: more, matching: find.byType(Row))
            .first;
        final cover = _rowViewport(i);
        expect(tester.getRect(cover).top - tester.getRect(heading).bottom, 10);
      }
      _rowPosition(tester, 1).jumpTo(0);
      await tester.pumpAndSettle();
      final theme = f.FluentTheme.of(tester.element(_card('排行0')));
      for (final number in [1, 2, 3, 4]) {
        final rank = tester.widget<Text>(find.text('$number'));
        expect(rank.style?.fontSize, 16);
        expect(rank.style?.fontWeight, FontWeight.w700);
        expect(
          rank.style?.color,
          number <= 3
              ? theme.accentColor.defaultBrushFor(theme.brightness)
              : theme.resources.textFillColorSecondary,
        );
      }
      double baseline(String text) {
        final target = find.text(text);
        final paragraph = tester.renderObject<RenderParagraph>(target);
        return tester.getTopLeft(target).dy +
            paragraph.getDryBaseline(
              paragraph.constraints,
              TextBaseline.alphabetic,
            )!;
      }

      expect(baseline('1'), closeTo(baseline('排行0'), .01));
      await app.dispose(tester);
    });
  }

  for (final types in const [
    ['row', 'grid'],
    ['grid', 'grid'],
    ['banner', 'grid'],
    ['grid', 'ranking'],
    ['grid', 'list'],
  ]) {
    testWidgets('Fluent ${types.join('+')} 的 grid 同行且可横滑', (tester) async {
      final app = await _open(
        tester,
        _app({
          'home': _sections([
            for (final (i, type) in types.indexed)
              _section('$type$i', type: type),
          ]),
        }),
        size: const Size(900, 1000),
        style: AppPlatformStyle.fluent,
        onData: (request) async {
          final name = _ruleName(request).substring(1);
          return name.startsWith('banner')
              ? AppBannersResult([
                  BannerItem(image: 'https://example.com/banner.jpg'),
                ])
              : _items('$name-', count: name.startsWith('grid') ? 8 : 1);
        },
      );
      for (final (i, type) in types.indexed) {
        if (type != 'grid') continue;
        final first = _card('grid$i-0');
        final topLeft = tester.getTopLeft(first);
        for (var index = 1; index < 7; index++) {
          expect(tester.getTopLeft(_card('grid$i-$index')).dy, topLeft.dy);
        }
        final row = find.ancestor(
          of: find.text('grid$i'),
          matching: find.byType(FluentCoverRow),
        );
        expect(row, findsOneWidget);
        final forward = find.descendant(of: row, matching: _forwardArrow);
        expect(forward, findsNothing);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: tester.getCenter(first));
        await tester.pumpAndSettle();
        expect(forward, findsOneWidget);
        final viewport = find.descendant(
          of: row,
          matching: find.byType(ListView),
        );
        await tester.drag(viewport, const Offset(-380, 0));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(_card('grid$i-7')).dy, topLeft.dy);
        expect(_card('grid$i-7').hitTestable(), findsOneWidget);
        expect(find.descendant(of: row, matching: _backArrow), findsOneWidget);
        await mouse.removePointer();
        await tester.pumpAndSettle();
      }
      await app.dispose(tester);
    });
  }

  for (final links in [false, true]) {
    testWidgets('Fluent ${links ? 'grid+links' : '单 grid'} 仍用多行网格', (
      tester,
    ) async {
      final app = await _open(
        tester,
        _app({
          'home': _sections([
            _section('网格区', type: 'grid'),
            if (links) _section('链接区', type: 'links'),
          ]),
        }),
        size: const Size(900, 1000),
        style: AppPlatformStyle.fluent,
        onData: (request) async => _ruleName(request) == '/网格区'
            ? _items('网格项', count: 8)
            : const AppLinksResult([
                LinkItem(title: '示例链接', link: SearchLink('示例')),
              ]),
      );
      expect(find.byType(FluentCoverRow), findsNothing);
      expect(find.byType(GridView), findsOneWidget);
      final firstTop = tester.getTopLeft(_card('网格项0')).dy;
      expect(firstTop - tester.getRect(find.text('网格区')).bottom, 10);
      expect(tester.getTopLeft(_card('网格项7')).dy, greaterThan(firstTop));
      if (links) expect(find.text('示例链接'), findsOneWidget);
      await app.dispose(tester);
    });
  }

  for (final (limit, more, count) in const [
    (30, false, 30),
    (30, true, 30),
    (null, false, 12),
  ]) {
    testWidgets('Fluent 混排 grid limit=$limit more=$more 可滑到第 $count 项', (
      tester,
    ) async {
      final app = await _open(
        tester,
        _app({
          'home': _sections([
            _section(
              '网格区',
              type: 'grid',
              extra: {
                'limit': ?limit,
                if (more) 'more': {'page': 'browse'},
              },
            ),
            _section('列表区'),
          ]),
          'browse': _sections([]),
        }),
        size: const Size(600, 800),
        style: AppPlatformStyle.fluent,
        onData: (request) async => _ruleName(request) == '/网格区'
            ? _items('网格项', count: 30, more: more)
            : _items('列表项'),
      );
      expect(find.byType(FluentCoverRow), findsOneWidget);
      expect(find.text('查看全部'), more ? findsOneWidget : findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(find.text('网格区')));
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(_card('网格项0')).dy;
      for (var i = 0; i < (count - 1) ~/ 4; i++) {
        expect(_forwardArrow, findsOneWidget);
        await tester.tap(_forwardArrow);
        await tester.pumpAndSettle();
      }
      expect(_forwardArrow, findsNothing);
      expect(_card('网格项$count'), findsNothing);
      final last = tester.getRect(_card('网格项${count - 1}'));
      final viewport = tester.getRect(_rowViewport(0));
      expect(last.top, top);
      expect(last.left, greaterThanOrEqualTo(viewport.left));
      expect(last.right, closeTo(viewport.right - 24, .01));
      expect(last.bottom, lessThanOrEqualTo(viewport.bottom));
      await mouse.removePointer();
      await app.dispose(tester);
    });
  }

  testWidgets('Fluent 封面行悬停、按压和滚动动画逐帧符合规格', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('热门', type: 'row')]),
      }),
      size: const Size(600, 800),
      style: AppPlatformStyle.fluent,
      onData: (_) async => _items('横', count: 30),
    );
    final position = _rowPosition(tester);
    final step =
        tester.getRect(_cover('横1')).left - tester.getRect(_cover('横0')).left;
    final target = step * 4;
    final left = tester.getRect(_cover('横0')).left;
    expect(_forwardArrow, findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(
      location: tester.getTopLeft(find.text('热门')) + const Offset(4, 4),
    );
    await tester.pumpAndSettle();
    expect(_backArrow, findsNothing);
    expect(_forwardArrow, findsOneWidget);
    final arrow = find
        .ancestor(of: _forwardArrow, matching: find.byType(f.Acrylic))
        .first;
    final cover = tester.getRect(_cover('横3'));
    expect(tester.getSize(arrow), const Size(16, 38));
    expect(tester.getRect(arrow).right, closeTo(cover.right - 1, .01));
    expect(tester.getCenter(arrow).dy, closeTo(cover.center.dy, .01));
    final arrowCenter = tester.getCenter(arrow);
    await mouse.moveTo(arrowCenter);
    await mouse.down(arrowCenter);
    await tester.pump(const Duration(milliseconds: 100));
    final scale = find
        .ancestor(of: _forwardArrow, matching: find.byType(Transform))
        .first;
    expect(tester.widget<Transform>(scale).transform.entry(0, 0), .875);
    await mouse.up();
    await tester.pump();
    expect(position.pixels, 0);
    await tester.pump(const Duration(milliseconds: 125));
    expect(
      position.pixels,
      closeTo(target * const Cubic(.55, .55, 0, 1).transform(.5), .01),
    );
    expect(_backArrow, findsOneWidget);
    expect(_forwardArrow, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 125));
    expect(position.pixels, closeTo(target, .01));
    expect(tester.getRect(_cover('横4')).left, closeTo(left, .01));
    expect(_backArrow, findsOneWidget);
    expect(_forwardArrow, findsOneWidget);

    await tester.tapAt(arrowCenter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(arrowCenter);
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(3 * target, .01));
    position.jumpTo(target + step / 2);
    await tester.pumpAndSettle();
    await tester.tap(_backArrow);
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(step, .01));

    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(_backArrow, findsOneWidget);
    expect(_forwardArrow, findsNothing);
    await mouse.moveTo(const Offset(0, 0));
    await tester.pumpAndSettle();
    expect(_backArrow, findsNothing);
    await mouse.removePointer();
    await app.dispose(tester);
  });

  testWidgets('Fluent 封面行随条目和窗口更新箭头，并遵循减弱动态效果', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final reply = Completer<AppDataResult>();
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('热门', type: 'row')]),
      }),
      size: const Size(600, 800),
      style: AppPlatformStyle.fluent,
      settle: false,
      onData: (_) => reply.future,
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 200));
    await tester.pump();
    expect(_forwardArrow, findsNothing);
    final skeletons = find.byType(SearchItemCardSkeleton);
    expect(skeletons, findsNWidgets(5));
    final skeletonSize = tester.getSize(skeletons.first);
    final skeletonRow = tester.getRect(_rowViewport(0));
    await tester.drag(_rowViewport(0), const Offset(-200, 0));
    expect(_rowPosition(tester).pixels, 0);
    reply.complete(_items('横', count: 6));
    await tester.pumpAndSettle();
    expect(tester.getSize(_card('横0')), skeletonSize);
    expect(tester.getRect(_rowViewport(0)), skeletonRow);
    expect(_forwardArrow, findsOneWidget);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(_cover('横1')));
    await tester.pumpAndSettle();
    expect(_forwardArrow, findsNothing);
    expect(_backArrow, findsNothing);

    tester.view.physicalSize = const Size(600, 800);
    await tester.pumpAndSettle();
    expect(_forwardArrow, findsOneWidget);
    final position = _rowPosition(tester);
    await tester.tap(_forwardArrow);
    expect(position.pixels, position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(_forwardArrow, findsNothing);
    expect(_backArrow, findsOneWidget);
    await mouse.removePointer();
    await app.dispose(tester);
  });

  testWidgets('Fluent 封面行鼠标拖动不打开条目，竖向滚轮仍滚动页面', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _sections([
          _section('横排', type: 'row'),
          _section('网格', type: 'grid', extra: {'limit': 30}),
        ]),
      }),
      size: const Size(600, 480),
      style: AppPlatformStyle.fluent,
      onData: (request) async =>
          _items(_ruleName(request).substring(1), count: 24),
    );
    final position = _rowPosition(tester);
    final start = tester.getCenter(_cover('横排2'));
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(-20, 0));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(100));
    expect(find.byType(SourceAppPage), findsOneWidget);
    expect(find.textContaining('详情/item/'), findsNothing);
    final before = position.pixels;
    final top = tester.getTopLeft(_rowViewport(0)).dy;
    final mouse = TestPointer(2, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(start));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
    await tester.pumpAndSettle();
    expect(position.pixels, before);
    expect(tester.getTopLeft(_rowViewport(0)).dy, lessThan(top));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(before + 100, .01));
    await tester.tapAt(start - const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(find.textContaining('详情/item/'), findsWidgets);
    await app.dispose(tester);
  });

  testWidgets('Fluent 排行显示名次语义，200% 缩放下键盘可移至懒加载的卡片', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final semantics = tester.ensureSemantics();
    final app = await _open(
      tester,
      _app({
        'home': _sections([
          _section('排行', type: 'ranking', extra: {'limit': 100}),
          _section('横排', type: 'row'),
        ]),
      }),
      search: false,
      size: const Size(600, 1000),
      style: AppPlatformStyle.fluent,
      onData: (request) async => _items(
        _ruleName(request) == '/排行' ? '两行也能放下的排行作品标题' : '横',
        count: 100,
      ),
    );
    const prefix = '两行也能放下的排行作品标题';
    expect(_card('${prefix}99'), findsNothing);
    expect(find.bySemanticsLabel('第 1 名，${prefix}0，示例应用'), findsOneWidget);
    expect(find.bySemanticsLabel('1'), findsNothing);
    semantics.dispose();
    Focus.of(tester.element(find.text('${prefix}0'))).requestFocus();
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    void expectFocus(int i) {
      final card = _card('$prefix$i');
      final border = find
          .descendant(of: card, matching: find.byType(f.FocusBorder))
          .first;
      expect(tester.widget<f.FocusBorder>(border).focused, isTrue);
      final rect = tester.getRect(card);
      final viewport = tester.getRect(_rowViewport(0));
      expect(rect.left, greaterThanOrEqualTo(viewport.left - .01));
      expect(rect.right, lessThanOrEqualTo(viewport.right + .01));
      expect(rect.top, closeTo(viewport.top, .01));
      expect(rect.bottom, closeTo(viewport.bottom, .01));
    }

    expectFocus(0);
    for (var i = 1; i <= 8; i++) {
      await tester.sendKeyEvent(
        i == 8 ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.tab,
      );
      await tester.pumpAndSettle();
      expectFocus(i);
    }
    expect(_rowPosition(tester).pixels, greaterThan(0));
    final position = _rowPosition(tester);
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    Focus.of(tester.element(find.text('${prefix}99'))).requestFocus();
    await tester.pumpAndSettle();
    expectFocus(99);
    expect(tester.takeException(), isNull);
    await app.dispose(tester);
  });

  for (final (name, types, cards) in const [
    ('只有一个排行', ['ranking'], false),
    ('多个排行', ['ranking', 'ranking', 'links'], false),
    ('排行与封面行混排', ['row', 'ranking'], true),
  ]) {
    testWidgets('Fluent $name时排行${cards ? '用封面卡片' : '用列表'}，加载前后一致', (
      tester,
    ) async {
      final pending = Completer<void>();
      final app = await _open(
        tester,
        _app({
          'home': _sections([
            for (final (i, type) in types.indexed)
              _section('$type$i', type: type),
          ]),
        }),
        size: _fluentWindowSize,
        style: AppPlatformStyle.fluent,
        settle: false,
        onData: (request) async {
          await pending.future;
          return _ruleName(request).startsWith('/links')
              ? const AppLinksResult([])
              : _items(_ruleName(request).substring(1), count: 2);
        },
      );
      expect(
        find.byType(FluentCoverRow),
        cards ? findsNWidgets(2) : findsNothing,
      );
      pending.complete();
      await tester.pumpAndSettle();
      for (final (i, type) in types.indexed) {
        if (type != 'ranking') continue;
        final title = find.text('$type${i}0');
        expect(title, findsOneWidget);
        expect(
          find.ancestor(of: title, matching: find.byType(SearchItemCard)),
          cards ? findsOneWidget : findsNothing,
        );
        expect(
          find.ancestor(of: title, matching: find.byType(f.ListTile)),
          cards ? findsNothing : findsOneWidget,
        );
      }
      await app.dispose(tester);
    });
  }

  testWidgets('Fluent 封面行切换标签保留位置，切换榜单重置位置', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _sections([
          _section('排行', type: 'ranking', extra: {..._switch, 'limit': 20}),
          _section('横排', type: 'row'),
        ]),
        'browse': _sections([_section('分类作品')]),
      }, secondTab: true),
      size: const Size(600, 800),
      style: AppPlatformStyle.fluent,
      onData: (request) async =>
          _items(request.filters['period'] ?? '作品', count: 20),
    );
    _rowPosition(tester).jumpTo(237);
    await tester.pumpAndSettle();
    await _tap(tester, '分类');
    await _tap(tester, '首页');
    expect(_rowPosition(tester).pixels, 237);
    await _tap(tester, '周榜');
    expect(_rowPosition(tester).pixels, 0);
    expect(_card('week0'), findsOneWidget);
    await _tap(tester, '日榜');
    expect(_rowPosition(tester).pixels, 0);
    await app.dispose(tester);
  });

  for (final style in [AppPlatformStyle.cupertino]) {
    testWidgets('$style 排行保留列表，横排宽 120，grid 保持多行', (tester) async {
      final app = await _open(
        tester,
        _app({
          'home': _sections(
            _coverSections
                .map((section) => _section(section.$1, type: section.$2))
                .toList(),
          ),
        }),
        size: _fluentWindowSize,
        style: style,
        onData: (request) async {
          final name = _ruleName(request).substring(1);
          return _items(name, count: name == '网格' ? 12 : 4);
        },
      );
      expect(tester.getSize(_cover('横排0')).width, 120);
      expect(find.widgetWithText(SearchItemTile, '排行0'), findsOneWidget);
      expect(_card('排行0'), findsNothing);
      expect(find.byType(GridView), findsOneWidget);
      expect(
        tester.getTopLeft(_card('网格11')).dy,
        greaterThan(tester.getTopLeft(_card('网格0')).dy),
      );
      await app.dispose(tester);
    });
  }

  for (final (size, wide) in [
    (const Size(390, 1600), false),
    (const Size(599, 1600), false),
    (const Size(600, 1600), true),
    (_fluentWindowSize, true),
  ]) {
    testWidgets('安卓 ${size.width.toInt()} 宽的排行与网格${wide ? '改为一行' : '为多行'}', (
      tester,
    ) async {
      final app = await _open(
        tester,
        _app({
          'home': _sections(
            _coverSections
                .map((section) => _section(section.$1, type: section.$2))
                .toList(),
          ),
        }),
        size: size,
        style: AppPlatformStyle.material,
        onData: (request) async =>
            _items(_ruleName(request).substring(1), count: 12),
      );
      expect(find.byType(MaterialCoverRow), findsNWidgets(wide ? 3 : 1));
      expect(find.byType(GridView), wide ? findsNothing : findsOneWidget);
      expect(
        find.byType(MaterialRankTile),
        wide ? findsNothing : findsNWidgets(10),
      );
      final row = find.byType(MaterialCoverRow).first;
      final first = tester.getRect(_cover('横排0'));
      final second = tester.getRect(_cover('横排1'));
      final gutter = wide ? 24.0 : 16.0;
      expect(first.left - tester.getRect(row).left, gutter);
      expect(second.left - first.right, closeTo(wide ? 12 : 10, .01));
      if (wide) {
        // 三行的列逐列对齐。
        for (final prefix in ['排行', '网格']) {
          for (final i in [0, 1]) {
            final cover = tester.getRect(_cover('$prefix$i'));
            final reference = tester.getRect(_cover('横排$i'));
            expect(cover.left, closeTo(reference.left, .01));
            expect(cover.width, closeTo(reference.width, .01));
          }
        }
        // 滑到末尾时最后一张对齐内容右边缘。
        await tester.fling(row, const Offset(-3000, 0), 8000);
        await tester.pumpAndSettle();
        await tester.fling(row, const Offset(-3000, 0), 8000);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(row).right - tester.getRect(_cover('横排11')).right,
          closeTo(gutter, .5),
        );
      } else {
        expect(first.width, 104);
        expect(
          tester.getTopLeft(_card('网格11')).dy,
          greaterThan(tester.getTopLeft(_card('网格0')).dy),
        );
      }
      await app.dispose(tester);
    });
  }

  testWidgets('安卓宽屏只有排行或只有网格时不改为一行', (tester) async {
    for (final type in ['ranking', 'grid']) {
      final app = await _open(
        tester,
        _app({
          'home': _sections([_section('唯一', type: type)]),
        }),
        size: _fluentWindowSize,
        style: AppPlatformStyle.material,
        onData: (_) async => _items('条目', count: 12),
      );
      expect(find.byType(MaterialCoverRow), findsNothing);
      expect(
        find.byType(type == 'grid' ? GridView : MaterialRankTile),
        findsWidgets,
      );
      await app.dispose(tester);
    }
  });

  testWidgets('安卓横幅：高度、页点叠在图上，减弱动态效果时不自动翻页', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    for (final (width, height) in [(390.0, 180.0), (700.0, 220.0)]) {
      final app = await _open(
        tester,
        _app({
          'home': _sections([_section('banner', type: 'banner')]),
        }),
        size: Size(width, 900),
        style: AppPlatformStyle.material,
        onData: (_) async => AppBannersResult([
          BannerItem(image: 'https://example.com/1.jpg', title: '横幅一' * 20),
          BannerItem(image: 'https://example.com/2.jpg', title: '横幅二'),
        ]),
      );
      final pages = tester.getRect(find.byType(PageView));
      expect(pages.height, height);
      final dots = tester.getRect(find.byKey(_indicators));
      expect(pages.contains(dots.center), isTrue);
      // 标题再长也不压住页点。
      expect(
        tester.getRect(find.textContaining('横幅一')).right,
        lessThan(dots.left),
      );
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.textContaining('横幅一').hitTestable(), findsOneWidget);
      // 直角描边会被外框的圆角裁断；画板没有描边。
      expect(
        tester
            .widgetList<CoverImage>(find.byType(CoverImage))
            .map((image) => image.outlined),
        everyElement(isFalse),
      );
      expect(tester.takeException(), isNull);
      await app.dispose(tester);
    }
  });

  testWidgets('Fluent sections scroll to the Layer edge', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _sections([
          _section('Row', type: 'row'),
          _section('Grid', type: 'grid', extra: {'limit': 30}),
        ]),
      }),
      onData: (request) async => switch (_ruleName(request)) {
        '/Row' => _items('Row item ', count: 8),
        _ => _items('Grid item ', count: 30),
      },
      size: const Size(1280, 480),
      style: AppPlatformStyle.fluent,
    );
    final rowCard = find.widgetWithText(SearchItemCard, 'Row item 0');
    final gridCard = find.widgetWithText(SearchItemCard, 'Grid item 0');
    _expectFluentScrollEdge(tester, rowCard, firstItemX: 316);
    _expectFluentScrollEdge(tester, gridCard, firstItemX: 316);
    await app.dispose(tester);
  });

  for (final layout in ['grid', 'list']) {
    testWidgets('Fluent $layout feed scrolls to the Layer edge', (
      tester,
    ) async {
      final app = await _open(
        tester,
        _app({
          'home': {
            ..._feed([
              _filter('sort', 'Sort', [_option('Latest', 'latest')]),
            ]),
            'layout': layout,
          },
        }),
        onData: (_) async => _items('Feed item ', count: 42),
        size: _fluentWindowSize,
        style: AppPlatformStyle.fluent,
      );
      final firstItem = find.widgetWithText(
        layout == 'grid' ? SearchItemCard : SearchItemTile,
        'Feed item 0',
      );
      expect(
        find.byType(SearchItemGrid),
        layout == 'grid' ? findsOneWidget : findsNothing,
      );
      _expectFluentScrollEdge(
        tester,
        firstItem,
        firstItemX: layout == 'grid' ? 316 : 304,
      );
      expect(tester.getTopLeft(find.text('Sort')).dx, 316);
      await app.dispose(tester);
    });
  }

  testWidgets('Fluent in-source search scrolls to the Layer edge', (
    tester,
  ) async {
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('Links', type: 'links')]),
      }),
      source: (manifest) => FakeSource(
        manifest,
        onAppData: (_) async => const AppLinksResult([
          LinkItem(title: 'Search books', link: SearchLink('book')),
        ]),
        onSearch: (_, _) async => PageResult(
          items: _items('Search result ', count: 42).items,
          hasMore: false,
        ),
      ),
      size: _fluentWindowSize,
      style: AppPlatformStyle.fluent,
    );
    await _tap(tester, 'Search books');
    _expectFluentScrollEdge(
      tester,
      find.widgetWithText(SearchItemCard, 'Search result 0'),
      firstItemX: 292,
    );
    await app.dispose(tester);
  });

  testWidgets('Fluent 源应用从右滑入分类并保留首页滚动位置', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _feed([]),
        'browse': _sections([_section('分类条目')]),
      }, secondTab: true),
      onData: (request) async => _items(
        _ruleName(request) == '/feed' ? '首页条目' : '分类作品',
        count: _ruleName(request) == '/feed' ? 40 : 1,
      ),
      style: AppPlatformStyle.fluent,
      size: const Size(1200, 900),
    );
    final homeItem = find.text('首页条目0');
    final scrollable = Scrollable.of(tester.element(homeItem)).position;
    scrollable.jumpTo(260);
    await tester.pumpAndSettle();
    expect(scrollable.pixels, 260);
    final visibleHomeItem = find.text(
      tester
          .widget<Text>(find.textContaining('首页条目').hitTestable().first)
          .data!,
    );
    final homePosition = tester.getTopLeft(visibleHomeItem);

    final selector = find.text('分类');
    final title = find.widgetWithText(SourceTitle, '示例应用');
    final stationary = [title, selector].map(tester.getTopLeft).toList();
    await tester.tap(selector);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final result = find.text('分类作品0');
    final entering = tester.getTopLeft(result);
    await tester.pump(const Duration(milliseconds: 300));
    expect(entering - tester.getTopLeft(result), const Offset(200, 0));
    expect([title, selector].map(tester.getTopLeft), stationary);

    await _tap(tester, '首页');
    expect(scrollable.pixels, 260);
    expect(tester.getTopLeft(visibleHomeItem), homePosition);
    await app.dispose(tester);
  });

  testWidgets('Fluent 源首页各分区标题到内容一律 10', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _sections([
          _section('横排区', type: 'row'),
          _section('网格区', type: 'grid'),
          _section('排行区', type: 'ranking'),
        ]),
      }),
      size: const Size(1280, 1600),
      style: AppPlatformStyle.fluent,
      onData: (request) async => _items(switch (_ruleName(request)) {
        '/横排区' => '横',
        '/网格区' => '网',
        _ => '排',
      }, count: 3),
    );
    double gap(String title, String item, Type content) =>
        tester
            .getRect(
              find
                  .ancestor(of: find.text(item), matching: find.byType(content))
                  .last,
            )
            .top -
        tester.getRect(find.text(title)).bottom;
    expect(gap('横排区', '横0', SearchItemCard), 10);
    expect(gap('网格区', '网0', SearchItemCard), 10);
    expect(gap('排行区', '排0', SearchItemCard), 10);
    await app.dispose(tester);
  });

  for (final (type, mixed) in const [
    ('row', false),
    ('grid', false),
    ('grid', true),
    ('list', false),
    ('ranking', false),
    ('ranking', true),
  ]) {
    for (final titled in [true, false]) {
      testWidgets(
        'Fluent ${mixed ? '混排的' : ''}$type 分区${titled ? '有' : '没有'}标题时，切换按钮到内容一律 10',
        (tester) async {
          var pending = Completer<AppDataResult>();
          final section = {..._section('榜单', type: type), ..._switch};
          if (!titled) section.remove('title');
          final app = await _open(
            tester,
            _app({
              'home': _sections([section, if (mixed) _section('其他')]),
            }),
            size: _fluentWindowSize,
            style: AppPlatformStyle.fluent,
            settle: false,
            onData: (request) async =>
                _ruleName(request) == '/榜单' ? pending.future : _items('其他'),
          );
          double gap(Finder content) =>
              tester.getRect(content.first).top -
              tester.getRect(find.widgetWithText(AppChoiceChip, '日榜')).bottom;
          final loaded = mixed || type == 'row' || type == 'grid'
              ? find.widgetWithText(SearchItemCard, '项0')
              : type == 'ranking'
              ? find.byType(AppCard)
              : find.byType(SearchItemTile);
          final skeleton = switch (type) {
            _ when mixed => find.byType(SearchItemCardSkeleton),
            'row' || 'grid' => find.byType(SearchItemCardSkeleton),
            'ranking' => find.byType(AppCard),
            _ => find.byType(SkeletonTile),
          };
          expect(gap(skeleton), 10);

          pending.complete(_items('项', count: 2));
          await tester.pumpAndSettle();
          expect(gap(loaded), 10);

          pending = Completer()..complete(_items('', count: 0));
          await _tap(tester, '周榜');
          expect(gap(find.text('暂无内容')), 10);

          pending = Completer();
          await tester.tap(find.text('日榜'));
          await _frames(tester);
          pending.completeError(
            const SourceException(SourceErrorCode.network, '失败'),
          );
          await tester.pumpAndSettle();
          expect(gap(find.byType(SourceErrorView)), 10);
          await app.dispose(tester);
        },
      );
    }
  }

  for (final otherFails in [false, true]) {
    testWidgets('Fluent 其他分区${otherFails ? '失败' : '为空'}时 grid 切换仍保持封面行尺寸', (
      tester,
    ) async {
      var pending = Completer<AppDataResult>();
      final app = await _open(
        tester,
        _app({
          'home': _sections([
            _section('网格区', type: 'grid', extra: _switch),
            _section('列表区'),
          ]),
        }),
        size: _fluentWindowSize,
        style: AppPlatformStyle.fluent,
        settle: false,
        onData: (request) async {
          if (_ruleName(request) == '/网格区') return pending.future;
          if (otherFails) {
            throw const SourceException(SourceErrorCode.network, '失败');
          }
          return _items('', count: 0);
        },
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.byType(SourceErrorView),
        otherFails ? findsOneWidget : findsNothing,
      );
      expect(find.byType(FluentCoverRow), findsOneWidget);
      final section = find
          .ancestor(
            of: find.byType(FluentCoverRow),
            matching: find.byType(Padding),
          )
          .first;
      final skeleton = find.byType(SkeletonCover).first;
      final height = tester.getSize(section).height;
      final cover = tester.getRect(skeleton);

      void expectLayout(Finder first) {
        final title = tester.getRect(find.text('网格区'));
        final chip = tester.getRect(find.widgetWithText(AppChoiceChip, '日榜'));
        expect(chip.top - title.bottom, 10);
        expect(tester.getRect(first).top - chip.bottom, 10);
        expect(tester.getSize(section).height, height);
        expect(tester.getRect(first), cover);
      }

      expectLayout(skeleton);
      pending.complete(_items('日项', count: 7));
      await tester.pumpAndSettle();
      expectLayout(_cover('日项0'));
      expect(tester.getRect(_cover('日项6')).top, cover.top);
      _rowPosition(tester).jumpTo(240);
      await tester.pumpAndSettle();
      expect(_rowPosition(tester).pixels, greaterThan(0));

      pending = Completer();
      await tester.tap(find.text('周榜'));
      await _frames(tester);
      expect(_selected(tester, '周榜'), isTrue);
      expect(_rowPosition(tester).pixels, 0);
      expectLayout(skeleton);
      pending.complete(_items('周项', count: 7));
      await tester.pumpAndSettle();
      expect(_rowPosition(tester).pixels, 0);
      expectLayout(_cover('周项0'));
      expect(tester.getRect(_cover('周项6')).top, cover.top);
      await app.dispose(tester);
    });
  }

  testWidgets('Fluent 源应用选择栏和单分区排行遵循画板', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('人气排行', type: 'ranking')]),
        'browse': _sections([]),
      }, secondTab: true),
      size: const Size(1280, 800),
      style: AppPlatformStyle.fluent,
      onData: (_) async => AppSearchItemsResult([
        for (var i = 0; i < 4; i++)
          SearchItem(
            id: '/rank/$i',
            title: '排行 $i',
            subtitle: i == 0 ? '作者 · 连载中' : null,
          ),
      ], false),
    );
    final home = find.text('首页');
    final title = find.descendant(
      of: find.byType(SourceAppPage),
      matching: find.text('示例应用'),
    );
    expect(
      tester.getCenter(home).dy - tester.getCenter(title).dy,
      closeTo(43, 0.5),
    );
    expect(
      DefaultTextStyle.of(tester.element(home)).style.fontWeight,
      FontWeight.w600,
    );

    expect(find.byType(SearchItemCard), findsNothing);
    final firstRow = find.widgetWithText(f.ListTile, '排行 0');
    final nextRow = find.widgetWithText(f.ListTile, '排行 1');
    expect(tester.getTopLeft(nextRow).dy - tester.getTopLeft(firstRow).dy, 56);
    final rankCover = find.descendant(
      of: firstRow,
      matching: find.byType(CoverImage),
    );
    expect(tester.getSize(rankCover), const Size(33, 44));
    final clip = find.descendant(
      of: rankCover,
      matching: find.byType(ClipRRect),
    );
    expect(
      tester.widget<ClipRRect>(clip).borderRadius,
      BorderRadius.circular(4),
    );
    final theme = f.FluentTheme.of(tester.element(firstRow));
    TextStyle? style(String label) =>
        tester.widget<Text>(find.text(label)).style;
    expect(style('排行 0')?.fontSize, 14);
    expect(style('作者 · 连载中')?.fontSize, 12);
    expect(style('作者 · 连载中')?.color, theme.resources.textFillColorSecondary);
    for (final number in ['1', '2', '3', '4']) {
      expect(style(number)?.fontSize, 16);
      expect(style(number)?.fontWeight, FontWeight.w700);
      expect(
        style(number)?.color,
        number == '4'
            ? theme.resources.textFillColorSecondary
            : theme.accentColor.defaultBrushFor(theme.brightness),
      );
    }
    await app.dispose(tester);
  });

  testWidgets('Fluent 分类筛选使用紧凑切换按钮和强调色选中态', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _feed([
          _filter('genre', '题材', [
            _option('全部题材', ''),
            _option('冒险', 'adventure'),
          ]),
        ]),
      }),
      style: AppPlatformStyle.fluent,
      size: const Size(1280, 760),
      onData: (_) async => _items('列表'),
    );
    final all = find.widgetWithText(f.ToggleButton, '全部题材');
    final adventure = find.widgetWithText(f.ToggleButton, '冒险');
    final selectedButton = tester.widget<f.Button>(
      find.descendant(of: all, matching: find.byType(f.Button)),
    );
    final theme = f.FluentTheme.of(tester.element(all));
    expect(tester.getSize(all).height, 28);
    expect(tester.getRect(adventure).left - tester.getRect(all).right, 6);
    final name = find.text('题材');
    expect(tester.getSize(name).width, 44);
    // 组名与按钮间距 6（画板）。
    expect(tester.getRect(all).left - tester.getRect(name).right, 6);
    expect(
      tester.widget<Text>(name).style?.color,
      theme.resources.textFillColorSecondary,
    );
    expect(
      selectedButton.style?.padding?.resolve({}),
      const EdgeInsets.symmetric(horizontal: 10),
    );
    expect(
      selectedButton.style?.backgroundColor?.resolve({}),
      theme.accentColor.defaultBrushFor(theme.brightness),
    );
    expect(
      selectedButton.style?.foregroundColor?.resolve({}),
      theme.resources.textOnAccentFillColorPrimary,
    );
    expect(tester.widget<f.ToggleButton>(adventure).checked, isFalse);
    await tester.tap(adventure);
    await tester.pumpAndSettle();
    expect(tester.widget<f.ToggleButton>(adventure).checked, isTrue);
    await app.dispose(tester);
  });

  testWidgets('Fluent 分类筛选的组间距 8，与封面网格相距 18', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': {
          ..._feed([
            _filter('genre', '题材', [_option('全部题材', ''), _option('冒险', 'a')]),
            _filter('state', '状态', [_option('全部状态', ''), _option('连载', 'b')]),
            _filter('sort', '排序', [_option('最新', ''), _option('人气', 'c')]),
          ]),
          'layout': 'grid',
        },
      }),
      style: AppPlatformStyle.fluent,
      size: const Size(1280, 760),
      onData: (_) async => _items('列表'),
    );
    Rect rect(String label) =>
        tester.getRect(find.widgetWithText(f.ToggleButton, label));
    expect(rect('全部状态').top - rect('全部题材').bottom, 8);
    expect(rect('最新').top - rect('全部状态').bottom, 8);
    final card = find.ancestor(
      of: find.text('列表0'),
      matching: find.byType(SearchItemCard),
    );
    expect(tester.getRect(card.first).top - rect('最新').bottom, 18);
    await app.dispose(tester);
  });

  testWidgets('Fluent 放不下的筛选行可用鼠标横向拖动，竖向滚轮仍交给整页', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _feed([
          _filter('year', '年份', [
            _option('全部年份', ''),
            for (var year = 2026; year > 1990; year--)
              _option('$year', '$year'),
          ]),
        ]),
      }),
      style: AppPlatformStyle.fluent,
      size: const Size(1280, 760),
      onData: (_) async => _items('列表'),
    );
    final first = find.widgetWithText(f.ToggleButton, '全部年份');
    final last = find.widgetWithText(f.ToggleButton, '1991');
    final row = find
        .ancestor(of: first, matching: find.byType(Scrollable))
        .first;
    // 这一行不显示滚动条。
    expect(
      find.ancestor(of: row, matching: find.byType(f.Scrollbar)),
      findsNothing,
    );
    final viewport = tester.getRect(row);
    expect(tester.getRect(last).left, greaterThan(viewport.right));
    final start = tester.getRect(first).left;

    // 竖向滚轮不截走：这一行不横向移动。
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(tester.getCenter(first)));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
    await tester.pumpAndSettle();
    expect(tester.getRect(first).left, closeTo(start, .5));

    // 鼠标按住向左拖动，这一行跟着滑动。
    final gesture = await tester.startGesture(
      tester.getCenter(first),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(-20, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(first).left, lessThan(start - 300));
    expect(tester.widget<f.ToggleButton>(first).checked, isTrue);
    await app.dispose(tester);
  });

  for (final wide in [false, true]) {
    testWidgets('${wide ? '宽屏' : '窄屏'}组合筛选、展开三层并立即重新请求', (tester) async {
      final requests = <AppDataRequest>[];
      final app = await _open(
        tester,
        _app({
          'home': _feed([
            _filter('genre', '题材', [
              _option('全部题材', ''),
              _option('冒险', 'adventure', [
                _option('地域', 'area', [
                  _option('海岛', 'island'),
                  _option('沙漠', 'desert'),
                ]),
              ]),
            ]),
            _filter('status', '状态', [
              _option('全部状态', ''),
              _option('连载', 'ongoing'),
            ]),
            _filter('language', '语言', [_option('全部语言', '')]),
            _filter('sort', '排序', [_option('最新', 'new'), _option('热门', 'hot')]),
          ]),
          'browse': _sections([_section('分类内容')]),
        }, secondTab: true),
        size: Size(wide ? 920 : 390, 760),
        onData: (request) async {
          requests.add(request);
          return _items('列表');
        },
      );
      expect(find.text('海岛'), findsNothing);
      await _tap(tester, '冒险');
      expect(_selected(tester, '地域'), isTrue);
      expect(_selected(tester, '海岛'), isTrue);
      expect(requests.last.filters['genre'], 'island');
      await _tap(tester, '沙漠');
      await _tap(tester, '连载');
      if (wide) {
        expect(find.text('更多筛选'), findsNothing);
      } else {
        expect(find.text('热门'), findsNothing);
        await _tap(tester, '更多筛选');
        expect(find.text('分类').hitTestable(), findsNothing);
      }
      await _tap(tester, '热门');
      expect(requests.last.filters, {
        'genre': 'desert',
        'status': 'ongoing',
        'language': '',
        'sort': 'hot',
      });
      expect(requests.map((call) => call.page), [1, 1, 1, 1, 1]);
      if (!wide) {
        await tester.tap(findTooltip('关闭'));
        await tester.pumpAndSettle();
        expect(find.text('更多筛选 · 1'), findsOneWidget);
        await _tap(tester, '分类');
        expect(find.text('分类内容'), findsOneWidget);
        expect(find.text('更多筛选 · 1'), findsNothing);
      }
      await app.dispose(tester);
    });
  }

  testWidgets('更多筛选面板在源更新重建页面后关闭', (tester) async {
    final structure = _app({
      'home': _feed([
        _filter('one', '第一组', [_option('甲', '')]),
        _filter('two', '第二组', [_option('乙', '')]),
        _filter('three', '第三组', [_option('丙', '')]),
        _filter('sort', '排序', [_option('最新', ''), _option('热门', 'hot')]),
      ]),
    });
    final requests = <AppDataRequest>[];
    final app = await _open(
      tester,
      structure,
      onData: (request) async {
        requests.add(request);
        return _items('列表');
      },
    );
    await _tap(tester, '更多筛选');
    final staleSelect = tester
        .widget<AppChoiceChip>(find.widgetWithText(AppChoiceChip, '热门'))
        .onSelected!;
    await app.install(tester, [_manifest(structure, version: '2.0.0')]);
    await tester.pumpAndSettle();
    expect(find.text('热门'), findsNothing);
    expect(findTooltip('关闭'), findsNothing);
    expect(find.text('更多筛选').hitTestable(), findsOneWidget);
    staleSelect(true);
    await tester.pumpAndSettle();
    expect(requests.map((call) => call.filters['sort']), ['', '']);
    await app.dispose(tester);
  });

  testWidgets('筛选改动取消旧调用及排队请求，过时结果不会显示', (tester) async {
    final pending = <Completer<AppDataResult>>[];
    final tickets = <SourceCallTicket>[];
    final values = <String>[];
    final app = await _open(
      tester,
      _app({
        'home': _feed([
          _filter('kind', '类型', [
            _option('甲类', 'a'),
            _option('乙类', 'b'),
            _option('丙类', 'c'),
          ]),
        ]),
      }),
      settle: false,
      onData: (request) {
        values.add(request.filters['kind']!);
        tickets.add(SourceCallTicket.current!);
        final done = Completer<AppDataResult>();
        pending.add(done);
        return done.future;
      },
    );
    for (final label in ['乙类', '甲类', '丙类']) {
      await tester.tap(find.text(label));
      await _frames(tester);
    }
    expect(values, ['a', 'b']);
    expect(tickets.every((ticket) => ticket.cancelled), isTrue);
    pending[0].complete(_items('过时'));
    await _frames(tester);
    expect(values, ['a', 'b', 'c']);
    pending[2].complete(_items('当前'));
    pending[1].complete(_items('过时'));
    await tester.pumpAndSettle();
    expect(find.text('当前0'), findsOneWidget);
    expect(find.text('过时0'), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('动态选项共用两个名额，全部结束才加载，失败可重试且空组隐藏', (tester) async {
    final pending = <String, Completer<AppDataResult>>{};
    final requests = <AppDataRequest>[];
    final app = await _open(
      tester,
      _app({
        'home': _feed(
          [
            _filter('status', '状态', [_option('全部状态', '')]),
            _dynamic('tag', '标签', initial: 'hot'),
            _dynamic('region', '地区'),
            _dynamic('empty', '空组'),
          ],
          params: ['id'],
        ),
      }),
      location: SourceHomeRoutes.path(_id, tab: 'home', params: {'id': '42'}),
      settle: false,
      onData: (request) {
        requests.add(request);
        final name = _ruleName(request);
        if (name == '/feed') return Future.value(_items('列表'));
        if (name == '/region' && pending.containsKey(name)) {
          return Future.value(
            AppFilterOptionsResult([FilterOption(name: '区域甲', value: 'one')]),
          );
        }
        return (pending[name] = Completer<AppDataResult>()).future;
      },
    );
    expect(pending.keys, ['/tag', '/region']);
    expect(requests.every((call) => call.params['id'] == '42'), isTrue);
    expect(requests.first.filters, {'status': ''});
    pending['/tag']!.complete(
      AppFilterOptionsResult([
        FilterOption(name: '最新', value: 'new'),
        FilterOption(name: '热门', value: 'hot'),
      ]),
    );
    await _frames(tester);
    expect(pending.keys, ['/tag', '/region', '/empty']);
    pending['/region']!.completeError(
      const SourceException(SourceErrorCode.network),
    );
    await _frames(tester);
    expect(requests.map(_ruleName), ['/tag', '/region', '/empty']);
    pending['/empty']!.complete(const AppFilterOptionsResult([]));
    await tester.pumpAndSettle();
    expect(_selected(tester, '热门'), isTrue);
    expect(find.text('空组'), findsNothing);
    expect(find.text('更多筛选'), findsNothing);
    expect(requests.last.filters, {
      'status': '',
      'tag': 'hot',
      'region': '',
      'empty': '',
    });
    expect(find.text('列表0'), findsOneWidget);
    await _tap(tester, '重试');
    expect(_selected(tester, '区域甲'), isTrue);
    expect(requests.last.page, 1);
    expect(requests.last.filters['region'], 'one');
    await app.dispose(tester);
  });

  testWidgets('改静态筛选取消旧动态选项并在新选项结束后加载，改动态筛选只加载列表', (tester) async {
    final requests = <AppDataRequest>[];
    final options = <Completer<AppDataResult>>[];
    final tickets = <SourceCallTicket>[];
    final app = await _open(
      tester,
      _app({
        'home': _feed([
          _filter('status', '状态', [
            _option('全部状态', ''),
            _option('连载', 'ongoing'),
          ]),
          _dynamic('tag', '标签'),
        ]),
      }),
      settle: false,
      onData: (request) {
        requests.add(request);
        if (_ruleName(request) == '/feed') return Future.value(_items('列表'));
        tickets.add(SourceCallTicket.current!);
        final done = Completer<AppDataResult>();
        options.add(done);
        return done.future;
      },
    );
    expect(requests.single.filters, {'status': ''});
    await tester.tap(find.text('连载'));
    await _frames(tester);
    expect(tickets.first.cancelled, isTrue);
    expect(requests.map(_ruleName), ['/tag', '/tag']);
    expect(requests.last.filters, {'status': 'ongoing'});
    options.first.complete(
      AppFilterOptionsResult([FilterOption(name: '旧选项', value: 'old')]),
    );
    await _frames(tester);
    expect(find.text('旧选项'), findsNothing);
    expect(requests.map(_ruleName), ['/tag', '/tag']);
    options.last.complete(
      AppFilterOptionsResult([
        FilterOption(name: '热门', value: 'hot'),
        FilterOption(name: '最新', value: 'new'),
      ]),
    );
    await tester.pumpAndSettle();
    expect(requests.map(_ruleName), ['/tag', '/tag', '/feed']);
    expect(requests.last.page, 1);
    expect(requests.last.filters, {'status': 'ongoing', 'tag': 'hot'});
    await _tap(tester, '最新');
    expect(requests.map(_ruleName), ['/tag', '/tag', '/feed', '/feed']);
    expect(requests.last.page, 1);
    expect(requests.last.filters, {'status': 'ongoing', 'tag': 'new'});
    expect(find.text('旧选项'), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('动态选项超时显示重试并以空值加载列表', (tester) async {
    final pending = Completer<AppDataResult>();
    late SourceCallTicket ticket;
    final requests = <AppDataRequest>[];
    final app = await _open(
      tester,
      _app({
        'home': _feed([_dynamic('tag', '标签')]),
      }),
      overrides: [
        exploreTimeoutProvider.overrideWithValue(
          const Duration(milliseconds: 20),
        ),
      ],
      onData: (request) {
        requests.add(request);
        if (_ruleName(request) == '/feed') return Future.value(_items('列表'));
        ticket = SourceCallTicket.current!;
        return pending.future;
      },
    );
    expect(ticket.cancelled, isTrue);
    expect(find.widgetWithText(TextButton, '重试'), findsOneWidget);
    expect(find.text('列表0'), findsOneWidget);
    expect(requests.map(_ruleName), ['/tag', '/feed']);
    expect(requests.last.filters, {'tag': ''});
    pending.complete(
      AppFilterOptionsResult([FilterOption(name: '迟到选项', value: 'late')]),
    );
    await tester.pumpAndSettle();
    expect(find.text('迟到选项'), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('离开页面取消动态选项与排队调用', (tester) async {
    final tickets = <SourceCallTicket>[];
    final requests = <String>[];
    final app = await _open(
      tester,
      _app({
        'home': _feed([
          _dynamic('one', '一'),
          _dynamic('two', '二'),
          _dynamic('three', '三'),
        ]),
      }),
      settle: false,
      onData: (request) {
        requests.add(_ruleName(request));
        final ticket = SourceCallTicket.current!;
        tickets.add(ticket);
        final done = Completer<AppDataResult>();
        ticket.onCancel(
          () => done.completeError(const SourceCallCancelledException()),
        );
        return done.future;
      },
    );
    expect(requests, ['/one', '/two']);
    // 等进入源应用的转场结束：转场中跳回导航外壳会让旧外壳与新外壳同时持有同一个 GlobalKey。
    await tester.pump(const Duration(seconds: 1));
    app.router.go('/sources');
    await tester.pumpAndSettle();
    expect(tickets.every((ticket) => ticket.cancelled), isTrue);
    expect(requests, ['/one', '/two']);
    await app.dispose(tester);
  });

  testWidgets('刷新动态选项，保留有效值并对已移除选项回落到 default', (tester) async {
    final requests = <AppDataRequest>[];
    var fetches = 0;
    final app = await _open(
      tester,
      _app({
        'home': _feed([
          _filter('status', '状态', [
            _option('全部状态', ''),
            _option('连载', 'ongoing'),
          ]),
          _dynamic('tag', '标签', initial: 'hot'),
        ]),
      }),
      onData: (request) async {
        requests.add(request);
        if (_ruleName(request) == '/feed') return _items('列表');
        return AppFilterOptionsResult([
          FilterOption(name: '热门', value: 'hot'),
          if (++fetches < 4) FilterOption(name: '最新', value: 'new'),
        ]);
      },
    );
    await _tap(tester, '最新');
    await _tap(tester, '连载');
    await _refresh(tester);
    expect(_selected(tester, '最新'), isTrue);
    expect(requests[requests.length - 2].filters, {'status': 'ongoing'});
    expect(requests.last.filters, {'status': 'ongoing', 'tag': 'new'});
    await tester.drag(find.byType(RefreshIndicator), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(fetches, 4);
    expect(_selected(tester, '热门'), isTrue);
    expect(_selected(tester, '连载'), isTrue);
    expect(requests.last.filters, {'status': 'ongoing', 'tag': 'hot'});
    await app.dispose(tester);
  });

  testWidgets('标签保存与恢复，失效标签回退，显式标签及参数优先', (tester) async {
    final calls = <AppDataRequest>[];
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('main')]),
        'browse': _feed(
          [
            _filter('sort', '排序', [
              _option('最新', 'new'),
              _option('热门', 'hot'),
            ], initial: 'hot'),
          ],
          params: ['id'],
        ),
      }, secondTab: true),
      preferences: ExplorePreferences().withTab(_id, 'missing'),
      onData: (request) async {
        calls.add(request);
        return _items(_ruleName(request));
      },
    );
    expect(find.text('/main0'), findsOneWidget);
    final openedAt = app.explorePreferences.value.recent.single.openedAt;
    await _tap(tester, '分类');
    expect(app.explorePreferences.value.tabOf(_id), 'browse');
    expect(app.explorePreferences.value.recent.single.openedAt, openedAt);
    app.router.go('/sources');
    await tester.pumpAndSettle();
    app.router.go(SourceHomeRoutes.path(_id));
    await tester.pumpAndSettle();
    expect(find.text('/feed0'), findsOneWidget);
    app.router.go(SourceHomeRoutes.path(_id, tab: 'home'));
    await tester.pumpAndSettle();
    expect(find.text('/main0'), findsOneWidget);
    const id = '带参数 /?#&%';
    for (final (value, expected) in [('new', 'new'), ('missing', 'hot')]) {
      app.router.go(
        SourceHomeRoutes.path(
          _id,
          tab: 'browse',
          params: {'id': id, 'sort': value, 'unknown': '丢弃'},
        ),
      );
      await tester.pumpAndSettle();
      expect(calls.last.params, {'id': id});
      expect(calls.last.filters, {'sort': expected});
    }
    await app.dispose(tester);
  });

  testWidgets('根路由读取初始搜索关键词并直接搜索', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('main')]),
      }),
      location: SourceHomeRoutes.path(_id, search: '关键词 & 甲'),
      source: (manifest) => FakeSource(
        manifest,
        onSearch: (keyword, _) async => PageResult(
          items: [SearchItem(id: '/found', title: keyword)],
          hasMore: false,
        ),
      ),
    );
    expect(find.byKey(_search), findsOneWidget);
    expect(app.factory.created.single.searches, [('关键词 & 甲', 1)]);
    await app.dispose(tester);
  });

  testWidgets('多个标签引用同一页时恢复首次出现的标签', (tester) async {
    final structure = _app({
      'home': _sections([_section('home')]),
      'browse': _sections([_section('browse')]),
    }, secondTab: true);
    structure['tabs'] = [
      ...structure['tabs'] as List,
      {'page': 'browse', 'title': '另一个分类', 'icon': 'list'},
    ];
    final app = await _open(
      tester,
      structure,
      preferences: ExplorePreferences().withTab(_id, 'browse'),
      onData: (request) async => _items(_ruleName(request)),
    );
    expect(
      tester
          .widget<AppNavigationBar>(find.byType(AppNavigationBar))
          .selectedIndex,
      1,
    );
    expect(find.text('/browse0'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('筛选栏与条目共用同一个纵向滚动视图', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _feed([
          _filter('status', '状态', [_option('全部状态', '')]),
        ]),
      }),
      onData: (_) async => _items('列表', count: 30),
    );
    final header = find.widgetWithText(AppChoiceChip, '全部状态');
    final scrollView = find.byType(CustomScrollView);
    expect(find.descendant(of: scrollView, matching: header), findsOneWidget);
    await tester.drag(scrollView, const Offset(0, -550));
    await tester.pumpAndSettle();
    expect(header.hitTestable(), findsNothing);
    await app.dispose(tester);
  });

  for (final (label, structure) in <(String, Object?)>[
    ('没有 app', null),
    ('版本过高', {'version': 100}),
    ('结构不合法', {'version': 1, 'tabs': [], 'pages': {}}),
  ]) {
    testWidgets('$label 时回退为源主页', (tester) async {
      final app = await _open(tester, structure);
      expect(find.byType(SourceHomePage), findsOneWidget);
      expect(find.byType(SourceAppPage), findsNothing);
      expect(find.byKey(_search), findsOneWidget);
      await app.dispose(tester);
    });
  }

  for (final wide in [false, true]) {
    testWidgets('${wide ? '宽屏顶部标签' : '窄屏底栏'}按需加载标签并保留结果', (tester) async {
      final calls = <String>[];
      final app = await _open(
        tester,
        _app({
          'home': _sections([_section('first')]),
          'browse': _sections([_section('second')]),
        }, secondTab: true),
        onData: (request) async {
          calls.add(_ruleName(request));
          return _items(_ruleName(request));
        },
        size: Size(wide ? 920 : 390, 760),
      );
      expect(find.byType(SourceAppPage), findsOneWidget);
      expect(
        find.byType(AppNavigationBar),
        wide ? findsNothing : findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('source-app-top-tabs')),
        wide ? findsOneWidget : findsNothing,
      );
      expect(calls, ['/first']);
      expect(app.explorePreferences.value.recent.single.sourceId, _id);
      await _tap(tester, '分类');
      expect(calls, ['/first', '/second']);
      expect(find.text('/second0'), findsOneWidget);
      await _tap(tester, '首页');
      expect(calls, ['/first', '/second']);
      expect(find.text('/first0'), findsOneWidget);
      await app.dispose(tester);
    });
  }

  for (final closeUpper in [false, true]) {
    testWidgets(closeUpper ? '关闭上层源应用会话只取消该会话的调用' : '详情标签打开同源新会话后仍共用两个调用名额', (
      tester,
    ) async {
      final pending = <String, Completer<AppDataResult>>{};
      final tickets = <String, SourceCallTicket>{};
      var running = 0;
      var peak = 0;
      final app = await _open(
        tester,
        _app({
          'home': _sections([
            _section('entry', type: 'links'),
            _section('lower-one'),
            _section('lower-two'),
          ]),
          'browse': _sections([_section('upper-one'), _section('upper-two')]),
        }, secondTab: true),
        settle: false,
        source: (manifest) => FakeSource(
          manifest,
          onDetail: (id) async => Detail(
            id: id,
            title: '详情',
            links: [LinkItem(title: '分类入口', link: PageLink('browse'))],
          ),
          onAppData: (request) async {
            peak = max(peak, ++running);
            final name = _ruleName(request);
            try {
              if (name == '/entry') {
                return const AppLinksResult([
                  LinkItem(title: '详情入口', link: ItemLink('/one')),
                ]);
              }
              tickets[name] = SourceCallTicket.current!;
              final done = pending[name] = Completer<AppDataResult>();
              return await done.future;
            } finally {
              running--;
            }
          },
        ),
      );
      expect(pending.keys, ['/lower-one', '/lower-two']);
      await tester.tap(find.text('详情入口'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppActionChip, '分类入口'));
      await _frames(tester);
      expect(find.byType(SourceAppPage), findsOneWidget);
      expect(pending.keys, ['/lower-one', '/lower-two']);

      pending['/lower-one']!.complete(_items('下层一'));
      await _frames(tester);
      expect(pending.keys, ['/lower-one', '/lower-two', '/upper-one']);
      if (closeUpper) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(tickets['/lower-two']!.cancelled, isFalse);
        expect(tickets['/upper-one']!.cancelled, isTrue);
        pending['/lower-two']!.complete(_items('下层二'));
        pending['/upper-one']!.complete(_items('上层一'));
        await tester.pumpAndSettle();
        expect(pending.containsKey('/upper-two'), isFalse);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('下层二0'), findsOneWidget);
      } else {
        pending['/lower-two']!.complete(_items('下层二'));
        await _frames(tester);
        expect(pending.keys, [
          '/lower-one',
          '/lower-two',
          '/upper-one',
          '/upper-two',
        ]);
        pending['/upper-one']!.complete(_items('上层一'));
        pending['/upper-two']!.complete(_items('上层二'));
        await tester.pumpAndSettle();
        expect(find.text('上层一0'), findsOneWidget);
      }
      expect(peak, 2);
      await app.dispose(tester);
    });
  }

  testWidgets('整个应用最多两个调用，出队时当前标签优先', (tester) async {
    final calls = <String>[];
    final pending = <String, Completer<AppDataResult>>{};
    final app = await _open(
      tester,
      _app({
        'home': _sections([
          _section('one'),
          _section('two'),
          _section('three'),
        ]),
        'browse': _sections([_section('four')]),
      }, secondTab: true),
      settle: false,
      onData: (request) {
        final name = _ruleName(request);
        calls.add(name);
        return (pending[name] = Completer<AppDataResult>()).future;
      },
    );
    expect(calls, ['/one', '/two']);
    await tester.tap(find.text('分类'));
    await _frames(tester);
    expect(calls, ['/one', '/two']);
    pending['/one']!.complete(_items('一'));
    await _frames(tester);
    expect(calls, ['/one', '/two', '/four']);
    pending['/two']!.complete(_items('二'));
    pending['/four']!.complete(_items('四'));
    await tester.pumpAndSettle();
    expect(calls, ['/one', '/two', '/four']);
    await tester.tap(find.text('首页'));
    await _frames(tester);
    expect(calls, ['/one', '/two', '/four', '/three']);
    pending['/three']!.complete(_items('三'));
    await tester.pumpAndSettle();
    await app.dispose(tester);
  });

  testWidgets('视口及一屏预取范围外的分区滚入后才请求，刷新会请求全部', (tester) async {
    final calls = <String>[];
    final app = await _open(
      tester,
      _app({
        'home': _sections([for (var i = 0; i < 12; i++) _section('part$i')]),
      }),
      size: const Size(390, 480),
      onData: (request) async {
        calls.add(_ruleName(request));
        return _items(_ruleName(request), count: 6);
      },
    );
    expect(find.byType(AppNavigationRail), findsNothing);
    expect(find.byType(AppNavigationBar), findsNothing);
    expect(calls.first, '/part0');
    expect(calls, isNot(contains('/part11')));
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(calls, contains('/part11'));

    calls.clear();
    await _refresh(tester);
    expect(calls, [for (var i = 0; i < 12; i++) '/part$i']);

    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    calls.clear();
    await tester.drag(find.byType(RefreshIndicator), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(calls, [for (var i = 0; i < 12; i++) '/part$i']);
    await app.dispose(tester);
  });

  testWidgets('切换分区取消旧票据，旧结果不能覆盖新值', (tester) async {
    final old = Completer<AppDataResult>();
    final filters = <Map<String, String>>[];
    SourceCallTicket? oldTicket;
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('switch', extra: _switch)]),
      }),
      settle: false,
      onData: (request) async {
        filters.add(request.filters);
        if (request.filters['period'] == 'day') {
          oldTicket = SourceCallTicket.current;
          return old.future;
        }
        return _items('新结果');
      },
    );
    expect(
      tester
          .widget<AppChoiceChip>(find.widgetWithText(AppChoiceChip, '日榜'))
          .selected,
      isTrue,
    );
    expect(oldTicket?.cancelled, isFalse);
    await _tap(tester, '周榜');
    expect(oldTicket?.cancelled, isTrue);
    expect(filters, [
      {'period': 'day'},
      {'period': 'week'},
    ]);
    expect(find.text('新结果0'), findsOneWidget);
    old.complete(_items('旧结果'));
    await tester.pumpAndSettle();
    expect(find.text('旧结果0'), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('忽略取消的源：被取消的调用结束前仍占名额，同时最多 2 个', (tester) async {
    final pending = <Completer<AppDataResult>>[];
    var active = 0;
    var maxActive = 0;
    final filters = <String?>[];
    final app = await _open(
      tester,
      _app({
        'home': _sections([
          _section('switch', extra: _switch),
          _section('other'),
        ]),
      }),
      settle: false,
      onData: (request) async {
        filters.add(request.filters['period']);
        maxActive = max(maxActive, ++active);
        final done = Completer<AppDataResult>();
        pending.add(done);
        // 不读取票据：如声明式源进行中的 HTTP 请求。
        try {
          return await done.future;
        } finally {
          active--;
        }
      },
    );
    expect(pending, hasLength(2));
    for (final label in ['周榜', '日榜', '周榜']) {
      await tester.tap(find.text(label));
      await _frames(tester);
    }
    expect(pending, hasLength(2));
    expect(maxActive, 2);

    pending.first.complete(_items('旧'));
    await _frames(tester);
    expect(pending, hasLength(3));
    expect(filters.last, 'week');
    expect(maxActive, 2);
    for (final done in pending.skip(1)) {
      done.complete(_items('完成'));
    }
    await tester.pumpAndSettle();
    expect(find.text('旧0'), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('分区调用超时后显示错误，重试可恢复', (tester) async {
    var attempts = 0;
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('slow')]),
      }),
      settle: false,
      overrides: [
        exploreTimeoutProvider.overrideWithValue(const Duration(seconds: 1)),
      ],
      onData: (request) async {
        if (attempts++ > 0) return _items('恢复');
        final done = Completer<AppDataResult>();
        SourceCallTicket.current!.onCancel(
          () => done.completeError(const SourceCallCancelledException()),
        );
        return done.future;
      },
    );
    await tester.pump(const Duration(seconds: 2));
    await _frames(tester);
    expect(find.byType(SourceErrorView), findsOneWidget);
    await _tap(tester, '重试');
    expect(find.text('恢复0'), findsOneWidget);
    expect(attempts, 2);
    await app.dispose(tester);
  });

  testWidgets('手工构造的子页路由：参数超长时整个跳转无效，页面不带参数打开', (tester) async {
    final params = <Map<String, String>>[];
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('home')]),
        'author': _sections(
          [_section('works')],
          {
            'title': '作者{{param.title}}',
            'params': ['id', 'title'],
          },
        ),
      }),
      location: SourceHomeRoutes.page(
        _id,
        'author',
        params: {'id': 'x' * 1025, 'title': '甲', 'other': 'y'},
      ),
      onData: (request) async {
        params.add(request.params);
        return _items(_ruleName(request));
      },
    );
    expect(find.byType(SourceAppSubpage), findsOneWidget);
    expect(find.text('作者'), findsOneWidget);
    expect(params.last, isEmpty);
    await app.dispose(tester);
  });

  testWidgets('子页面出栈与退出应用都会取消票据和排队', (tester) async {
    final running = <String, SourceCallTicket>{};
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('links', type: 'links'), _section('root')]),
        'sub': _sections([_section('child'), _section('queued')]),
      }),
      settle: false,
      onData: (request) async {
        final name = _ruleName(request);
        if (name == '/links') {
          return AppLinksResult([
            LinkItem(title: '打开子页', link: PageLink('sub')),
          ]);
        }
        // 与脚本源一样响应取消。
        final ticket = running[name] = SourceCallTicket.current!;
        final done = Completer<AppDataResult>();
        ticket.onCancel(
          () => done.completeError(const SourceCallCancelledException()),
        );
        return done.future;
      },
    );
    await tester.tap(find.text('打开子页'));
    await _frames(tester);
    expect(running.keys, ['/root', '/child']);
    await tester.binding.handlePopRoute();
    await _frames(tester);
    expect(running['/child']!.cancelled, isTrue);
    expect(running['/root']!.cancelled, isFalse);
    expect(running.keys, isNot(contains('/queued')));
    app.router.go('/sources');
    await tester.pumpAndSettle();
    expect(running['/root']!.cancelled, isTrue);
    await app.dispose(tester);
  });

  testWidgets('六种分区渲染组件，隐藏空分区并保留切换项', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _sections([
          for (final type in [
            'links',
            'ranking',
            'list',
            'row',
            'grid',
            'banner',
          ])
            _section(
              type,
              type: type,
              extra: type == 'grid' ? {'limit': 1} : {},
            ),
          _section('隐藏分区'),
          _section('空榜单', extra: _switch),
        ]),
      }),
      size: const Size(590, 1500),
      onData: (request) async => switch (_ruleName(request)) {
        '/banner' => AppBannersResult([
          BannerItem(
            image: 'https://example.com/one.jpg',
            title: '横幅一',
            subtitle: '横幅说明',
          ),
          BannerItem(image: 'https://example.com/two.jpg', title: '横幅二'),
        ]),
        '/links' => const AppLinksResult([
          LinkItem(title: '题材', link: SearchLink('题材')),
        ]),
        '/隐藏分区' || '/空榜单' => const AppSearchItemsResult([], false),
        '/grid' => _items('网格', count: 2),
        final name => _items(name),
      },
    );
    expect(find.widgetWithText(AppActionChip, '题材'), findsOneWidget);
    expect(find.widgetWithText(MaterialRankTile, '/ranking0'), findsOneWidget);
    final rank = tester.widget<Text>(find.text('1'));
    expect(
      rank.style?.color,
      Theme.of(tester.element(find.text('1'))).colorScheme.primary,
    );
    expect(find.widgetWithText(SearchItemTile, '/list0'), findsOneWidget);
    expect(find.widgetWithText(SearchItemCard, '/row0'), findsOneWidget);
    expect(find.widgetWithText(SearchItemCard, '网格0'), findsOneWidget);
    expect(find.text('网格1'), findsNothing);
    expect(find.text('横幅一'), findsOneWidget);
    expect(find.text('横幅说明'), findsOneWidget);
    expect(tester.widget<Row>(find.byKey(_indicators)).children, hasLength(2));
    expect(find.text('隐藏分区'), findsNothing);
    expect(find.text('空榜单'), findsOneWidget);
    expect(find.text('暂无内容'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('横幅二'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('分区重试只重试自身，验证后重试当前页所有错误', (tester) async {
    final attempts = <String, int>{};
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('one'), _section('two'), _section('ok')]),
      }),
      onData: (request) async {
        final name = _ruleName(request);
        final count = attempts.update(
          name,
          (value) => value + 1,
          ifAbsent: () => 1,
        );
        if (name == '/one' && count < 3) {
          throw const SourceException(SourceErrorCode.challenge);
        }
        if (name == '/two' && count == 1) {
          throw const SourceException(SourceErrorCode.network);
        }
        return _items(name);
      },
    );
    final errors = find.byType(SourceErrorView);
    expect(errors, findsNWidgets(2));
    expect(tester.widget<SourceErrorView>(errors.first).compact, isTrue);
    await tester.tap(
      find.descendant(of: errors.first, matching: find.text('重试')),
    );
    await tester.pumpAndSettle();
    expect(attempts, {'/one': 2, '/two': 1, '/ok': 1});

    await _tap(tester, '打开验证页');
    expect(app.verification.calls, [_id]);
    expect(attempts, {'/one': 3, '/two': 2, '/ok': 1});
    expect(find.byType(SourceErrorView), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('全部分区遇到同一验证错误时显示整页错误', (tester) async {
    var verified = false;
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('one'), _section('two')]),
      }),
      onData: (request) async {
        if (!verified) {
          throw const SourceException(SourceErrorCode.loginRequired);
        }
        return _items('恢复${_ruleName(request)}');
      },
    );
    final error = find.byType(SourceErrorView);
    expect(error, findsOneWidget);
    expect(tester.widget<SourceErrorView>(error).compact, isFalse);
    verified = true;
    await _tap(tester, '打开验证页');
    expect(find.text('恢复/one0'), findsOneWidget);
    expect(find.text('恢复/two0'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('条目跳转优先，子页参数编码并过滤，标签跳转带上新参数', (tester) async {
    const token = '斜线/?#& %';
    final calls = <List<Object>>[];
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('entry')]),
        'browse': _sections(
          [_section('tab')],
          {
            'params': ['genre'],
          },
        ),
        'author': _sections(
          [_section('actions', type: 'links')],
          {
            'title': '作者 {{param.title}}',
            'params': ['title', 'id'],
          },
        ),
      }, secondTab: true),
      onData: (request) async {
        final name = _ruleName(request);
        calls.add([name, request.params]);
        return switch (name) {
          '/entry' => AppSearchItemsResult([
            SearchItem(
              id: '/would-open-detail',
              title: '进入作者',
              link: PageLink('author', params: {'id': token, 'title': '<示例>'}),
            ),
          ], false),
          '/actions' => AppLinksResult([
            LinkItem(
              title: '返回到分类',
              link: PageLink('browse', params: {'genre': '冒险'}),
            ),
          ]),
          _ => _items(request.params['genre'] ?? '默认分类'),
        };
      },
    );

    await _tap(tester, '进入作者');
    expect(app.factory.created.single.details, isEmpty);
    final routeWidget = tester.widget<SourceAppSubpage>(
      find.byType(SourceAppSubpage),
    );
    expect(routeWidget.query, {'id': token, 'title': '<示例>'});
    final encoded = SourceHomeRoutes.page(
      _id,
      'author',
      params: routeWidget.query,
    );
    expect(encoded, contains('%2F%3F%23%26'));
    expect(Uri.parse(encoded).queryParameters, routeWidget.query);
    expect(find.text('作者 <示例>'), findsOneWidget);

    await _tap(tester, '返回到分类');
    expect(find.byType(SourceAppSubpage), findsNothing);
    expect(find.text('冒险0'), findsOneWidget);
    expect(calls, [
      ['/entry', <String, String>{}],
      [
        '/actions',
        {'id': token, 'title': '<示例>'},
      ],
      [
        '/tab',
        {'genre': '冒险'},
      ],
    ]);

    unawaited(
      app.router.push<void>(
        SourceHomeRoutes.page(
          _id,
          'author',
          params: {'id': '手工参数', 'unlisted': '丢弃', 'title': '新作者'},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('作者 新作者'), findsOneWidget);
    expect(calls.last, [
      '/actions',
      {'id': '手工参数', 'title': '新作者'},
    ]);

    await _tap(tester, '返回到分类');
    expect(calls.where((call) => call.first == '/tab'), hasLength(1));
    await app.dispose(tester);
  });

  testWidgets('从子页进入源搜索会回到根页，分页并退出后保留标签', (tester) async {
    final requests = <String>[];
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('home')]),
        'browse': _sections([_section('browse', type: 'links')]),
        'topic': _sections([_section('topic', type: 'links')]),
      }, secondTab: true),
      source: (manifest) => FakeSource(
        manifest,
        onAppData: (request) async {
          final name = _ruleName(request);
          requests.add(name);
          return switch (name) {
            '/browse' => AppLinksResult([
              LinkItem(title: '去专题', link: PageLink('topic')),
            ]),
            '/topic' => const AppLinksResult([
              LinkItem(title: '搜专题', link: SearchLink('专题关键词')),
            ]),
            _ => _items('首页条目'),
          };
        },
        onSearch: (keyword, page) async => PageResult(
          items: [SearchItem(id: '/result/$page', title: '$keyword$page')],
          hasMore: page == 1,
        ),
      ),
    );
    await _tap(tester, '分类');
    await _tap(tester, '去专题');
    await _tap(tester, '搜专题');
    expect(find.byType(SourceAppSubpage), findsNothing);
    expect(find.byKey(_search), findsOneWidget);
    expect(find.text('专题关键词2'), findsOneWidget);
    expect(app.factory.created.single.searches, [('专题关键词', 1), ('专题关键词', 2)]);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(_search), findsNothing);
    expect(find.text('去专题'), findsOneWidget);
    expect(requests, ['/home', '/browse', '/topic']);
    await app.dispose(tester);
  });

  testWidgets('没有搜索时忽略 SearchLink，ItemLink 打开本源详情', (tester) async {
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('links', type: 'links')]),
      }),
      search: false,
      onData: (_) async => const AppLinksResult([
        LinkItem(title: '搜索入口', link: SearchLink('关键词')),
        LinkItem(title: '条目详情', link: ItemLink('/book/42')),
      ]),
    );
    expect(findTooltip('在此源中搜索'), findsNothing);
    await _tap(tester, '搜索入口');
    expect(app.factory.created.single.searches, isEmpty);
    expect(find.byKey(_search), findsNothing);
    await _tap(tester, '条目详情');
    expect(app.factory.created.single.details, ['/book/42']);
    await app.dispose(tester);
  });

  testWidgets('同一个子页面可以多次压栈，各自读取参数和保留结果', (tester) async {
    final requests = <String?>[];
    final app = await _open(
      tester,
      _app({
        'home': _sections([_section('links', type: 'links')]),
        'author': _sections(
          [_section('author', type: 'links')],
          {
            'title': '作者 {{param.id}}',
            'params': ['id'],
          },
        ),
      }),
      onData: (request) async {
        final id = request.params['id'];
        requests.add(id);
        return AppLinksResult([
          LinkItem(
            title: id == null ? '作者一入口' : '当前作者$id',
            link: PageLink('author', params: {'id': id == null ? '一' : '二'}),
          ),
        ]);
      },
    );
    await _tap(tester, '作者一入口');
    await _tap(tester, '当前作者一');
    expect(find.text('作者 二'), findsOneWidget);
    expect(find.text('当前作者二'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('作者 一'), findsOneWidget);
    expect(find.text('当前作者一'), findsOneWidget);
    expect(requests, [null, '一', '二']);
    await app.dispose(tester);
  });

  testWidgets('源升级重新加载已打开页面，删掉的子页与失效的应用结构会更新', (tester) async {
    final requests = <(String, String)>[];
    final structure = _app({
      'home': _sections([_section('entry', type: 'links')]),
      'author': _sections([_section('author')], {'title': '子页'}),
    });
    final app = await _open(
      tester,
      structure,
      source: (manifest) => FakeSource(
        manifest,
        onAppData: (request) async {
          final name = _ruleName(request);
          requests.add((manifest.version, name));
          return name == '/entry'
              ? AppLinksResult([
                  LinkItem(title: '作者入口', link: PageLink('author')),
                ])
              : _items('版本${manifest.version}');
        },
      ),
    );
    await _tap(tester, '作者入口');
    expect(find.text('版本1.0.00'), findsOneWidget);
    await app.install(tester, [_manifest(structure, version: '2.0.0')]);
    await tester.pumpAndSettle();
    expect(find.text('版本2.0.00'), findsOneWidget);
    expect(requests, [
      ('1.0.0', '/entry'),
      ('1.0.0', '/author'),
      ('2.0.0', '/author'),
    ]);

    final upgraded = _app({
      'home': _sections([_section('new')]),
    });
    await app.install(tester, [_manifest(upgraded, version: '3.0.0')]);
    await tester.pumpAndSettle();
    expect(find.text('页面不存在'), findsOneWidget);

    await app.install(tester, [_manifest(null, version: '4.0.0')]);
    await tester.pumpAndSettle();
    expect(find.text('页面不存在'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SourceHomePage), findsOneWidget);
    expect(app.explorePreferences.value.recent.single.sourceId, _id);
    await app.dispose(tester);
  });

  for (final layout in ['grid', 'list']) {
    testWidgets('$layout feed 首个封面原位替换骨架', (tester) async {
      final items = Completer<AppDataResult>();
      final app = await _open(
        tester,
        _app({
          'home': {'type': 'feed', 'layout': layout, 'data': _rule('feed')},
        }),
        onData: (_) => items.future,
      );
      final placeholder = find.byType(SkeletonCover).first;
      final position = tester.getTopLeft(placeholder);
      final size = tester.getSize(placeholder);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      items.complete(_items('结果'));
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonCover), findsNothing);
      expect(find.text('结果0'), findsOneWidget);
      final cover = find.byType(CoverImage).first;
      expect(tester.getTopLeft(cover), position);
      expect(tester.getSize(cover), size);
      await app.dispose(tester);
    });

    testWidgets('$layout feed 应用筛选初始值、翻页失败保留条目并可重试，子页可刷新', (tester) async {
      final calls = <AppDataRequest>[];
      var secondPageAttempts = 0;
      final app = await _open(
        tester,
        _app({
          'home': _sections([
            _section(
              'summary',
              extra: {
                'more': {
                  'page': 'browse',
                  'params': {'sort': 'new'},
                },
              },
            ),
          ]),
          'browse': {
            'type': 'feed',
            'layout': layout,
            'data': _rule('feed'),
            'filters': [
              {
                'key': 'sort',
                'name': '排序',
                'default': 'hot',
                'options': [
                  {'name': '热门', 'value': 'hot'},
                  {'name': '最新', 'value': 'new'},
                ],
              },
              {
                'key': 'status',
                'name': '状态',
                'default': 'ongoing',
                'options': [
                  {'name': '全部', 'value': ''},
                  {'name': '连载', 'value': 'ongoing'},
                ],
              },
              {
                'key': 'genre',
                'name': '题材',
                'options': [
                  {
                    'name': '类型',
                    'value': 'parent',
                    'children': [
                      {
                        'name': '分组',
                        'value': 'group',
                        'children': [
                          {'name': '末级', 'value': 'leaf'},
                        ],
                      },
                    ],
                  },
                ],
              },
              {
                'key': 'dynamic',
                'name': '动态',
                'optionsFrom': _rule('options', 'options'),
              },
            ],
          },
        }),
        onData: (request) async {
          if (_ruleName(request) == '/summary') return _items('概览');
          if (request.output == AppDataOutput.filterOptions) {
            return const AppFilterOptionsResult([]);
          }
          calls.add(request);
          if (request.page == 1) return _items('首屏', more: true);
          if (secondPageAttempts++ == 0) {
            throw const SourceException(SourceErrorCode.network);
          }
          return _items('后续');
        },
      );
      await _tap(tester, '更多');
      expect(
        find.byType(layout == 'grid' ? SearchItemGrid : SearchItemList),
        findsOneWidget,
      );
      expect(find.text('首屏0'), findsOneWidget);
      expect(
        tester
            .widget<AppChoiceChip>(find.widgetWithText(AppChoiceChip, '最新'))
            .selected,
        isTrue,
      );
      expect(find.text('动态'), findsNothing);
      expect(calls.map((call) => call.page), [1, 2]);
      expect(calls.every((call) => _ruleName(call) == '/feed'), isTrue);
      expect(calls.first.filters, {
        'sort': 'new',
        'status': 'ongoing',
        'genre': 'leaf',
        'dynamic': '',
      });
      await _tap(tester, '重试');
      expect(calls.map((call) => call.page), [1, 2, 2]);
      expect(find.text('首屏0'), findsOneWidget);
      expect(find.text('后续0'), findsOneWidget);

      // 子页面的 feed 也能刷新：从第 1 页重新加载。
      await tester.tap(findTooltip('刷新').last);
      await tester.pumpAndSettle();
      expect(calls[3].page, 1);
      expect(find.text('首屏0'), findsOneWidget);
      await app.dispose(tester);
    });
  }
}
