import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/common/search_item_card.dart';
import 'package:tsumugi/features/common/search_item_grid.dart';
import 'package:tsumugi/features/common/search_item_tile.dart';
import 'package:tsumugi/features/explore/explore_controller.dart';
import 'package:tsumugi/features/source_app/source_app_page.dart';
import 'package:tsumugi/features/source_home/source_home_page.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/shared/widgets/source_error_view.dart';
import 'package:tsumugi/sources/model/app_structure.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/source.dart';
import 'package:tsumugi/sources/source_call.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

const _id = 'com.example.source-app';
const _search = ValueKey('source-home-search');
const _indicators = ValueKey('source-app-banner-indicators');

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
}) {
  final manifest = jsonDecode(
    fakeManifestJson(_id, name: '示例应用', version: version),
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

void main() {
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
    testWidgets('${wide ? '宽屏侧栏' : '窄屏底栏'}按需加载标签并保留结果', (tester) async {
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
      expect(find.byType(NavigationBar), wide ? findsNothing : findsOneWidget);
      expect(find.byType(NavigationRail), wide ? findsOneWidget : findsNothing);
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
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(calls.first, '/part0');
    expect(calls, isNot(contains('/part11')));
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(calls, contains('/part11'));

    calls.clear();
    await tester.tap(find.byTooltip('刷新'));
    await tester.pumpAndSettle();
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
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '日榜')).selected,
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
      size: const Size(900, 1500),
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
    expect(find.widgetWithText(ActionChip, '题材'), findsOneWidget);
    expect(find.widgetWithText(SearchItemTile, '/ranking0'), findsOneWidget);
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
    expect(find.byTooltip('在此源中搜索'), findsNothing);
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
          calls.add(request);
          if (request.page == 1) return _items('首屏', more: true);
          if (secondPageAttempts++ == 0) {
            throw const SourceException(SourceErrorCode.network);
          }
          return _items('后续');
        },
      );
      await _tap(tester, '更多 ›');
      expect(
        find.byType(layout == 'grid' ? SearchItemGrid : SearchItemList),
        findsOneWidget,
      );
      expect(find.text('首屏0'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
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
      await tester.tap(find.byTooltip('刷新').last);
      await tester.pumpAndSettle();
      expect(calls[3].page, 1);
      expect(find.text('首屏0'), findsOneWidget);
      await app.dispose(tester);
    });
  }
}
