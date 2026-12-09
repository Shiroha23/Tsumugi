import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/sources/model/app/app_data.dart';
import 'package:tsumugi/sources/model/app_structure.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/manifest.dart';

void main() {
  final fixture = File('test/fixtures/sources/app_script_comic.json');
  final manifest = SourceManifest.fromJson(
    jsonDecode(fixture.readAsStringSync()) as Map<String, dynamic>,
  );
  final app = parseAppStructure(manifest).structure!;
  final baseUrl = Uri.parse(manifest.baseUrl);
  final long = '字' * 201;

  test('三种跳转只接受各自的形状和已声明的页面', () {
    expect(parseLink({'item': '/comic/1'}, app), const ItemLink('/comic/1'));
    expect(parseLink({'search': '漫画'}, app), const SearchLink('漫画'));
    expect(parseLink({'page': 'author'}, app), PageLink('author'));
    for (final invalid in [
      null,
      'https://example.com',
      {'url': 'https://example.com'},
      {'page': 'missing'},
      {'page': 1},
      {'page': 'author', 'title': 5},
      {'page': 'author', 'params': []},
      {'page': 'author', 'other': 'x'},
      {'item': 'x', 'search': 'y'},
      {'search': ' '},
      {'item': 3},
    ]) {
      expect(parseLink(invalid, app), isNull, reason: '$invalid');
    }
  });

  test('参数按目标页过滤和转为字符串，params.title 优先', () {
    final browse = parseLink({
      'page': 'browse',
      'params': {'sort': 'hot', 'genre': 'action', 'badKey': '忽略', 'region': 5},
      'title': '标题',
    }, app) as PageLink;
    expect(browse.params, {'sort': 'hot', 'genre': 'action', 'region': '5'});
    expect(browse.title, '标题');
    final author = parseLink({
      'page': 'author',
      'params': {'id': '42', 'title': '参数标题', 'sort': 'hot'},
      'title': '备用标题',
    }, app) as PageLink;
    expect(author.params, {'id': '42', 'title': '参数标题'});
    final fallback =
        parseLink({'page': 'author', 'title': long}, app) as PageLink;
    expect(fallback.params['title'], long);
    expect(fallback.title, hasLength(200));
  });

  test('超长的任意参数、条目 ID 和搜索词丢弃整条跳转', () {
    final tooLong = '🙂' * 1025;
    for (final value in [
      {
        'page': 'author',
        'params': {'id': tooLong},
      },
      {
        'page': 'author',
        'params': {'unrecognized': tooLong},
      },
      {'page': 'author', 'title': tooLong},
      {'item': tooLong},
      {'search': tooLong},
    ]) {
      expect(parseLink(value, app), isNull);
    }
    final boundary = '🙂' * 1024;
    expect(parseLink({'item': boundary}, app), ItemLink(boundary));
  });

  test('跳转参数只接受字符串、数字与布尔值，其他类型丢弃整条跳转', () {
    final link = parseLink({
      'page': 'author',
      'params': {'id': 42, 'title': true},
    }, app) as PageLink;
    expect(link.params, {'id': '42', 'title': 'true'});
    for (final value in [
      null,
      {'a': 1},
      [1],
    ]) {
      expect(
        parseLink({
          'page': 'author',
          'params': {'id': value},
        }, app),
        isNull,
        reason: '$value',
      );
    }
  });

  test('整个结果与单项错误分别处理', () {
    expect(readAppItemsResult([]), isNull);
    expect(readAppItemsResult({'items': {}}), isNull);
    expect(readAppItemsResult({'items': []})?.hasMore, isFalse);
    expect(
      readAppItemsResult({
        'items': [1],
        'hasMore': true,
      })?.items,
      [1],
    );
    expect(readAppItemsResult({'items': [], 'hasMore': true})?.hasMore, isTrue);
    expect(normalizeBannerItems({}, app, baseUrl: baseUrl), isNull);
    expect(normalizeLinkItems({}, app), isNull);
    expect(normalizeSearchItems({}, app, baseUrl: baseUrl), isNull);
    expect(normalizeFilterOptions({}), isNull);
    expect(normalizeSearchItems([false], app, baseUrl: baseUrl), isEmpty);
  });

  test('横幅校验图片、合并请求头、规范化文字，最多 10 个', () {
    final items = normalizeBannerItems(
      [
        {},
        {'image': ' '},
        {'image': 'javascript:example'},
        {
          'image': '/img/a.jpg',
          'imageHeaders': {'Accept': 1},
        },
        {'image': '/img/a.jpg', 'title': 1},
        {
          'image': '/img/a.jpg',
          'imageHeaders': {'Accept': 'image/png'},
          'title': '  $long ',
          'subtitle': '  示例 ',
          'link': {'page': 'missing'},
        },
        {'image': '/img/b.jpg'},
        '/img/c.jpg',
        for (var i = 0; i < 15; i++) {'image': '/img/$i.jpg'},
      ],
      app,
      baseUrl: baseUrl,
      headers: {'Accept': 'image/jpeg', 'X-Example': '1'},
    )!;
    expect(items, hasLength(10));
    final first = items.first;
    expect(first.image, 'https://example.com/img/a.jpg');
    expect(first.imageHeaders, {'Accept': 'image/png', 'X-Example': '1'});
    expect(first.title, '字' * 200);
    expect(first.subtitle, '示例');
    expect(first.link, isNull);
    expect(items[1].title, isNull);
    expect(items[2].image, 'https://example.com/img/c.jpg');
  });

  test('文本链接校验必需字段，截断到 40 字符并限制 50 条', () {
    final items = normalizeLinkItems([
      null,
      {'title': '示例'},
      {
        'title': ' ',
        'link': {'search': '漫画'},
      },
      {
        'title': '缺页',
        'link': {'page': 'missing'},
      },
      for (var i = 0; i < 51; i++)
        {
          'title': ' ${'🙂' * 41} ',
          'link': {'item': '/comic/$i'},
        },
    ], app)!;
    expect(items, hasLength(50));
    expect(items.first.title, '🙂' * 40);
    expect(items.last.link, const ItemLink('/comic/49'));
  });

  test('SearchItem 丢弃坏条目，坏跳转保留条目，限制各类分区数量', () {
    final raw = [
      '无效',
      {'title': '缺少 ID'},
      {'id': '/comic/blank', 'title': '  '},
      {
        'id': '/comic/types',
        'title': '无效标签',
        'tags': [1],
      },
      {
        'id': '/comic/1',
        'title': '  $long ',
        'subtitle': ' $long ',
        'tags': [' $long ', ' 示例 '],
        'cover': '/img/1.jpg',
        'coverHeaders': {'Accept': 'image/png'},
        'link': {'page': 'missing'},
      },
      for (var i = 0; i < 100; i++)
        {
          'id': '/comic/${i + 2}',
          'title': '漫画',
          'link': {'page': 'author'},
        },
    ];
    final all = normalizeSearchItems(
      raw,
      app,
      baseUrl: baseUrl,
      headers: {'Accept': 'image/jpeg', 'X-Example': '1'},
    )!;
    expect(all, hasLength(101));
    expect(all.first.id, '/comic/1');
    expect(all.first.title, '字' * 200);
    expect(all.first.subtitle, '字' * 200);
    expect(all.first.tags, ['字' * 200, '示例']);
    expect(all.first.cover, 'https://example.com/img/1.jpg');
    expect(all.first.coverHeaders, {'Accept': 'image/png', 'X-Example': '1'});
    expect(all.first.link, isNull);
    expect(all[1].link, PageLink('author'));
    for (final (type, overrideLimit, cap) in [
      (AppSectionType.row, null, 30),
      (AppSectionType.grid, null, 12),
      (AppSectionType.grid, 30, 30),
      (AppSectionType.list, null, 10),
      (AppSectionType.list, 30, 30),
      (AppSectionType.ranking, null, 10),
      (AppSectionType.ranking, 100, 100),
    ]) {
      final section = AppSection(
        type: type,
        data: const ScriptAppDataRule('example'),
        limit: overrideLimit,
      );
      expect(
        normalizeSearchItems(
          raw,
          app,
          baseUrl: baseUrl,
          limit: section.displayLimit,
        ),
        hasLength(cap),
      );
    }
  });

  test('动态筛选选项丢弃非法项、重复值与超深部分', () {
    final options = normalizeFilterOptions([
      null,
      {'name': ' '},
      {'name': '空白', 'value': 42},
      {'name': '超长', 'value': 'x' * 257},
      {'name': '非法子级', 'value': 'children', 'children': true},
      {
        'name': ' $long ',
        'value': '',
        'children': [
          {
            'name': '二级',
            'value': '',
            'children': [
              {
                'name': '三级',
                'value': 'third',
                'children': [
                  {'name': '四级', 'value': 'fourth'},
                ],
              },
            ],
          },
        ],
      },
      {'name': '重复', 'value': ''},
    ])!;
    expect(options, hasLength(1));
    expect(options.single.name, '字' * 200);
    expect(options.single.value, '');
    expect(options.single.children.single.value, '');
    expect(options.single.children.single.children.single.children, isEmpty);
    expect(findFilterOptionPath(options, 'fourth'), isNull);
  });

  test('动态筛选组选项总数包含子级，上限 300', () {
    final options = normalizeFilterOptions([
      {
        'name': '父选项',
        'value': 'root',
        'children': [
          for (var i = 0; i < 300; i++) {'name': '子选项', 'value': '$i'},
        ],
      },
      {'name': '超额选项', 'value': 'overflow'},
    ])!;
    expect(options, hasLength(1));
    expect(options.single.children, hasLength(299));
    expect(options.single.children.last.value, '298');
  });

  test('SearchItem 仅在应用上下文读取跳转，普通 JSON 与快照行为不变', () {
    final raw = {
      'id': '/comic/1',
      'title': '漫画',
      'link': {'page': 'missing'},
    };
    final ordinary = SearchItem.fromJson(raw);
    expect(ordinary.link, isNull);
    SearchItem appItem(Map<String, Object?> json) =>
        normalizeSearchItems([json], app, baseUrl: baseUrl)!.single;
    expect(appItem(raw), ordinary);
    expect(appItem({...raw, 'link': 42}), ordinary);
    final withLink = appItem({
      ...raw,
      'link': {'page': 'author'},
    });
    expect(withLink.link, PageLink('author'));
    expect(withLink.toJson(), ordinary.toJson());
    expect(withLink.toJson(), isNot(contains('link')));
    expect(
      SearchItem.fromJson({
        ...raw,
        'link': {'item': '/comic/2'},
      }),
      ordinary,
    );
  });

  test('Detail 只在提供 app 时解析跳转，最多 20 个并排除快照字段', () {
    final raw = {
      'id': '/comic/1',
      'title': '漫画',
      'links': [
        {'title': '坏条目'},
        {
          'title': '坏页面',
          'link': {'page': 'missing'},
        },
        for (var i = 0; i < 21; i++)
          {
            'title': ' $long ',
            'link': {
              'page': 'author',
              'params': {'id': i},
            },
          },
      ],
    };
    final ordinary = Detail.fromJson(raw);
    expect(ordinary.links, isEmpty);
    expect(Detail.fromAppJson(raw, null), ordinary);
    expect(Detail.fromAppJson({...raw, 'links': 'bad'}, app), ordinary);
    final detail = Detail.fromAppJson(raw, app);
    expect(detail.links, hasLength(20));
    expect(detail.links.first.title, '字' * 40);
    expect((detail.links.last.link as PageLink).params, {'id': '19'});
    expect(detail.toJson(), ordinary.toJson());
    expect(detail.toJson(), isNot(contains('links')));
    expect(Detail.fromJson(detail.toJson()), ordinary);
  });

  test('同值只在同一个父选项下的兄弟之间算重复', () {
    final options = normalizeFilterOptions([
      {
        'name': '少年',
        'value': 'shonen',
        'children': [
          {'name': '全部', 'value': ''},
          {'name': '热血', 'value': 'action'},
        ],
      },
      {
        'name': '少女',
        'value': 'shoujo',
        'children': [
          {'name': '全部', 'value': ''},
          {'name': '热血', 'value': 'action'},
          {'name': '重复', 'value': 'action'},
        ],
      },
    ])!;
    expect(options.map((o) => o.children.length), [2, 2]);
  });

  test('请求入口丢弃不合法的参数名与超长的参数 / 筛选值', () {
    final logs = <String>[];
    final request = AppDataRequest(
      rule: const ScriptAppDataRule('browse'),
      output: AppDataOutput.banners,
      params: {'id': '1', 'bad-key': 'x', 'long': 'x' * 1025, 'ok': 'x' * 1024},
      filters: {'genre': 'a', 'long': 'x' * 257, '': 'x'},
      page: 0,
      limit: 30,
    ).sanitized(log: logs.add);
    expect(request.params.keys, ['id', 'ok']);
    expect(request.filters.keys, ['genre']);
    expect(request.page, 1);
    expect(request.maxItems, 10);
    expect(logs, hasLength(4));
  });
}
