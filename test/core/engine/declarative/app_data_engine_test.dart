import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/engine/declarative/declarative_engine.dart';
import 'package:tsumugi/core/engine/declarative/fetcher.dart';
import 'package:tsumugi/core/engine/declarative/rules.dart';

import 'fixture_fetcher.dart';

class _RecordingFetcher implements Fetcher {
  final requests = <FetchRequest>[];
  final body = File('$fixtureRoot/app/items.json').readAsStringSync();

  @override
  Future<FetchResponse> fetch(FetchRequest request) async {
    requests.add(request);
    return FetchResponse(status: 200, url: request.url, body: body);
  }
}

void main() {
  late _RecordingFetcher fetcher;
  late DeclarativeEngine engine;
  late List<String> logs;
  setUp(() {
    fetcher = _RecordingFetcher();
    logs = [];
    engine = DeclarativeEngine(
      baseUrl: Uri.parse('https://example.com/root/'),
      mediaType: 'comic',
      rules: const DeclarativeRules(),
      fetcher: fetcher,
      headers: const {'Referer': 'https://example.com/'},
      settings: const {'locale': 'zh'},
      readLoginValues: () async => {'token': 'fixture-token'},
      log: logs.add,
    );
  });

  const special = '/?#& %';
  const encoded = '%2F%3F%23%26%20%25';
  Future<Map<String, Object?>> search({
    String url = '/items',
    String list = r'json:$.items[*]',
    Map<String, Object?> request = const {},
    Map<String, Object?>? link,
    Map<String, String> params = const {},
    Map<String, String> filters = const {},
    int? limit,
    void Function()? checkCancelled,
  }) async => await engine.appData(
    {
      'request': {'url': url, ...request},
      'list': list,
      'fields': {
        'id': r'json:$.id',
        'title': r'json:$.title',
        'cover': r'json:$.cover',
        'subtitle': r'json:$.subtitle',
        'tags': r'json:$.tags[*][]',
        'link': ?link,
      },
      'hasMore': r'json:$.hasMore',
    },
    DeclarativeAppOutput.searchItems,
    params: params,
    filters: filters,
    page: 3,
    limit: limit,
    checkCancelled: checkCancelled,
  ) as Map<String, Object?>;

  test('应用变量在 URL 和请求体中编码，头模板仍可使用设置和登录值', () async {
    await search(
      url: '/q/{{param.k}}?f={{filter.k}}&page={{page}}',
      params: const {'k': special},
      filters: const {'k': special},
      request: const {
        'method': 'POST',
        'body': '{"p":"{{param.k}}","f":"{{filter.k}}","page":"{{page}}"}',
        'headers': {
          'X-App': 'p={{param.k}},f={{filter.k}},page={{page}}',
          'X-Setting': '{{setting.locale}}',
          'X-Token': 'Bearer {{login.token}}',
        },
      },
    );
    final request = fetcher.requests.single;
    expect(
      request.url.toString(),
      'https://example.com/q/$encoded?f=$encoded&page=3',
    );
    expect(request.body, '{"p":"$encoded","f":"$encoded","page":"3"}');
    expect(request.headers, containsPair('X-App', 'p=,f=,page=3'));
    expect(request.headers, containsPair('X-Setting', 'zh'));
    expect(request.headers, containsPair('X-Token', 'Bearer fixture-token'));
    expect(request.sensitiveHeaders, contains('x-token'));
    expect(
      logs,
      containsAll(['模板变量 {{param.k}} 未定义', '模板变量 {{filter.k}} 未定义']),
    );
  });

  test('只有整个 URL 是单个页面参数时才原样代入', () async {
    const cases = {
      '{{param.k}}': 'https://example.com/list?a=1&b=2',
      '{{ param.k }}': 'https://example.com/list?a=1&b=2',
      ' {{param.k}}': 'https://example.com/root/%2Flist%3Fa%3D1%26b%3D2',
      '{{param.k}} ': 'https://example.com/root/%2Flist%3Fa%3D1%26b%3D2',
      '{{param.k}}\n': 'https://example.com/root/%2Flist%3Fa%3D1%26b%3D2',
      '{{param.k}}x': 'https://example.com/root/%2Flist%3Fa%3D1%26b%3D2x',
      '{{baseUrl}}{{param.k}}':
          'https://example.com/root/%2Flist%3Fa%3D1%26b%3D2',
      '{{param.k}}{{param.other}}':
          'https://example.com/root/%2Flist%3Fa%3D1%26b%3D2%23tail',
      '{{filter.k}}': 'https://example.com/root/%2Flist%3Fa%3D1%26b%3D2',
    };
    for (final MapEntry(key: template, value: expected) in cases.entries) {
      await search(
        url: template,
        params: const {'k': '/list?a=1&b=2', 'other': '#tail'},
        filters: const {'k': '/list?a=1&b=2'},
      );
      expect(fetcher.requests.last.url.toString(), expected, reason: template);
    }
    await search(url: '{{param.k}}', params: {'k': 'author?id=42'});
    expect(
      fetcher.requests.last.url.toString(),
      'https://example.com/root/author?id=42',
    );
  });

  test('原样 URL 仍执行协议和主机检查', () async {
    for (final url in [
      'https://other.example.com/book/1',
      'javascript:alert(1)',
      '//evil.example/book/1',
    ]) {
      await expectLater(
        search(url: '{{param.k}}', params: {'k': url}),
        throwsA(
          isA<DeclarativeException>().having(
            (e) => e.code,
            'code',
            DeclarativeException.hostNotAllowed,
          ),
        ),
      );
    }
    expect(fetcher.requests, isEmpty);
  });

  test('声明式跳转逐项求值并省略空值，封面和标签沿用列表规则', () async {
    final result = await search(
      link: const {
        'page': 'author',
        'params': {
          'id': r'json:$.authorId',
          'empty': r'json:$.genre',
          'disabled': r'json:$.disabled',
          'missing': r'json:$.missing',
        },
        'title': r'json:$.author',
      },
    );
    expect(result['hasMore'], isTrue);
    final items = result['items']! as List;
    expect(items, hasLength(3));
    expect(items.first, {
      'id': '/book/1',
      'title': 'Example Comic',
      'cover': 'https://example.com/covers/1.png',
      'coverHeaders': {'Referer': 'https://example.com/'},
      'subtitle': 'Adventure',
      'tags': ['Fantasy', 'Adventure'],
      'link': {
        'page': 'author',
        'params': {'id': 42, 'empty': '', 'disabled': false},
        'title': 'Example Author',
      },
    });
    expect(items.last['link'], {'page': 'author', 'params': {}});
    expect(logs.where((log) => log.contains('缺少 id 或 title')), hasLength(2));
    for (final (type, expression, expected) in [
      ('item', r'json:$.id', '/book/1'),
      ('search', r'json:$.title', 'Example Comic'),
    ]) {
      final result = await search(link: {type: expression});
      expect((result['items']! as List).first['link'], {type: expected});
    }
    expect(fetcher.requests, hasLength(3));
  });

  test('列表求值失败与零匹配不同，有匹配的回退仍可使用', () async {
    await expectLater(search(list: r'unknown:$.items'), throwsFormatException);
    await expectLater(search(list: r'json:$['), throwsA(anything));
    expect((await search(list: r'json:$.missing[*]'))['items'], isEmpty);
    expect(
      (await search(list: r'json:$[ || json:$.items[*]'))['items'],
      hasLength(3),
    );
    // 有分支正常求值（零匹配）就是空列表，不算求值失败。
    expect(
      (await search(list: r'json:$[ || json:$.missing[*]'))['items'],
      isEmpty,
    );
  });

  test('够数即停，取消后不再求值后面的节点', () async {
    var checks = 0;
    final limited = await search(limit: 1, checkCancelled: () => checks++);
    expect(limited['items'], hasLength(1));
    expect(checks, 1);

    var calls = 0;
    await expectLater(
      search(
        checkCancelled: () {
          if (++calls == 2) throw const _Cancelled();
        },
      ),
      throwsA(isA<_Cancelled>()),
    );
    expect(calls, 2);
  });

  test('前面分支的空字符串照常回退，最后一个分支的空字符串保留', () async {
    final result = await search(
      link: const {
        'page': 'author',
        'params': {
          'fallback': r'json:$.genre || json:$.author',
          'last': r'json:$.missing || json:$.genre',
        },
      },
    );
    expect((result['items']! as List).first['link'], {
      'page': 'author',
      'params': {'fallback': 'Example Author', 'last': ''},
    });
  });

  test('整个地址来自参数而参数缺省或为空时报 E_PARSE', () async {
    for (final params in [
      const <String, String>{},
      const {'k': ' '},
    ]) {
      await expectLater(
        search(url: '{{param.k}}', params: params),
        throwsA(
          isA<DeclarativeException>().having(
            (e) => e.code,
            'code',
            DeclarativeException.parse,
          ),
        ),
      );
    }
    expect(fetcher.requests, isEmpty);
  });
}

class _Cancelled implements Exception {
  const _Cancelled();
}
