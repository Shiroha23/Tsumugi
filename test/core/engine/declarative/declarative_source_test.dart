import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/engine/declarative/fetcher.dart';
import 'package:tsumugi/core/engine/script/quickjs_script_runtime.dart';
import 'package:tsumugi/core/network/source_session.dart';
import 'package:tsumugi/sources/declarative/declarative_source.dart';
import 'package:tsumugi/sources/model/app_structure.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/content.dart';
import 'package:tsumugi/sources/source.dart';

import 'fixture_fetcher.dart';

Matcher throwsSource(SourceErrorCode code, {int? status}) => throwsA(
  isA<SourceException>()
      .having((e) => e.code, 'code', code)
      .having((e) => e.status, 'status', status),
);

void main() {
  late List<String> logs;
  setUp(() => logs = []);

  test('应用列表丢弃坏条目和坏跳转，保留合格条目', () async {
    final manifest = SourceManifest.fromJson(
      jsonDecode(
        File('test/fixtures/sources/app_declarative_comic.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>,
    ).copyWith(baseUrl: 'https://example.com');
    final fetcher = FixtureFetcher({
      'GET https://example.com/items': 'app/items.json',
    });
    final source = DeclarativeSource(
      manifest: manifest,
      fetcher: fetcher,
      log: logs.add,
    );
    addTearDown(source.dispose);
    final rule = DeclarativeAppDataRule({
      'request': {'url': '/items'},
      'list': r'json:$.items[*]',
      'fields': {
        'id': r'json:$.id',
        'title': r'json:$.title',
        'link': {
          'page': 'author',
          'params': {'id': r'json:$.authorId', 'extra': r'json:$.id'},
          'title': r'json:$.author',
        },
      },
      'hasMore': r'json:$.hasMore',
    });
    final result = await source.appData(
      AppDataRequest.feed(rule, page: 1),
    ) as AppSearchItemsResult;
    expect(result.hasMore, isTrue);
    expect(result.items.map((item) => item.id), [
      '/book/1',
      '/book/2',
      '/book/4',
    ]);
    expect(
      result.items.first.link,
      PageLink(
        'author',
        params: {'id': '42', 'title': 'Example Author'},
        title: 'Example Author',
      ),
    );
    expect(result.items[1].link, isNull);
    expect(logs, contains(contains('无效的应用跳转')));
    expect(fetcher.requests, hasLength(1));
  });

  test('应用规则和详情跳转中的 js 片段随普通规则一同注册', () async {
    final json = jsonDecode(
      File('test/fixtures/sources/app_declarative_comic.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    json['baseUrl'] = 'https://example.com';
    json['app']['pages']['author']['data'] = {
      'request': {'url': '/items'},
      'list': 'js: JSON.parse(result).items',
      'fields': {
        'id': r'json:$.id',
        'title': r'json:$.title',
        'link': {
          'page': 'author',
          'params': {'id': 'js: result.authorId ?? null'},
          'title': 'js: result.author ?? null',
        },
      },
    };
    json['rules']['detail']['fields']['title'] =
        'js: JSON.parse(result).items[0].title';
    json['rules']['detail']['links'] = {
      'list': r'json:$.items[*]',
      'fields': {
        'title': 'js: result.author ?? null',
        'link': {'search': 'js: result.author?.toLowerCase() ?? null'},
      },
    };
    final manifest = SourceManifest.fromJson(json);
    final source = DeclarativeSource(
      manifest: manifest,
      fetcher: FixtureFetcher({
        'GET https://example.com/items': 'app/items.json',
        'GET https://example.com/book/1': 'app/items.json',
      }),
      scriptRuntimeFactory: QuickJsScriptRuntime.create,
    );
    addTearDown(source.dispose);
    final rule = cachedAppStructure(manifest).structure!.pages['author']!.data!;
    final result = await source.appData(
      AppDataRequest.feed(rule, page: 1),
    ) as AppSearchItemsResult;
    final link = result.items.first.link as PageLink;
    expect(link.params, {'id': '42', 'title': 'Example Author'});
    expect(
      (await source.detail('/book/1')).links.single.link,
      const SearchLink('example author'),
    );
  });

  test('普通和分层登录键只代入请求头，并标记实际代入的头', () async {
    final json = jsonDecode(
      File('test/fixtures/sources/mock_login_storage.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    json['loginStorageKeys'] = ['access_token', '@app/token'];
    final rules = json['rules'] as Map<String, dynamic>;
    final request = rules['search']['request'] as Map<String, dynamic>;
    request['url'] = '/token/me?value={{login.@app/token}}';
    request['method'] = 'POST';
    request['body'] = 'value={{login.access_token}}';
    request['headers']['X-Token'] = '{{login.@app/token}}';
    request['headers']['X-Other'] = '{{login.unlisted}}';

    final session = SourceSession();
    final fetcher = FixtureFetcher({
      'POST http://example.com/token/me?value=': 'comic/search.html',
    });
    final source = DeclarativeSource(
      manifest: SourceManifest.fromJson(json),
      fetcher: fetcher,
      session: session,
      log: logs.add,
    );
    addTearDown(source.dispose);

    await source.search('', 1);
    expect(fetcher.requests.last.headers['Authorization'], 'Bearer ');
    expect(fetcher.requests.last.headers['X-Token'], '');
    expect(fetcher.requests.last.sensitiveHeaders, isEmpty);
    expect(logs, contains(contains('{{login.access_token}}')));

    await session.mergeLoginValues({
      'access_token': 'fixture-token',
      '@app/token': 'fixture-namespaced-token',
      'unlisted': 'hidden',
    });
    logs.clear();
    await source.search('', 1);
    final sent = fetcher.requests.last;
    expect(sent.headers['Authorization'], 'Bearer fixture-token');
    expect(sent.headers['X-Token'], 'fixture-namespaced-token');
    expect(sent.headers['X-Other'], '');
    expect(sent.url.queryParameters['value'], '');
    expect(sent.body, 'value=');
    expect(sent.sensitiveHeaders, {'authorization', 'x-token'});
    expect(logs, contains(contains('{{login.@app/token}} 未定义')));
    expect(logs.join(), isNot(contains('fixture-token')));
    expect(logs.join(), isNot(contains('fixture-namespaced-token')));
  });

  group('comic: search → detail → content', () {
    const base = 'https://comic.example.com';
    final q = Uri.encodeComponent('星之');
    late FixtureFetcher fetcher;
    late DeclarativeSource source;

    setUp(() {
      fetcher = FixtureFetcher({
        'GET $base/search?q=$q&page=1': 'comic/search.html',
        'GET $base/search?q=$q&page=2': 'comic/search_last.html',
        'GET $base/latest?page=1': 'comic/latest.html',
        'GET $base/comic/101/': 'comic/detail.html',
        'GET $base/comic/101/1.html?quality=low': 'comic/chapter_1.html',
      });
      source = DeclarativeSource(
        manifest: loadManifest('comic'),
        fetcher: fetcher,
        settings: {'quality': 'low'},
        log: logs.add,
      );
    });

    test('end to end', () async {
      final page = await source.search('星之', 1);
      expect(page.hasMore, isTrue);
      expect(page.items, hasLength(2));
      final first = page.items.first;
      expect(first.id, '/comic/101/');
      expect(first.title, '星之旅人');
      expect(first.cover, '$base/covers/101.jpg');
      expect(first.coverHeaders, {'Referer': '$base/'});
      expect(first.subtitle, '作者甲');
      expect(first.tags, ['冒险', '科幻']);
      expect(page.items[1].cover, 'https://img.example.com/covers/102.jpg');
      expect(page.items[1].subtitle, isNull);
      expect(page.items[1].tags, isEmpty);
      expect(logs, contains(contains('跳过')));
      // 默认 headers 随请求发送。
      expect(fetcher.requests.single.headers['Referer'], '$base/');

      final last = await source.search('星之', 2);
      expect(last.items, isEmpty);
      expect(last.hasMore, isFalse);

      final detail = await source.detail(first.id);
      expect(detail.id, '/comic/101/');
      expect(detail.title, '星之旅人');
      expect(detail.cover, '$base/covers/101_large.jpg');
      expect(detail.author, '作者甲');
      expect(detail.description, '一段虚构的简介。');
      expect(detail.tags, ['冒险', '科幻']);
      expect(detail.status, SeriesStatus.ongoing);
      expect(detail.updatedAt, '2026-10-01');
      // reverse: true
      expect(detail.units.map((u) => u.title), ['第1话', '第2话', '第3话']);
      expect(detail.units.map((u) => u.index), [0, 1, 2]);
      expect(detail.units.first.id, '/comic/101/1.html');
      expect(detail.units.last.updatedAt, '2026-10-01');

      final content = await source.content(detail.units.first.id);
      expect(content, isA<ComicContent>());
      final images = (content as ComicContent).images;
      expect(images.map((i) => i.url), [
        '$base/img/101/1/001.jpg',
        'https://img.example.com/101/1/002.jpg',
        'https://img.example.com/101/1/003.jpg',
      ]);
      expect(images.first.headers, {'Referer': '$base/'});
    });

    test('explore', () async {
      final categories = await source.explore();
      expect(categories.single.name, '最新');
      final page = await source.exploreList(categories.single.id, 1);
      expect(page.items.map((i) => (i.id, i.title)), [
        ('/comic/201/', '新作一'),
        ('/comic/202/', '新作二'),
      ]);
      expect(page.hasMore, isFalse);
      expect(
        () => source.exploreList('9', 1),
        throwsSource(SourceErrorCode.unsupported),
      );
    });

    test('setting default is used when not set', () async {
      final s = DeclarativeSource(
        manifest: loadManifest('comic'),
        fetcher: fetcher,
      );
      await expectLater(
        s.content('/comic/101/1.html'),
        throwsSource(SourceErrorCode.http, status: 404),
      );
      expect(
        fetcher.requests.last.url.toString(),
        '$base/comic/101/1.html?quality=high',
      );
    });

    test('hosts outside the allow list are refused', () async {
      await expectLater(
        source.detail('https://evil.example.org/comic/1'),
        throwsSource(SourceErrorCode.hostNotAllowed),
      );
      expect(fetcher.requests, isEmpty);
      // allowedHosts 中的主机可以访问（这里返回 404）。
      await expectLater(
        source.detail('https://img.example.com/x'),
        throwsSource(SourceErrorCode.http, status: 404),
      );
    });
  });

  group('novel: search → detail → content (with js:)', () {
    const base = 'https://novel.example.com';
    late FixtureFetcher fetcher;
    late DeclarativeSource source;

    setUp(() {
      fetcher = FixtureFetcher({
        'POST $base/api/search': 'novel/search.json',
        'GET $base/book/7/': 'novel/book.html',
        'GET $base/book/7/1.html': 'novel/chapter_1.html',
        'GET $base/book/7/1_2.html': 'novel/chapter_1_2.html',
      });
      source = DeclarativeSource(
        manifest: loadManifest('novel'),
        fetcher: fetcher,
        scriptRuntimeFactory: QuickJsScriptRuntime.create,
        log: logs.add,
      );
    });
    tearDown(() => source.dispose());

    test('end to end', () async {
      final page = await source.search('雾 港', 1);
      final req = fetcher.requests.single;
      expect(req.method, 'POST');
      expect(req.body, 'q=${Uri.encodeComponent('雾 港')}&p=1');
      expect(req.headers['Content-Type'], startsWith('application/x-www-form'));
      expect(req.headers['User-Agent'], 'Tsumugi-Test');
      expect(page.hasMore, isFalse);
      expect(page.items.map((i) => i.title), ['雾港往事', '雾港往事·续']);
      expect(page.items.first.cover, '$base/cover/7.jpg');
      expect(page.items.first.tags, ['悬疑', '都市']);
      expect(page.items[1].cover, isNull);

      final detail = await source.detail(page.items.first.id);
      expect(detail.title, '雾港往事');
      expect(detail.author, '作者乙');
      expect(detail.description, '第一段简介。\n第二段简介。');
      expect(detail.status, SeriesStatus.completed);
      expect(detail.tags, ['悬疑', '都市']);
      expect(detail.units.map((u) => u.id), [
        '/book/7/1.html',
        '/book/7/2.html',
      ]);

      // 章节内分页：nextPageId 作为下一次 content 的 unitId。
      final p1 = await source.content(detail.units.first.id) as NovelContent;
      // @text 去首尾空白（含全角空格），段落缩进交给阅读器排版。
      expect(p1.text, '雾从海面上漫过来。\n灯塔亮了。');
      expect(p1.html, isFalse);
      expect(p1.nextPageId, '/book/7/1_2.html');
      final p2 = await source.content(p1.nextPageId!) as NovelContent;
      expect(p2.text, '（本章完）');
      expect(p2.nextPageId, isNull);
      expect(logs, isEmpty);
    });

    test('without a script runtime js: steps are empty', () async {
      final s = DeclarativeSource(
        manifest: loadManifest('novel'),
        fetcher: fetcher,
        log: logs.add,
      );
      final detail = await s.detail('/book/7/');
      expect(detail.description, isNull);
      expect(detail.status, SeriesStatus.unknown);
      expect(logs.first, contains('未提供脚本运行时'));
    });
  });

  test('video content', () async {
    final source = DeclarativeSource(
      manifest: loadManifest('video'),
      fetcher: FixtureFetcher({
        'GET https://video.example.com/play/e1': 'video/play.html',
      }),
    );
    final content = await source.content('e1') as VideoContent;
    expect(content.streams.map((s) => (s.url, s.type)), [
      ('https://media.example-cdn.com/e1/index.m3u8', StreamType.hls),
      ('https://video.example.com/files/e1.mp4', StreamType.mp4),
      ('https://video.example.com/files/e1.mpd', StreamType.dash),
      ('https://video.example.com/files/e1.flv', StreamType.auto),
    ]);
    expect(content.streams.first.headers, isNull);
    expect(content.subtitles, isEmpty);
    expect(
      () => source.search('x', 1),
      throwsSource(SourceErrorCode.unsupported),
    );
    expect(() => source.explore(), throwsSource(SourceErrorCode.unsupported));
  });

  group('video subtitles (§3.1「视频外挂字幕」)', () {
    const base = 'https://video.example.com';

    test('<track> 列表：相对地址、格式推断、lang、charset；非法条目丢弃', () async {
      final source = DeclarativeSource(
        manifest: loadManifest('video_subtitles'),
        fetcher: FixtureFetcher({
          'GET $base/play/e1': 'video_subtitles/play.html',
        }),
        log: logs.add,
      );
      final content = await source.content('e1') as VideoContent;
      expect(content.streams.single.url, '$base/files/e1.m3u8');
      expect(content.subtitles, const [
        SubtitleRef(
          url: '$base/subs/e1.zh.srt',
          lang: '繁體中文',
          format: 'srt',
          charset: 'big5',
        ),
        SubtitleRef(
          url: '$base/subs/e1.en.VTT?v=2',
          lang: 'English',
          format: 'vtt',
          charset: 'big5',
        ),
        SubtitleRef(
          url: 'https://media.example-cdn.com/e1/ja.ssa',
          lang: '日本語',
          format: 'ass',
          charset: 'big5',
        ),
        SubtitleRef(url: '$base/subs/e1/ko', charset: 'big5'),
        SubtitleRef(
          url: '$base/subs/e1.fr.txt',
          lang: 'Français',
          format: 'vtt',
          charset: 'big5',
        ),
      ]);
      // 非法 format、缺少 src、javascript: / data: 各记录一条日志。
      expect(logs.where((l) => l.contains('format 无效')), hasLength(1));
      expect(logs.where((l) => l.contains('无效的地址')), hasLength(3));
    });
  });

  test('music content', () async {
    final source = DeclarativeSource(
      manifest: loadManifest('music'),
      fetcher: FixtureFetcher({
        'GET https://music.example.com/api/song?id=s1': 'music/song.json',
      }),
    );
    final content = await source.content('s1') as MusicContent;
    expect(content.streams.map((s) => s.url), [
      'https://music.example.com/audio/s1.flac',
      'https://music.example.com/audio/s1.mp3',
    ]);
    expect(content.streams.first.headers, {
      'Referer': 'https://music.example.com/',
    });
    expect(content.lyrics?.format, LyricsFormat.lrc);
    expect(content.lyrics?.content, startsWith('[00:00.00]'));
  });

  group('errors', () {
    test('fetcher exceptions keep their code', () async {
      final source = DeclarativeSource(
        manifest: loadManifest('music'),
        fetcher: _ThrowingFetcher(
          const FetchException('E_CHALLENGE', 'cf', 503),
        ),
      );
      await expectLater(
        source.content('s1'),
        throwsSource(SourceErrorCode.challenge, status: 503),
      );
    });

    test('other fetcher errors become E_NETWORK', () async {
      final source = DeclarativeSource(
        manifest: loadManifest('music'),
        fetcher: _ThrowingFetcher(StateError('socket closed')),
      );
      await expectLater(
        source.content('s1'),
        throwsSource(SourceErrorCode.network),
      );
    });

    test('malformed rules are E_PARSE', () {
      final manifest = loadManifest('music').copyWith(
        rules: {
          'search': {'list': 'css:a', 'fields': {}},
        },
      );
      expect(
        () =>
            DeclarativeSource(manifest: manifest, fetcher: FixtureFetcher({})),
        throwsSource(SourceErrorCode.parse),
      );
    });

    test('script manifests are rejected', () {
      final manifest = loadManifest('music')
          .copyWith(engine: SourceEngine.script, script: 'export {}');
      expect(
        () =>
            DeclarativeSource(manifest: manifest, fetcher: FixtureFetcher({})),
        throwsSource(SourceErrorCode.unsupported),
      );
    });
  });
}

class _ThrowingFetcher implements Fetcher {
  _ThrowingFetcher(this.error);
  final Object error;
  @override
  Future<FetchResponse> fetch(FetchRequest request) async => throw error;
}
