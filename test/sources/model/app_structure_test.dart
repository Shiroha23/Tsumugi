import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/sources/model/app_structure.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/registry/installed_source.dart';
import 'package:tsumugi/sources/registry/manifest_import.dart';
import 'package:tsumugi/sources/registry/source_registry.dart';

import '../../core/storage/test_database.dart';
import '../../support/l10n.dart';

Map<String, dynamic> _fixture([String engine = 'declarative']) => jsonDecode(
  File('test/fixtures/sources/app_${engine}_comic.json').readAsStringSync(),
) as Map<String, dynamic>;

void _set(Map<String, dynamic> fixture, String path, Object? value) {
  final keys = path.split('.');
  dynamic parent = fixture;
  for (final key in keys.take(keys.length - 1)) {
    parent = parent is List ? parent[int.parse(key)] : parent[key];
  }
  if (parent is List) {
    parent[int.parse(keys.last)] = value;
  } else {
    (parent as Map)[keys.last] = value;
  }
}

Map<String, Object?> _option(String value, [List<Object?>? children]) => {
  'name': '选项',
  'value': value,
  'children': ?children,
};

void main() {
  for (final engine in ['declarative', 'script']) {
    test('解析 $engine 示例及各字段的缺省值', () {
      final parsed = parseManifest(jsonEncode(_fixture(engine)));
      final result = parsed.appParse;
      expect(result.problems, isEmpty);
      expect(result.versionTooHigh, isFalse);
      expect(parsed.unknownFields, isEmpty);
      final app = result.structure!;
      expect(app.version, supportedAppVersion);
      expect(app.tabs.map((tab) => tab.page), [
        'home',
        'browse',
        'rank',
        'updates',
      ]);
      final home = app.pages['home']!;
      expect(home.kind, AppPageKind.sections);
      expect(home.sections.map((section) => section.type), [
        AppSectionType.banner,
        AppSectionType.links,
        AppSectionType.row,
        AppSectionType.grid,
      ]);
      expect(home.sections.first.aspectRatio, 16 / 9);
      expect(home.sections.last.displayLimit, 9);
      expect((home.sections.last.more! as PageLink).params, {'sort': 'new'});
      expect(
        app.pages['rank']!.sections.single.switchConfig!.defaultValue,
        'day',
      );
      expect(parsed.manifest.toJson()['app'], parsed.manifest.app);
      final browse = app.pages['browse']!;
      expect(browse.kind, AppPageKind.feed);
      expect(browse.layout, AppFeedLayout.grid);
      expect(app.pages['updates']!.layout, AppFeedLayout.list);
      expect(app.pages['author']!.title, '{{param.title}}');
      expect(app.pages['author']!.params, ['id', 'title']);
      final genres = browse.filters.first;
      expect(genres.defaultValue, '');
      expect(findFilterOptionPath(genres.options!, 'shonen')!.length, 1);
      expect(findFilterOptionPath(genres.options!, 'adventure')!.length, 3);
      expect(findFilterOptionPath(genres.options!, 'unknown'), isNull);
      expect(browse.filters.last.optionsFrom, isNotNull);
      expect(() => app.pages.clear(), throwsUnsupportedError);
      expect(() => browse.params.add('name'), throwsUnsupportedError);
      if (engine == 'declarative') {
        final rule = browse.data! as DeclarativeAppDataRule;
        final raw = parsed.manifest.app!['pages']['browse']['data'];
        expect(rule.json, raw);
        expect(
          () => (rule.json['request']! as Map).clear(),
          throwsUnsupportedError,
        );
        (raw as Map).clear();
        expect(rule.json, contains('request'));
      } else {
        expect((browse.data! as ScriptAppDataRule).key, 'browse');
      }
    });
  }

  const home = 'app.pages.home';
  const section = '$home.sections.0';
  const rank = 'app.pages.rank';
  const selection = '$rank.sections.0.switch';
  const browse = 'app.pages.browse';
  const filter = '$browse.filters.0';
  const data = '$browse.data';

  final cases = <(String path, Object? value, String problem)>[
    ('app.version', 0, 'app.version'),
    ('app.version', 1.0, 'app.version'),
    ('app.tabs', [], '至少 1 项'),
    (
      'app.tabs',
      List.filled(6, {'page': 'home', 'title': '首页', 'icon': 'home'}),
      '最多 5 项',
    ),
    ('app.tabs.0', '', 'tabs[0] 必须是对象'),
    ('app.tabs.0.title', ' ', 'tabs[0].title'),
    ('app.tabs.0.icon', 42, 'tabs[0].icon'),
    ('app.tabs.0.page', 'missing', 'tabs[0].page 指向未声明'),
    ('app.pages', [], 'app.pages 必须是对象'),
    (
      'app.pages',
      {
        for (var i = 0; i < 51; i++) 'page$i': {'sections': []},
      },
      '最多 50 个页面',
    ),
    (
      'app.pages',
      {
        'Bad Page': {'sections': []},
      },
      'app.pages.Bad Page 必须符合',
    ),
    ('app.pages.home', false, 'app.pages.home 必须是对象'),
    ('$home.type', 'unknown', 'home.type'),
    ('$home.type', null, 'home.type'),
    ('$home.title', true, 'home.title'),
    ('$home.params', List.generate(9, (i) => 'param$i'), '最多 8 项'),
    ('$home.params', ['bad-key'], 'params[0] 必须符合'),
    ('$home.params', ['name', 'name'], 'params[1] 的名称 name 在本页重复'),
    ('$home.sections', {}, 'home.sections 必须是数组'),
    ('$home.sections', List.filled(21, {}), '最多 20 项'),
    ('$section.type', 'unknown', 'sections[0].type'),
    ('$section.aspectRatio', 0, 'aspectRatio'),
    ('$section.aspectRatio', 11, 'aspectRatio'),
    ('$section.more', {'page': 'missing'}, 'more.page 指向未声明'),
    ('$section.more', {'item': 'x', 'search': 'y'}, 'more 必须是有效'),
    (
      '$section.more',
      {
        'page': 'author',
        'params': {'id': 'a' * 1025},
      },
      '1024 字符',
    ),
    ('$home.sections.3.limit', 31, 'limit 必须是 1–30'),
    ('$rank.sections.0.limit', 101, 'limit 必须是 1–100'),
    ('$selection.key', 'bad-key', 'switch.key 必须符合'),
    ('$rank.params', ['period'], 'switch.key 的名称 period 在本页重复'),
    ('$selection.options', [_option('day')], '至少 2 项'),
    ('$selection.options', List.generate(9, (i) => _option('$i')), '最多 8 项'),
    ('$selection.options.1.value', 'day', '同一级选项重复'),
    ('$selection.options.0.children', [_option('child')], '超过 1 级'),
    ('$selection.default', 'missing', 'switch.default 必须是已声明'),
    ('$browse.layout', 'unknown', 'browse.layout'),
    ('$browse.layout', null, 'browse.layout'),
    (
      '$browse.filters',
      List.generate(
        9,
        (i) => {
          'key': 'filter$i',
          'name': '筛选',
          'options': [_option('')],
        },
      ),
      '最多 8 项',
    ),
    ('$browse.params', ['genre'], 'filters[0].key 的名称 genre 在本页重复'),
    ('$browse.filters.1.key', 'genre', 'filters[1].key 的名称 genre 在本页重复'),
    ('$filter.key', 'bad-key', 'filters[0].key 必须符合'),
    ('$filter.name', '', 'filters[0].name'),
    ('$filter.default', 'missing', 'filters[0].default 必须是已声明'),
    ('$filter.options.1.value', '', '同一级选项重复'),
    (
      '$filter.options.1.children.1.children.0.children',
      [_option('fourth')],
      '超过 3 级',
    ),
    (
      '$filter.options',
      [_option('first', List.generate(300, (i) => _option('$i')))],
      '合计最多 300 个选项',
    ),
    ('$filter.options.0.value', 'v' * 257, '最多 256 字符'),
    ('$filter.options.0.name', ' ', 'options[0].name'),
    ('$filter.options', [], '至少 1 项'),
    ('$filter.options', null, '必须二选一'),
    ('$filter.optionsFrom', {}, '必须二选一'),
    ('$browse.filters.3.optionsFrom', {}, 'optionsFrom.request'),
    (
      '$browse.filters.3.optionsFrom.fields.children',
      r'json:$.children',
      '不支持声明式多级动态选项',
    ),
    (data, {'key': 'browse'}, '必须使用声明式数据规则'),
    ('$data.request', null, 'request 必须是对象'),
    ('$data.request.url', 5, 'request.url'),
    ('$data.request.method', 'DELETE', 'request.method'),
    ('$data.request.body', {}, 'request.body'),
    ('$data.request.headers', {'Accept': true}, 'request.headers.Accept'),
    ('$data.request.charset', 'bad-charset', 'request.charset'),
    ('$data.list', 4, 'data.list'),
    ('$data.hasMore', false, 'data.hasMore'),
    ('$data.fields', [], 'fields 必须是对象'),
    ('$data.fields', {'title': r'json:$.title'}, '缺少必需字段 id'),
    ('$section.data.fields', {'title': r'json:$.title'}, '缺少必需字段 image'),
    ('$home.sections.1.data.fields', {'title': r'json:$.title'}, '缺少必需字段 link'),
    ('$data.fields.title', 3, 'fields.title'),
    ('$data.fields.link', r'json:$.link', 'fields.link 必须是对象'),
    ('$data.fields.link', {'item': 5}, 'fields.link.item'),
    ('$data.fields.link', {'search': 5}, 'fields.link.search'),
    ('$data.fields.link.page', 'missing', 'fields.link.page 指向未声明'),
    ('$data.fields.link.page', r'json:$.target', 'fields.link.page 指向未声明'),
    ('$data.fields.link.page', 1, 'fields.link.page'),
    ('$data.fields.link.params.id', 8, 'link.params.id'),
    ('$data.fields.link.params', [], 'link.params 必须是对象'),
    ('$data.fields.link.title', 5, 'fields.link.title'),
    ('$data.fields.link.title', ' ', 'fields.link.title'),
    (
      'rules.detail.links.fields.link.page',
      'missing',
      'rules.detail.links.fields.link.page 指向未声明',
    ),
  ];
  for (var i = 0; i < cases.length; i++) {
    final (path, value, problem) = cases[i];
    test('声明式校验 ${i + 1} $path: $problem', () {
      final json = _fixture();
      _set(json, path, value);
      final manifest = SourceManifest.fromJson(json);
      final result = parseAppStructure(manifest);
      expect(result.structure, isNull);
      expect(result.versionTooHigh, isFalse);
      expect(result.problems, contains(saysZh(contains(problem))));
      expect(manifest.validate(), isEmpty);
    });
  }

  test('switch 选项值同样最多 256 字符', () {
    final json = _fixture();
    _set(json, '$selection.options.0.value', 'v' * 257);
    _set(json, '$selection.default', 'v' * 257);
    final result = parseAppStructure(SourceManifest.fromJson(json));
    expect(result.structure, isNull);
    expect(result.problems, contains(saysZh(contains('value 最多 256 字符'))));
  });

  test('超大数组与超长键不会放大诊断', () {
    final longId = 'p' * 4000;
    final cases = <void Function(Map<String, dynamic>)>[
      // 超长页面 id 下有大量不合法的分区。
      (json) => (json['app'] as Map)['pages'] = {
        longId: {
          'sections': [for (var i = 0; i < 5000; i++) {}],
        },
      },
      // 大量不合法的页面。
      (json) => (json['app'] as Map)['pages'] = {
        for (var i = 0; i < 5000; i++) '$longId$i': {'type': 'x'},
      },
      // 超大的静态选项数组。
      (json) => _set(json, '$filter.options', [
        for (var i = 0; i < 20000; i++) {'name': 1},
      ]),
      // 数据规则字段中的大量超长键。
      (json) => _set(json, '$data.fields', {
        for (var i = 0; i < 2000; i++) '$longId$i': 1,
      }),
    ];
    for (final mutate in cases) {
      final json = _fixture();
      mutate(json);
      final result = parseAppStructure(SourceManifest.fromJson(json));
      expect(result.structure, isNull);
      expect(result.problems.length, lessThanOrEqualTo(maxAppProblems + 1));
      expect(result.problems.last, saysZh(startsWith('另有 ')));
      final total = result.problems.fold<int>(
        0,
        (n, p) => n + zhText(p).length,
      );
      expect(total, lessThan(10000));
    }
  });

  test('list 限额校验', () {
    final json = _fixture();
    _set(json, '$home.sections.3.type', 'list');
    _set(json, '$home.sections.3.limit', 0);
    expect(
      parseAppStructure(SourceManifest.fromJson(json)).problems,
      contains(saysZh(contains('limit 必须是 1–30'))),
    );
  });

  test('脚本 key 必须合法，规则必须匹配引擎', () {
    for (final malformed in <Map<String, Object?>>[
      {},
      {'key': 'a/b'},
      {'key': 'a' * 65},
      {'key': 'valid\n'},
      {'key': 12},
      {
        'request': {'url': '/browse'},
        'list': r'json:$.items[*]',
        'fields': {},
      },
      {
        'key': 'browse',
        'request': {'url': '/browse'},
      },
    ]) {
      final json = _fixture('script');
      _set(json, data, malformed);
      final result = parseAppStructure(SourceManifest.fromJson(json));
      expect(result.structure, isNull);
      expect(result.problems, contains(saysZh(startsWith(data))));
    }
  });

  test('未知图标继续保留，多个校验错误一并报告', () {
    final json = _fixture();
    _set(json, 'app.tabs.0.icon', 'future_icon');
    final result = parseAppStructure(SourceManifest.fromJson(json));
    expect(result.problems, isEmpty);
    expect(result.structure!.tabs.first.icon, 'future_icon');

    _set(json, 'app.tabs.0.page', 'missing');
    _set(json, '$section.type', 'unknown');
    expect(
      parseAppStructure(SourceManifest.fromJson(json)).problems,
      containsAll([
        saysZh(contains('tabs[0].page')),
        saysZh(contains('sections[0].type')),
      ]),
    );
  });

  test('缺省 app 与 app: null 沿用旧清单路径', () {
    for (final json in [
      _fixture()..remove('app'),
      _fixture()..['app'] = null,
    ]) {
      final parsed = parseManifest(jsonEncode(json));
      expect(parsed.manifest.validate(), isEmpty);
      final result = parsed.appParse;
      expect(result.structure, isNull);
      expect(result.problems, isEmpty);
      expect(result.versionTooHigh, isFalse);
      final preview = ImportPreview(
        parsed: parsed,
        origin: const SourceOrigin.local(),
      );
      expect(preview.warnings, isEmpty);
    }
  });

  test('app 完整诊断沿用预览警告，安装后仍可使用源', () async {
    final database = openTestDatabase();
    addTearDown(database.close);
    final registry = SourceRegistry(database);
    final json = _fixture();
    final valid = await registry.importText(jsonEncode(json));
    expect(valid.appStructure!.tabs, hasLength(4));

    final invalid = <Object?>[
      true,
      {'version': 1, 'pages': {}, 'tabs': []},
      {'version': supportedAppVersion + 1, 'tabs': '未来格式'},
    ];
    for (var i = 0; i < invalid.length; i++) {
      final raw = jsonEncode({
        ...json,
        'app': invalid[i],
        'version': '1.0.${i + 1}',
      });
      final preview = await registry.prepareImport(raw);
      expect(preview.manifest.validate(), isEmpty);
      expect(preview.parsed.unknownFields, isEmpty);
      final future = i == invalid.length - 1;
      expect(preview.parsed.appParse.versionTooHigh, future);
      if (future) {
        // 版本过高不是问题（§9.7）：预览不提示，诊断只留作调试信息。
        expect(preview.warnings, isEmpty);
        expect(
          preview.parsed.appParse.problems.single,
          saysZh(contains('当前客户端仅支持')),
        );
      } else {
        expect(preview.warnings, preview.parsed.appParse.problems);
        expect(preview.warnings, isNotEmpty);
      }

      final installed = await registry.install(preview);
      expect(installed.manifestJson, raw);
      expect(installed.isUsable, isTrue);
      expect(installed.loadError, isNull);
      expect(installed.appStructure, isNull);
      expect(installed.appParse?.problems, preview.parsed.appParse.problems);
    }
  });

  test('静态筛选：不同父选项下可以有相同的值', () {
    final json = _fixture();
    final options =
        (((json['app'] as Map)['pages'] as Map)['browse'] as Map)['filters']
            as List;
    ((options.first as Map)['options'] as List).add({
      'name': 'Shoujo',
      'value': 'shoujo',
      'children': [
        {'name': 'All shoujo', 'value': 'shoujo'},
        {'name': 'Action', 'value': 'action'},
      ],
    });
    final result = parseManifest(jsonEncode(json)).appParse;
    expect(result.problems, isEmpty);
    expect(result.structure, isNotNull);
  });
}
