import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/sources/declarative/declarative_source_factory.dart';
import 'package:tsumugi/sources/model/app_structure.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/source.dart';

import '../core/network/mock_support.dart';

void main() {
  late MockServer server;
  late SourceManifest manifest;
  late AppStructure app;
  late List<String> logs;

  setUp(() async {
    server = await MockServer.start();
    addTearDown(server.close);
    final json = jsonDecode(
      File('test/fixtures/sources/app_declarative_comic.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    manifest = SourceManifest.fromJson(json).copyWith(
      baseUrl: 'http://comic.example.com',
      headers: {'Referer': 'http://comic.example.com/'},
    );
    app = cachedAppStructure(manifest).structure!;
    logs = [];
  });

  Future<Source> open(SourceManifest manifest) async {
    final factory = DeclarativeSourceFactory(
      httpClientFor: (m) => mockClient(
        server,
        baseUrl: m.baseUrl,
        allowedHosts: m.allowedHosts,
        headers: m.headers,
      ),
      log: logs.add,
    );
    final source = (await factory.create(manifest)) as ManagedDeclarativeSource;
    addTearDown(source.dispose);
    return source;
  }

  Iterable<String> ids(AppSearchItemsResult result) =>
      result.items.map((item) => item.id);

  test('声明式示例的每条数据规则通过 mock 网络层执行一次', () async {
    final source = await open(manifest);
    final home = app.pages['home']!.sections;
    Future<T> load<T extends AppDataResult>(
      AppDataRequest request,
      String path,
    ) async {
      final before = server.requests.length;
      final result = await source.appData(request);
      expect(server.requests.length, before + 1);
      expect(server.requests.last.path, path);
      return result as T;
    }

    final banners = await load<AppBannersResult>(
      AppDataRequest.section(home[0]),
      '/app/home/banner',
    );
    expect(
      banners.items.single.image,
      '${manifest.baseUrl}/covers/app-spotlight.png',
    );
    expect(banners.items.single.imageHeaders, manifest.headers);
    expect(banners.items.single.link, const ItemLink('/app/book/1'));
    final links = await load<AppLinksResult>(
      AppDataRequest.section(home[1]),
      '/app/home/genres',
    );
    expect(
      links.items.first.link,
      PageLink('browse', params: {'genre': 'adventure'}),
    );
    final hot = await load<AppSearchItemsResult>(
      AppDataRequest.section(home[2]),
      '/app/home/hot',
    );
    expect(hot.items.first.tags, ['Fantasy', 'Adventure']);
    expect(hot.items.first.coverHeaders, manifest.headers);
    expect(
      hot.items.first.link,
      PageLink('author', params: {'id': '42', 'title': 'Example Author'}),
    );
    final recent = await load<AppSearchItemsResult>(
      AppDataRequest.section(home[3]),
      '/app/home/new',
    );
    expect(ids(recent), ids(hot).toList().reversed);

    final rank = app.pages['rank']!.sections.single;
    for (final (period, id) in [('day', '1'), ('week', '2'), ('month', '3')]) {
      final ranking = await load<AppSearchItemsResult>(
        AppDataRequest.section(rank, filters: {'period': period}),
        '/app/ranking',
      );
      expect(ranking.items.first.id, '/app/book/$id');
    }

    final browse = app.pages['browse']!;
    final tags = await load<AppFilterOptionsResult>(
      AppDataRequest.optionsFrom(browse.filters.last.optionsFrom!),
      '/app/browse/tags',
    );
    expect(tags.options.map((option) => option.value), [
      '',
      'fantasy',
      'comedy',
    ]);
    const filters = {
      'genre': 'adventure',
      'region': 'jp',
      'sort': 'new',
      'tag': 'fantasy',
    };
    Future<AppSearchItemsResult> browsePage(
      int page,
      Map<String, String> filters,
    ) => load(
      AppDataRequest.feed(browse.data!, page: page, filters: filters),
      '/app/browse',
    );
    final first = await browsePage(1, filters);
    expect(ids(first), ['/app/book/3', '/app/book/2']);
    expect(first.hasMore, isTrue);
    expect(server.requests.last.query, {...filters, 'page': '1'});
    final second = await browsePage(2, filters);
    expect(ids(second), ['/app/book/1']);
    expect(second.hasMore, isFalse);
    expect(ids(await browsePage(3, filters)), isEmpty);
    expect(ids(await browsePage(1, {...filters, 'sort': 'hot'})), [
      '/app/book/1',
      '/app/book/2',
    ]);
    for (final (key, value, id) in [
      ('genre', 'action', null),
      ('region', 'us', '/app/book/5'),
      ('tag', 'comedy', '/app/book/6'),
    ]) {
      final result = await browsePage(1, {...filters, key: value});
      expect(ids(result), [?id]);
    }

    final updates = await load<AppSearchItemsResult>(
      AppDataRequest.feed(app.pages['updates']!.data!, page: 1),
      '/app/updates',
    );
    expect(ids(updates), ['/app/book/6', '/app/book/5']);
    final detail = await source.detail('/app/book/1');
    expect(detail.links.single.title, 'Example Author');
    final authorLink = detail.links.single.link as PageLink;
    expect(authorLink.params, {'id': '42', 'title': 'Example Author'});
    final author = await load<AppSearchItemsResult>(
      AppDataRequest.feed(
        app.pages[authorLink.page]!.data!,
        page: 1,
        params: authorLink.params,
      ),
      '/app/author',
    );
    expect(ids(author), ['/app/book/1', '/app/book/2']);
    expect((await source.search('Lantern', 1)).items.single.id, detail.id);
    expect(detail.units.single.id, '/app/chapter/1');
    await source.content(detail.units.single.id);
    expect(server.hits('/app/chapter/1'), 1);
  });

  test('原样地址经网络层拒绝白名单外重定向', () async {
    final source = await open(manifest);
    final rule = DeclarativeAppDataRule({
      'request': {'url': '{{param.k}}'},
      'list': r'json:$.items[*]',
      'fields': {'id': r'json:$.id', 'title': r'json:$.title'},
    });
    await expectLater(
      source.appData(
        AppDataRequest.feed(rule, page: 1, params: {'k': '/redirect/outside'}),
      ),
      _throwsSource(SourceErrorCode.hostNotAllowed),
    );
    expect(server.requests.single.path, '/redirect/outside');
  });

  test('分区与动态选项固定为第一页，列表错误映射为 E_PARSE', () async {
    final source = await open(manifest);
    DeclarativeAppDataRule rule(
      String path,
      String list,
      Map<String, String> fields,
    ) => DeclarativeAppDataRule({
      'request': {'url': '$path?page={{page}}'},
      'list': list,
      'fields': fields,
    });
    const searchFields = {'id': r'json:$.id', 'title': r'json:$.title'};
    final section = AppSection(
      type: AppSectionType.grid,
      limit: 1,
      data: rule('/app/home/hot', r'json:$.items[*]', searchFields),
    );
    final result = await source.appData(
      AppDataRequest.section(section),
    ) as AppSearchItemsResult;
    expect(result.items, hasLength(1));
    expect(server.requests.last.query['page'], '1');
    await source.appData(
      AppDataRequest.optionsFrom(
        rule('/app/browse/tags', r'json:$.items[*]', {
          'name': r'json:$.name',
          'value': r'json:$.value',
        }),
      ),
    );
    expect(server.requests.last.query['page'], '1');
    await expectLater(
      source.appData(
        AppDataRequest.feed(
          rule('/app/home/hot', r'json:$[', searchFields),
          page: 2,
        ),
      ),
      _throwsSource(SourceErrorCode.parse),
    );
    expect(server.requests.last.query['page'], '2');
  });

  test('app 缺失、版本过高或 detail.links 不合法时普通详情仍可用', () async {
    final detail = (manifest.rules!['detail'] as Map).cast<String, dynamic>();
    final invalidDetail = {
      ...manifest.rules!,
      'detail': {...detail, 'links': 42},
    };
    for (final m in [
      manifest.copyWith(app: null, rules: invalidDetail),
      manifest.copyWith(app: {...manifest.app!, 'version': 2}),
      manifest.copyWith(rules: invalidDetail),
    ]) {
      final source = await open(m);
      await expectLater(
        source.appData(
          AppDataRequest.section(app.pages['home']!.sections.first),
        ),
        _throwsSource(SourceErrorCode.unsupported),
      );
      final result = await source.detail('/app/book/1');
      expect(result.title, 'Lantern Trail');
      expect(result.links, isEmpty);
    }
  });

  test('声明式源拒绝脚本规则', () async {
    final source = await open(manifest);
    await expectLater(
      source.appData(
        const AppDataRequest.feed(ScriptAppDataRule('browse'), page: 1),
      ),
      _throwsSource(SourceErrorCode.unsupported),
    );
    expect(server.requests, isEmpty);
  });
}

Matcher _throwsSource(SourceErrorCode code) =>
    throwsA(isA<SourceException>().having((e) => e.code, 'code', code));
