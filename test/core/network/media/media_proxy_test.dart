import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/network/media/hls_playlist.dart';
import 'package:tsumugi/core/network/media/media_proxy.dart';
import 'package:tsumugi/core/network/network_exception.dart';
import 'package:tsumugi/core/network/source_http_client.dart';
import 'package:tsumugi/core/network/source_session.dart';
import 'package:tsumugi/core/subtitle/hls_subtitle_loader.dart'
    show loadHlsSubtitles;
import 'package:tsumugi/core/subtitle/subtitle_parser.dart'
    show SubtitleFormatException;

import '../mock_support.dart';

/// 播放器一侧：直接用 dart:io 访问代理（不经源的网络层）。
class _Player {
  final _client = HttpClient()..userAgent = 'libmpv';

  Future<(int, Map<String, String>, Uint8List)> get(
    Uri url, {
    String method = 'GET',
    Map<String, String> headers = const {},
  }) async {
    final req = await _client.openUrl(method, url);
    headers.forEach(req.headers.set);
    final res = await req.close();
    final bytes = await res.fold<BytesBuilder>(
      BytesBuilder(),
      (b, c) => b..add(c),
    );
    final h = <String, String>{};
    res.headers.forEach((k, v) => h[k] = v.join(', '));
    return (res.statusCode, h, bytes.takeBytes());
  }

  Future<String> text(Uri url) async {
    final (status, _, body) = await get(url);
    expect(status, 200, reason: 'GET $url');
    return utf8.decode(body);
  }

  void close() => _client.close(force: true);
}

/// 可自定义响应的上游（任意虚构主机名都接到这里），用于构造 mock 服务器没有的情形。
class _Upstream {
  _Upstream._(this._server) {
    _server.listen((req) async {
      final handler = routes[req.uri.path];
      if (handler == null) {
        req.response.statusCode = 404;
        return req.response.close();
      }
      await handler(req);
    });
  }

  static Future<_Upstream> start() async =>
      _Upstream._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final routes = <String, Future<void> Function(HttpRequest req)>{};

  /// 以固定字节响应 [path]。
  void bytes(
    String path,
    List<int> body, {
    String type = 'application/octet-stream',
    Map<String, String> headers = const {},
  }) => routes[path] = (req) {
    req.response.headers.set('content-type', type);
    headers.forEach(req.response.headers.set);
    req.response.add(body);
    return req.response.close();
  };

  DioSourceHttpClient client({
    RateLimitConfig? rateLimit,
    SourceSession? session,
  }) => DioSourceHttpClient(
    session: session,
    SourceNetworkConfig(
      sourceId: 'com.example.crafted',
      baseUrl: Uri.parse('http://video.example.com'),
      timeout: const Duration(seconds: 5),
      retryBaseDelay: const Duration(milliseconds: 10),
      rateLimit: rateLimit,
    ),
    adapter: IOHttpClientAdapter(
      createHttpClient: () =>
          HttpClient()
            ..connectionFactory = (uri, proxyHost, proxyPort) =>
                Socket.startConnect(InternetAddress.loopbackIPv4, _server.port),
    ),
  );

  Future<void> close() => _server.close(force: true);
}

Uint8List fixture(String name) =>
    File('test/fixtures/mock_site/video/$name').readAsBytesSync();

/// 播放列表中的代理地址（非注释行与 URI 属性）。
List<Uri> proxiedUris(String playlist) => [
  for (final line in const LineSplitter().convert(playlist))
    if (line.isNotEmpty && !line.startsWith('#'))
      Uri.parse(line)
    else
      for (final m in RegExp(r'URI="([^"]*)"').allMatches(line))
        Uri.parse(m[1]!),
];

/// 一个最小的 MP4 文件头（`ftyp` 盒）后接若干字节。
Uint8List fakeMp4([int extra = 2048]) => Uint8List.fromList([
  0, 0, 0, 0x18, ...ascii.encode('ftypisom'), 0, 0, 2, 0, //
  ...ascii.encode('isomiso2'),
  for (var i = 0; i < extra; i++) i % 251,
]);

void main() {
  late MockServer server;
  late DioSourceHttpClient client;
  late MediaProxy proxy;
  late _Player player;

  setUpAll(() async => server = await MockServer.start());
  tearDownAll(() => server.close());

  setUp(() async {
    server.requests.clear();
    client = mockClient(
      server,
      sourceId: 'com.example.video',
      baseUrl: 'http://video.example.com',
      allowedHosts: const ['cdn.example.com'],
      headers: {'User-Agent': 'TsumugiTest'},
    );
    proxy = await MediaProxy.start(
      prepareTimeout: const Duration(milliseconds: 800),
    );
    player = _Player();
  });
  tearDown(() async {
    player.close();
    await proxy.close();
    client.close();
  });

  Iterable<RecordedRequest> upstream(String pathPrefix) =>
      server.requests.where((r) => r.path.startsWith(pathPrefix));

  MediaProxySession open(String url, {Map<String, String>? headers}) =>
      proxy.open(client: client, url: Uri.parse(url), headers: headers ?? {});

  group('MP4', () {
    test('经源客户端取得，带上 StreamRef.headers、默认 headers 与 Cookie，不带播放器 UA', () async {
      await client.setCookie('http://video.example.com/', 'sid', 'abc');
      final session = open(
        'http://video.example.com/video/media/clip.mp4',
        headers: {'X-Stream': '1', 'Accept-Encoding': 'br'},
      );
      expect(session.url.host, '127.0.0.1');
      expect(session.url.toString(), isNot(contains('example.com')));
      // 文件名由代理决定：只保留常见媒体扩展名。
      expect(session.url.pathSegments.last, 'media.mp4');

      final (status, headers, body) = await player.get(session.url);
      expect(status, 200);
      expect(body, fixture('clip.mp4'));
      // Content-Type 由代理决定，不透传上游的值。
      expect(headers['content-type'], 'application/octet-stream');
      expect(headers['accept-ranges'], 'bytes');

      final r = upstream('/video/media/clip.mp4').single;
      expect(r.host, 'video.example.com');
      expect(r.headers['x-stream'], '1');
      expect(r.headers['user-agent'], 'TsumugiTest');
      expect(r.headers['cookie'], contains('sid=abc'));
      // StreamRef.headers 不能覆盖 Accept-Encoding。
      expect(r.headers['accept-encoding'], 'identity');
    });

    test('Range 原样转发；从中间开始时先确认格式（一次）；根地址的 bytes=0- 不转发', () async {
      final session = open('http://video.example.com/video/media/clip.mp4');
      final clip = fixture('clip.mp4');
      final (s1, h1, b1) = await player.get(
        session.url,
        headers: {'range': 'bytes=4-7'},
      );
      expect(s1, 206);
      expect(h1['content-range'], 'bytes 4-7/${clip.length}');
      expect(utf8.decode(b1), 'ftyp');

      final (s2, _, b2) = await player.get(
        session.url,
        headers: {'range': 'bytes=100-199'},
      );
      expect(s2, 206);
      expect(b2, clip.sublist(100, 200));

      final (s3, _, b3) = await player.get(
        session.url,
        headers: {'range': 'bytes=0-'},
      );
      expect(s3, 200);
      expect(b3.length, clip.length);
      expect(upstream('/video/media/clip.mp4').map((r) => r.headers['range']), [
        'bytes=0-1023',
        'bytes=4-7',
        'bytes=100-199',
        null,
      ]);
    });

    test('HEAD 只返回响应头', () async {
      final session = open('http://video.example.com/video/media/clip.mp4');
      final (status, headers, body) = await player.get(
        session.url,
        method: 'HEAD',
      );
      expect(status, 200);
      expect(body, isEmpty);
      expect(headers['content-length'], '${fixture('clip.mp4').length}');
    });
  });

  group('HLS', () {
    test('主 / 子播放列表被改写，AES-128 分片由代理解密', () async {
      final session = open(
        'http://video.example.com/video/media/hls/master.m3u8',
      );
      final master = await player.text(session.url);
      expect(master, startsWith('#EXTM3U'));
      expect(master, isNot(contains('example.com')));
      final variant = proxiedUris(master).single;
      expect(variant.host, '127.0.0.1');
      expect(variant.pathSegments.last, 'index.m3u8');

      final media = await player.text(variant);
      expect(media, isNot(contains('example.com')));
      // 密钥由代理使用，播放器看不到 EXT-X-KEY。
      expect(media, isNot(contains('EXT-X-KEY')));
      final uris = proxiedUris(media);
      expect(uris.map((u) => u.pathSegments.last), [
        'media.ts',
        'media.ts',
        'media.ts',
      ]);
      expect(uris.toSet(), hasLength(3));
      for (final (i, u) in uris.indexed) {
        final (status, headers, plain) = await player.get(u);
        expect(status, 200);
        expect(headers['content-type'], 'application/octet-stream');
        expect(plain[0], 0x47, reason: '解密后为 MPEG-TS');
        expect(plain.length % 188, 0);
        expect(plain, isNot(fixture('hls/seg$i.ts')));
      }
      // 同一会话中密钥只取一次。
      expect(upstream('/video/media/hls/key.bin'), hasLength(1));
      expect(upstream('/video/').map((r) => r.host).toSet(), {
        'video.example.com',
      });
      // 同一地址在会话内只登记一次：再取一次播放列表得到相同的代理地址。
      expect(proxiedUris(await player.text(variant)), uris);
    });

    test('解密后的分片：重复 / 并发请求只取一次上游，Range 按明文返回 206 / 416', () async {
      // 回归：FFmpeg 会重新请求分片并在分片内续传（Range: bytes=N-）。代理曾总是从开头返回整段 200，
      // 播放器拿到的数据与请求的位置对不上，Android 真机上卡在第 2 个分片的开头（00:04）。
      final session = open(
        'http://video.example.com/video/media/hls/index.m3u8',
      );
      final seg = proxiedUris(await player.text(session.url)).last;

      final (s0, h0, plain) = await player.get(seg);
      expect(s0, 200);
      expect(h0['accept-ranges'], 'bytes');
      final total = plain.length;

      final results = await Future.wait([
        player.get(seg, headers: {'range': 'bytes=0-'}),
        player.get(seg, headers: {'range': 'bytes=1000-'}),
        player.get(seg, headers: {'range': 'bytes=188-375'}),
        player.get(seg, headers: {'range': 'bytes=-50'}),
      ]);
      final [full, resume, middle, suffix] = results;
      expect(full.$1, 206);
      expect(full.$2['content-range'], 'bytes 0-${total - 1}/$total');
      expect(full.$3, plain);
      expect(resume.$1, 206);
      expect(resume.$2['content-range'], 'bytes 1000-${total - 1}/$total');
      expect(resume.$3, plain.sublist(1000));
      expect(middle.$3, plain.sublist(188, 376));
      expect(middle.$2['content-length'], '188');
      expect(suffix.$3, plain.sublist(total - 50));

      final (s416, h416, _) = await player.get(
        seg,
        headers: {'range': 'bytes=$total-'},
      );
      expect(s416, 416);
      expect(h416['content-range'], 'bytes */$total');

      final (sHead, hHead, bHead) = await player.get(
        seg,
        method: 'HEAD',
        headers: {'range': 'bytes=1000-'},
      );
      expect(sHead, 206);
      expect(bHead, isEmpty);
      expect(hHead['content-length'], '${total - 1000}');

      // 7 次请求，上游的分片与密钥都只取了一次。
      expect(upstream('/video/media/hls/seg2.ts'), hasLength(1));
      expect(upstream('/video/media/hls/key.bin'), hasLength(1));
    });

    test('HEAD 根播放列表：返回改写后的类型与长度', () async {
      final session = open(
        'http://video.example.com/video/media/hls/master.m3u8',
      );
      final (status, headers, body) = await player.get(
        session.url,
        method: 'HEAD',
      );
      expect(status, 200);
      expect(body, isEmpty);
      expect(headers['content-type'], 'application/vnd.apple.mpegurl');
      final full = await player.get(session.url);
      expect(headers['content-length'], '${full.$3.length}');
    });

    test('需要 Referer 与 Cookie：经源会话取得的 Cookie 对密钥请求有效', () async {
      final session = open(
        'http://video.example.com/video/protected/hls/master.m3u8',
        headers: {'Referer': 'http://video.example.com/video/show/1'},
      );
      final media = await player.text(
        proxiedUris(await player.text(session.url)).single,
      );
      final seg = proxiedUris(media).first;

      final (noCookie, _, _) = await player.get(seg);
      expect(noCookie, 403, reason: '还没有 vtoken Cookie，取不到密钥');
      expect(session.lastFailure, isNull, reason: '上游 403 不是网络层错误');

      // 打开详情页时站点种下 vtoken（与真实流程一样经源客户端）。
      await client.getText('/video/show/1');
      final (status, _, plain) = await player.get(seg);
      expect(status, 200);
      expect(plain[0], 0x47);
    });

    test('经重定向取得的播放列表按最终地址解析相对路径（分片与密钥）', () async {
      final session = open(
        'http://video.example.com/redirect?to=%2Fvideo%2Fmedia%2Fhls%2Findex.m3u8',
      );
      final uris = proxiedUris(await player.text(session.url));
      final (status, _, body) = await player.get(uris.first);
      expect(status, 200);
      expect(body[0], 0x47);
      expect(upstream('/video/media/hls/key.bin'), hasLength(1));
      // 改写时探测分片内容只取开头 1 KB（加密分片只解密开头几块），之后播放器取整段。
      expect(
        upstream('/video/media/hls/seg0.ts').map((r) => r.headers['range']),
        ['bytes=0-1023', null],
      );
    });

    test('白名单外的分片、重定向到白名单外、文本“分片”都被拒绝', () async {
      final session = open(
        'http://video.example.com/video/media/hls/mixed.m3u8',
      );
      final playlist = await player.text(session.url);
      expect(playlist, isNot(contains('example')));
      final uris = proxiedUris(playlist);
      expect(uris, hasLength(4));

      final statuses = [for (final u in uris) (await player.get(u)).$1];
      // 第 1 个分片是加密的 TS，但这个列表里没有 EXT-X-KEY：密文无法识别为媒体。
      expect(statuses, [415, 403, 403, 415]);
      expect(session.lastFailure?.kind, NetworkErrorKind.hostNotAllowed);
      expect(
        server.requests.where((r) => r.host == 'outside.example.net'),
        isEmpty,
      );
      expect(upstream('/redirect'), hasLength(1));
    });

    test('人机验证：返回 403，原因记在 lastFailure', () async {
      final session = open('http://video.example.com/challenge/page');
      expect((await player.get(session.url)).$1, 403);
      expect(session.lastFailure?.kind, NetworkErrorKind.challenge);
      expect(client.session.lastChallengeUrl?.path, '/challenge/page');
    });
  });

  group('限速通道（source-spec §5）', () {
    test('rateLimit 很小时：播放列表计入 rateLimit，密钥与分片走媒体配额照常取得', () async {
      // 每 30 s 2 个：正好够主 / 子播放列表，之后再计入 rateLimit 的请求都要排队。
      const limit = RateLimitConfig(requests: 2, per: Duration(seconds: 30));
      final counting = CountingSession();
      final limited = mockClient(
        server,
        sourceId: 'com.example.video',
        baseUrl: 'http://video.example.com',
        allowedHosts: const ['cdn.example.com'],
        rateLimit: limit,
        session: counting.session,
      );
      addTearDown(limited.close);
      final session = proxy.open(
        client: limited,
        url: Uri.parse('http://video.example.com/video/media/hls/master.m3u8'),
      );

      final sw = Stopwatch()..start();
      final master = await player.text(session.url);
      final media = await player.text(proxiedUris(master).single);
      final segments = proxiedUris(media);
      // 并发请求全部分片（含首个分片触发的取密钥）。
      final results = await Future.wait([
        for (final u in segments) player.get(u),
      ]);
      for (final (status, _, _) in results) {
        expect(status, 200);
      }
      expect(sw.elapsedMilliseconds, lessThan(10000));
      expect(counting.acquiredWith(limit), 2); // master、index
      // 密钥 + 探测第一个分片的开头 + 3 个分片
      expect(counting.acquiredWith(SourceSession.mediaRateLimit), 5);

      // 与源实例共用同一个桶：此时源的请求要排队。
      final cancel = NetCancellation();
      final queued = limited.request(
        NetRequest('/echo?q=after-play', cancellation: cancel),
      );
      var done = false;
      queued.then((_) => done = true, onError: (Object _) => done = true);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(done, isFalse);
      cancel.cancel();
      await expectLater(queued, throwsA(isA<NetworkException>()));
    });

    test('单文件：确认是媒体之前计入 rateLimit，之后的区间请求走媒体配额', () async {
      const limit = RateLimitConfig(requests: 100, per: Duration(seconds: 1));
      final counting = CountingSession();
      final limited = mockClient(
        server,
        sourceId: 'com.example.video',
        baseUrl: 'http://video.example.com',
        rateLimit: limit,
        session: counting.session,
      );
      addTearDown(limited.close);

      // 从中间开始：先探测开头（未确认 → rateLimit），再取区间（已确认 → 媒体配额）。
      final s1 = proxy.open(
        client: limited,
        url: Uri.parse('http://video.example.com/video/media/clip.mp4'),
      );
      expect(
        (await player.get(s1.url, headers: {'range': 'bytes=100-199'})).$1,
        206,
      );
      expect(counting.acquiredWith(limit), 1);
      expect(counting.acquiredWith(SourceSession.mediaRateLimit), 1);

      // 从开头开始：首个请求未确认 → rateLimit；之后跳转的区间请求 → 媒体配额。
      final s2 = proxy.open(
        client: limited,
        url: Uri.parse('http://video.example.com/video/media/clip.mp4'),
      );
      expect((await player.get(s2.url)).$1, 200);
      expect(counting.acquiredWith(limit), 2);
      for (final range in ['bytes=4-7', 'bytes=500-']) {
        expect((await player.get(s2.url, headers: {'range': range})).$1, 206);
      }
      expect(counting.acquiredWith(limit), 2);
      expect(counting.acquiredWith(SourceSession.mediaRateLimit), 3);
    });

    group('排队等令牌（#47，虚拟时钟）', () {
      const limit = RateLimitConfig(requests: 1, per: Duration(seconds: 30));
      late VirtualClockSession virtual;
      late DioSourceHttpClient limited;
      setUp(() async {
        virtual = VirtualClockSession();
        limited = mockClient(
          server,
          sourceId: 'com.example.video',
          baseUrl: 'http://video.example.com',
          allowedHosts: const ['cdn.example.com'],
          rateLimit: limit,
          session: virtual.session,
        );
        // 用掉唯一的令牌：之后计入 rateLimit 的请求都要排队，直到虚拟时钟走过 30 s。
        await limited.request(const NetRequest('/echo?q=warm-up'));
      });
      tearDown(() => limited.close());

      test('排队时间不计入 prepareTimeout：排队超过它之后照常取得播放列表', () async {
        final session = proxy.open(
          client: limited,
          url: Uri.parse(
            'http://video.example.com/video/media/hls/master.m3u8',
          ),
        );
        final result = player.get(session.url);
        // 实际时间超过 prepareTimeout（800 ms）后仍在排队，没有被取消。
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        expect(session.inFlight, 1);
        virtual.clock.advance(const Duration(seconds: 30));
        final (status, _, body) = await result.timeout(
          const Duration(seconds: 5),
        );
        expect(status, 200);
        expect(utf8.decode(body), startsWith('#EXTM3U'));
        expect(virtual.acquiredWith(limit), 2);
      });

      test('排队中播放器断开：立即取消，不消耗令牌、不发出上游请求', () async {
        final session = proxy.open(
          client: limited,
          url: Uri.parse(
            'http://video.example.com/video/media/hls/master.m3u8',
          ),
        );
        final before = upstream('/video/media/hls/master.m3u8').length;
        final url = session.url;
        final raw = await Socket.connect(url.host, url.port);
        raw.write(
          'GET ${url.path} HTTP/1.1\r\nhost: ${url.host}:${url.port}\r\n\r\n',
        );
        raw.listen((_) {}, onError: (Object _) {});
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(session.inFlight, 1);
        raw.destroy();

        // 远早于 prepareTimeout（且它在排队期间暂停）就已取消。
        final deadline = DateTime.now().add(const Duration(milliseconds: 500));
        while (session.inFlight > 0 && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(session.inFlight, 0);

        // 之后的令牌留给其他请求。
        virtual.clock.advance(const Duration(seconds: 30));
        await limited.request(const NetRequest('/echo?q=next'));
        expect(virtual.acquiredWith(limit), 2);
        expect(upstream('/video/media/hls/master.m3u8').length, before);
      });

      test('AES-128 分片排队中播放器断开：共用的取数随之取消，之后的请求重新取', () async {
        final session = proxy.open(
          client: limited,
          url: Uri.parse(
            'http://video.example.com/video/media/hls/master.m3u8',
          ),
        );
        // 主 / 子播放列表计入 rateLimit（已用完）：推进虚拟时钟放行。
        final master = player.text(session.url);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        virtual.clock.advance(const Duration(seconds: 30));
        final variant = proxiedUris(await master).single;
        final media = player.text(variant);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        virtual.clock.advance(const Duration(seconds: 30));
        final segment = proxiedUris(await media)[1];
        // 探测已取得并缓存密钥；用完媒体配额，之后的分片取数都要排队。
        final mediaBucket = virtual.session.rateLimiter(
          null,
          lane: RateLimitLane.media,
        )!;
        while (await mediaBucket.acquire(
          abort: Future<void>.delayed(const Duration(milliseconds: 50)),
        )) {}
        final acquired = virtual.acquiredWith(SourceSession.mediaRateLimit);
        final hits = upstream('/video/media/hls/seg1.ts').length;

        final url = segment;
        final raw = await Socket.connect(url.host, url.port);
        raw.write(
          'GET ${url.path} HTTP/1.1\r\nhost: ${url.host}:${url.port}\r\n\r\n',
        );
        raw.listen((_) {}, onError: (Object _) {});
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(session.inFlight, 2); // 播放器请求 + 共用的取数
        raw.destroy();
        final deadline = DateTime.now().add(const Duration(milliseconds: 500));
        while (session.inFlight > 0 && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(session.inFlight, 0);

        // 被放弃的取数不消耗令牌、不发请求；再次请求时重新取得。共用的取数排队期间，等它的分片请求
        // 的时限同样暂停：排队超过 prepareTimeout（800 ms）之后照常返回。
        final again = player.get(segment);
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        expect(session.inFlight, 2);
        virtual.clock.advance(const Duration(seconds: 1));
        final (status, _, plain) = await again.timeout(
          const Duration(seconds: 5),
        );
        expect(status, 200);
        expect(plain[0], 0x47);
        expect(
          virtual.acquiredWith(SourceSession.mediaRateLimit),
          acquired + 1,
        );
        expect(upstream('/video/media/hls/seg1.ts').length, hits + 1);
      });

      test('拿到令牌之后才开始计时：之后仍受 prepareTimeout 约束', () async {
        final session = proxy.open(
          client: limited,
          url: Uri.parse('http://video.example.com/slow?ms=3000'),
        );
        final result = player.get(session.url);
        await Future<void>.delayed(const Duration(milliseconds: 1000));
        expect(session.inFlight, 1);
        final sw = Stopwatch()..start();
        virtual.clock.advance(const Duration(seconds: 30));
        final (status, _, _) = await result.timeout(const Duration(seconds: 5));
        expect(status, anyOf(502, 504));
        // 从取得令牌起约 800 ms 超时（不是排队开始时就超时，也不是等上游 3 s）。
        expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(700));
        expect(sw.elapsedMilliseconds, lessThan(2500));
      });
    });
  });

  group('构造的上游响应', () {
    late _Upstream up;
    late DioSourceHttpClient crafted;
    setUp(() async {
      up = await _Upstream.start();
      crafted = up.client();
    });
    tearDown(() async {
      crafted.close();
      await up.close();
    });

    MediaProxySession openCrafted(String path) => proxy.open(
      client: crafted,
      url: Uri.parse('http://video.example.com$path'),
    );

    test('HLS 以外的播放列表（任何编码）与文本一律 415', () async {
      const pls = '[playlist]\nFile1=http://outside.example.net/a.mp4\n';
      up
        ..bytes('/utf16.pls', [
          0xFF,
          0xFE,
          for (final c in pls.codeUnits) ...[c, 0],
        ])
        ..bytes('/plain.m3u', utf8.encode('http://outside.example.net/a.mp4\n'))
        ..bytes('/a.mpd', utf8.encode('<?xml version="1.0"?><MPD/>'))
        ..bytes('/ffconcat', utf8.encode('ffconcat version 1.0\nfile x\n'))
        ..bytes(
          '/fake.mp4',
          utf8.encode('#EXTM3U\n#EXTINF:1,\nhttp://outside.example.net/x.ts\n'),
          type: 'video/mp4',
        );
      for (final path in ['/utf16.pls', '/plain.m3u', '/a.mpd', '/ffconcat']) {
        expect((await player.get(openCrafted(path).url)).$1, 415, reason: path);
      }
      // 根地址是 HLS 播放列表时照常改写（白名单外的地址交给代理判断）。
      final hls = await player.text(openCrafted('/fake.mp4').url);
      expect(hls, isNot(contains('outside')));
    });

    test('根地址确认是媒体后换成播放列表：从开头开始的请求仍计入 rateLimit', () async {
      const limit = RateLimitConfig(requests: 100, per: Duration(seconds: 1));
      final counting = CountingSession();
      final limited = up.client(rateLimit: limit, session: counting.session);
      addTearDown(limited.close);
      var calls = 0;
      up.routes['/switch-lane'] = (req) {
        calls++;
        req.response.add(
          calls == 1
              ? fakeMp4()
              : utf8.encode('#EXTM3U\n#EXTINF:1,\nseg.ts\n#EXT-X-ENDLIST\n'),
        );
        return req.response.close();
      };
      final session = proxy.open(
        client: limited,
        url: Uri.parse('http://video.example.com/switch-lane'),
      );
      expect((await player.get(session.url)).$1, 200); // 媒体，已确认
      final hls = await player.text(session.url); // 换成了播放列表
      expect(hls, startsWith('#EXTM3U'));
      expect(counting.acquiredWith(limit), 2);
      // 改写时探测第一个分片的内容（决定分片扩展名）：分片走媒体配额。
      expect(counting.acquiredWith(SourceSession.mediaRateLimit), 1);
    });

    test('上游换了内容：从开头开始的响应每次都重新识别', () async {
      var calls = 0;
      up.routes['/switch.mp4'] = (req) {
        calls++;
        req.response.add(
          calls == 1
              ? fakeMp4()
              : utf8.encode('[playlist]\nFile1=http://outside.example.net/a\n'),
        );
        return req.response.close();
      };
      final session = openCrafted('/switch.mp4');
      expect((await player.get(session.url, method: 'HEAD')).$1, 200);
      expect((await player.get(session.url)).$1, 415);
      expect(calls, 2);
    });

    test('播放列表中的“分片”若是播放列表，不交给播放器', () async {
      up
        ..bytes('/list.m3u8', utf8.encode('#EXTM3U\n#EXTINF:1,\nnested.ts\n'))
        ..bytes(
          '/nested.ts',
          utf8.encode('#EXTM3U\n#EXTINF:1,\nhttp://outside.example.net/x.ts\n'),
        );
      final playlist = await player.text(openCrafted('/list.m3u8').url);
      final nested = proxiedUris(playlist).single;
      // 探测不出媒体：扩展名用 ts（不是上游的 m3u8），请求时照常拒绝。
      expect(nested.pathSegments.last, 'media.ts');
      expect((await player.get(nested)).$1, 415);
    });

    group('分片扩展名按内容决定（FFmpeg 7.1.1+ 的 extension_picky）', () {
      List<String> names(String playlist) =>
          proxiedUris(playlist).map((u) => u.pathSegments.last).toList();

      test('fMP4（EXT-X-MAP）：初始化分片与分片都是 .mp4，不看上游扩展名', () async {
        final moof = Uint8List.fromList([
          0, 0, 0, 0x10, ...ascii.encode('moof'), 0, 0, 0, 8, //
          ...ascii.encode('mdat'),
        ]);
        up
          ..bytes(
            '/fmp4.m3u8',
            utf8.encode(
              '#EXTM3U\n#EXT-X-MAP:URI="init.bin"\n'
              '#EXTINF:1,\na.ts\n#EXTINF:1,\nb?x=1\n#EXT-X-ENDLIST\n',
            ),
          )
          ..bytes('/init.bin', fakeMp4())
          ..bytes('/a.ts', moof)
          ..bytes('/b', moof);
        final playlist = await player.text(openCrafted('/fmp4.m3u8').url);
        expect(names(playlist), ['media.mp4', 'media.mp4', 'media.mp4']);
        for (final u in proxiedUris(playlist)) {
          expect((await player.get(u)).$1, 200);
        }
      });

      test('TS 内容在上游名为 .m3u8 / .bin 时仍为 .ts', () async {
        up
          ..bytes(
            '/ts.m3u8',
            utf8.encode(
              '#EXTM3U\n#EXTINF:1,\nseg.m3u8\n#EXTINF:1,\nseg2.bin\n',
            ),
          )
          ..bytes('/seg.m3u8', fixture('clip.ts'))
          ..bytes('/seg2.bin', fixture('clip.ts'));
        final playlist = await player.text(openCrafted('/ts.m3u8').url);
        expect(names(playlist), ['media.ts', 'media.ts']);
      });

      test('ADTS 音频（含 ID3 时间戳）为 .aac，MPEG 音频为 .mp3', () async {
        final adts = [0xFF, 0xF1, 0x50, 0x80, 0x02, 0x1F, 0xFC, 0, 0, 0];
        final id3 = [
          ...ascii.encode('ID3'), 4, 0, 0, 0, 0, 0, 4, //
          0, 0, 0, 0,
        ];
        up
          ..bytes(
            '/audio.m3u8',
            utf8.encode('#EXTM3U\n#EXTINF:1,\na0\n#EXTINF:1,\na1\n'),
          )
          ..bytes('/a0', [...id3, ...adts])
          ..bytes('/mp3.m3u8', utf8.encode('#EXTM3U\n#EXTINF:1,\nm0.aac\n'))
          ..bytes('/m0.aac', [0xFF, 0xFB, 0x90, 0x64, 0, 0, 0, 0]);
        expect(names(await player.text(openCrafted('/audio.m3u8').url)), [
          'media.aac',
          'media.aac',
        ]);
        expect(names(await player.text(openCrafted('/mp3.m3u8').url)), [
          'media.mp3',
        ]);
      });

      test('每个播放列表只探测一次：刷新沿用；第一个分片同时确认，播放器取它时不再探测', () async {
        final requests = <String?>[];
        up
          ..bytes(
            '/live.m3u8',
            utf8.encode('#EXTM3U\n#EXTINF:1,\ns0\n#EXTINF:1,\ns1\n'),
          )
          ..routes['/s0'] = (req) {
            requests.add(req.headers.value('range'));
            req.response.add(fakeMp4());
            return req.response.close();
          };
        final session = openCrafted('/live.m3u8');
        final first = await player.text(session.url);
        final second = await player.text(session.url);
        expect(names(first), ['media.mp4', 'media.mp4']);
        expect(proxiedUris(second), proxiedUris(first));
        expect(requests, ['bytes=0-1023']);
        // 已确认：从中间开始的区间请求不再单独探测开头。
        final (status, _, _) = await player.get(
          proxiedUris(first).first,
          headers: {'range': 'bytes=100-'},
        );
        expect(status, anyOf(200, 206));
        expect(requests, ['bytes=0-1023', 'bytes=100-']);
      });

      test('探测失败时用 .ts，下次刷新重新探测', () async {
        var ready = false;
        up
          ..bytes('/later.m3u8', utf8.encode('#EXTM3U\n#EXTINF:1,\nx\n'))
          ..routes['/x'] = (req) {
            if (ready) {
              req.response.add(fakeMp4());
            } else {
              req.response.statusCode = 404;
            }
            return req.response.close();
          };
        final session = openCrafted('/later.m3u8');
        expect(names(await player.text(session.url)), ['media.ts']);
        ready = true;
        expect(names(await player.text(session.url)), ['media.mp4']);
      });

      test('主播放列表与字幕播放列表不探测', () async {
        var probed = 0;
        up
          ..bytes(
            '/m.m3u8',
            utf8.encode(
              '#EXTM3U\n'
              '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="ja",URI="s.m3u8"\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=1,SUBTITLES="s"\nv.m3u8\n',
            ),
          )
          ..bytes('/s.m3u8', utf8.encode('#EXTM3U\n#EXTINF:1,\n0.vtt\n'))
          ..routes['/v.m3u8'] = (req) {
            probed++;
            req.response.statusCode = 404;
            return req.response.close();
          }
          ..routes['/0.vtt'] = (req) {
            probed++;
            req.response.add(utf8.encode('WEBVTT\n'));
            return req.response.close();
          };
        final session = openCrafted('/m.m3u8');
        await player.text(session.url);
        final subs = await player.text(
          Uri.parse(session.subtitleTracks.single.url),
        );
        expect(names(subs), ['sub.vtt']);
        expect(probed, 0);
      });

      test('AC-3 / E-AC-3 / Matroska 分片的扩展名', () async {
        final cases = {
          'ac3': [0x0B, 0x77, 0, 0, 0, 8 << 3, 0, 0],
          'eac3': [0x0B, 0x77, 0, 0, 0, 16 << 3, 0, 0],
          'mkv': [0x1A, 0x45, 0xDF, 0xA3, 0, 0, 0, 0],
        };
        for (final MapEntry(key: ext, value: bytes) in cases.entries) {
          up
            ..bytes('/$ext.m3u8', utf8.encode('#EXTM3U\n#EXTINF:1,\n$ext-0\n'))
            ..bytes('/$ext-0', bytes);
          expect(names(await player.text(openCrafted('/$ext.m3u8').url)), [
            'media.$ext',
          ], reason: ext);
        }
      });

      test('ID3 标签超出 1 KB：补读到其后的帧头（MP3 不会被叫成 .aac）', () async {
        const tagSize = 3000;
        final mp3 = [
          ...ascii.encode('ID3'), 3, 0, 0, //
          0, 0, tagSize >> 7, tagSize & 0x7F,
          for (var i = 0; i < tagSize; i++) 0,
          0xFF, 0xFB, 0x90, 0x64, 0, 0,
        ];
        final ranges = <String?>[];
        up
          ..bytes('/id3.m3u8', utf8.encode('#EXTM3U\n#EXTINF:1,\nbig\n'))
          ..routes['/big'] = (req) {
            ranges.add(req.headers.value('range'));
            req.response.add(mp3);
            return req.response.close();
          };
        expect(names(await player.text(openCrafted('/id3.m3u8').url)), [
          'media.mp3',
        ]);
        expect(ranges, ['bytes=0-1023', 'bytes=0-${10 + tagSize + 6 - 1}']);
      });

      group('AES-128', () {
        final key = Uint8List.fromList(List.generate(16, (i) => i + 1));
        final iv = Uint8List(16)..[15] = 7;
        Uint8List encrypt(List<int> plain) {
          final cipher =
              PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
                ..init(
                  true,
                  PaddedBlockCipherParameters(
                    ParametersWithIV(KeyParameter(key), iv),
                    null,
                  ),
                );
          return cipher.process(Uint8List.fromList(plain));
        }

        const playlist =
            '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k",IV=0x07\n'
            '#EXTINF:1,\ne0.bin\n#EXTINF:1,\ne1.bin\n#EXT-X-ENDLIST\n';

        test('只取并解密开头 1 KB 决定扩展名；播放器随后取整段', () async {
          final ranges = <String?>[];
          final cipherText = encrypt(fakeMp4(4000));
          up
            ..bytes('/aes.m3u8', utf8.encode(playlist))
            ..bytes('/k', key)
            ..routes['/e0.bin'] = (req) {
              ranges.add(req.headers.value('range'));
              req.response.add(cipherText);
              return req.response.close();
            };
          final uris = proxiedUris(
            await player.text(openCrafted('/aes.m3u8').url),
          );
          expect(uris.map((u) => u.pathSegments.last), [
            'media.mp4',
            'media.mp4',
          ]);
          final (status, _, plain) = await player.get(uris.first);
          expect(status, 200);
          expect(plain, fakeMp4(4000));
          expect(ranges, ['bytes=0-1023', null]);
        });

        test('取不到密钥：回落为 .ts，分片请求照常失败', () async {
          up
            ..bytes('/aes.m3u8', utf8.encode(playlist))
            ..bytes('/e0.bin', encrypt(fakeMp4()));
          final uris = proxiedUris(
            await player.text(openCrafted('/aes.m3u8').url),
          );
          expect(uris.map((u) => u.pathSegments.last), [
            'media.ts',
            'media.ts',
          ]);
          expect((await player.get(uris.first)).$1, 404);
        });

        test('密钥与分片都很慢：播放列表在 prepareTimeout 内返回（.ts）', () async {
          // 回归（本地审查 1）：加密分片的探测曾不受播放列表请求的时限约束——取密钥、取密文各自再等
          // 一个 prepareTimeout（800 ms），这里会是约 700 + 800 ms。
          final release = Completer<void>();
          addTearDown(() {
            if (!release.isCompleted) release.complete();
          });
          up
            ..bytes('/aes.m3u8', utf8.encode(playlist))
            ..routes['/k'] = (req) async {
              await Future<void>.delayed(const Duration(milliseconds: 700));
              req.response.add(key);
              return req.response.close();
            }
            ..routes['/e0.bin'] = (req) async {
              await release.future;
              return req.response.close();
            };
          final sw = Stopwatch()..start();
          final text = await player.text(openCrafted('/aes.m3u8').url);
          expect(sw.elapsedMilliseconds, lessThan(1200));
          expect(names(text), ['media.ts', 'media.ts']);
        });
      });

      test('分片迟迟不返回：播放列表在 prepareTimeout 内返回（.ts）', () async {
        final release = Completer<void>();
        addTearDown(() {
          if (!release.isCompleted) release.complete();
        });
        up
          ..bytes('/slow.m3u8', utf8.encode('#EXTM3U\n#EXTINF:1,\nslow\n'))
          ..routes['/slow'] = (req) async {
            await release.future;
            req.response.add(fakeMp4());
            return req.response.close();
          };
        final sw = Stopwatch()..start();
        final text = await player.text(openCrafted('/slow.m3u8').url);
        expect(sw.elapsedMilliseconds, lessThan(1500));
        expect(names(text), ['media.ts']);
      });

      test('EXT-X-BYTERANGE 的单文件：探测取开头 1 KB，播放器的区间照常转发', () async {
        final ranges = <String?>[];
        up
          ..bytes(
            '/single.m3u8',
            utf8.encode(
              '#EXTM3U\n#EXT-X-BYTERANGE:1000@0\n#EXTINF:1,\nall.bin\n'
              '#EXT-X-BYTERANGE:1000@1000\n#EXTINF:1,\nall.bin\n#EXT-X-ENDLIST\n',
            ),
          )
          ..routes['/all.bin'] = (req) {
            ranges.add(req.headers.value('range'));
            req.response.add(fakeMp4());
            return req.response.close();
          };
        final uris = proxiedUris(
          await player.text(openCrafted('/single.m3u8').url),
        );
        expect(uris.map((u) => u.pathSegments.last), [
          'media.mp4',
          'media.mp4',
        ]);
        await player.get(uris[1], headers: {'range': 'bytes=1000-1999'});
        // 探测只读起播分片的区间（1000 字节），不超出它。
        expect(ranges, ['bytes=0-999', 'bytes=1000-1999']);
      });

      group('起播分片在资源中间（BYTERANGE 起点不为 0）', () {
        // 资源开头是 TS，后面是 fMP4：FFmpeg 探测的是区间内的内容。
        final ts = fixture('clip.ts').sublist(0, 188 * 10);
        final object = Uint8List.fromList([...ts, ...fakeMp4(3000)]);
        final ranges = <String?>[];
        setUp(() {
          ranges.clear();
          up.routes['/obj.bin'] = (req) {
            final range = req.headers.value('range');
            ranges.add(range);
            final m = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range ?? '');
            if (m == null) {
              req.response.add(object);
            } else {
              final from = int.parse(m[1]!);
              final to = min(int.parse(m[2]!), object.length - 1);
              req.response
                ..statusCode = 206
                ..headers.set(
                  'content-range',
                  'bytes $from-$to/${object.length}',
                )
                ..add(object.sublist(from, to + 1));
            }
            return req.response.close();
          };
        });

        test('EXT-X-BYTERANGE：从区间起点探测（省略起点时接着上一个区间）', () async {
          up.bytes(
            '/mid.m3u8',
            utf8.encode(
              '#EXTM3U\n#EXT-X-BYTERANGE:500@${ts.length}\n#EXTINF:1,\nobj.bin\n'
              '#EXT-X-BYTERANGE:500\n#EXTINF:1,\nobj.bin\n#EXT-X-ENDLIST\n',
            ),
          );
          final uris = proxiedUris(
            await player.text(openCrafted('/mid.m3u8').url),
          );
          expect(
            uris.map((u) => u.pathSegments.last),
            everyElement('media.mp4'),
          );
          expect(ranges, ['bytes=${ts.length}-${ts.length + 499}']);
        });

        test('EXT-X-MAP 的 BYTERANGE：从初始化分片的区间起点探测', () async {
          up.bytes(
            '/map.m3u8',
            utf8.encode(
              '#EXTM3U\n#EXT-X-MAP:URI="obj.bin",BYTERANGE="2000@${ts.length}"\n'
              '#EXTINF:1,\nobj.bin\n#EXT-X-ENDLIST\n',
            ),
          );
          final uris = proxiedUris(
            await player.text(openCrafted('/map.m3u8').url),
          );
          expect(
            uris.map((u) => u.pathSegments.last),
            everyElement('media.mp4'),
          );
          expect(ranges, ['bytes=${ts.length}-${ts.length + 1023}']);
        });

        test('上游不按区间返回：探测失败（.ts），不会把资源开头当成区间内容', () async {
          // 这里资源开头是 MP4：若误把开头当成区间内容，会得到 .mp4。
          up
            ..routes['/obj.bin'] = (req) {
              ranges.add(req.headers.value('range'));
              req.response.add([...fakeMp4(ts.length), ...ts]);
              return req.response.close();
            }
            ..bytes(
              '/norange.m3u8',
              utf8.encode(
                '#EXTM3U\n#EXT-X-BYTERANGE:500@${ts.length}\n#EXTINF:1,\nobj.bin\n',
              ),
            );
          final uris = proxiedUris(
            await player.text(openCrafted('/norange.m3u8').url),
          );
          expect(uris.single.pathSegments.last, 'media.ts');
        });
      });

      test('包含大量空白行的播放列表能及时经代理返回', () async {
        const path = '/blank-lines.m3u8';
        up.bytes(path, utf8.encode('#EXTM3U\n${' \n' * 40000}'));
        final session = openCrafted(path);
        final watch = Stopwatch()..start();
        final playlist = await player.text(session.url);
        watch.stop();
        expect(playlist, '#EXTM3U\n');
        expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      });

      test('重定向后的长地址下，过多短相对地址及时返回 502', () async {
        const path = '/long-base.m3u8';
        final directory = '/${'p' * 4096}';
        final target = '$directory/index.m3u8';
        up.routes[path] = (req) {
          req.response
            ..statusCode = HttpStatus.found
            ..headers.set(HttpHeaders.locationHeader, target);
          return req.response.close();
        };
        final many = utf8.encode(
          '#EXTM3U\n'
          '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="s",URI="sub.m3u8"\n'
          '${'a\n' * (MediaProxySession.maxEntries * 2)}',
        );
        final session = openCrafted(path);
        for (final cachedExtension in [false, true]) {
          if (cachedExtension) {
            up
              ..bytes(target, utf8.encode('#EXTM3U\n#EXTINF:1,\nwarm\n'))
              ..bytes('$directory/warm', fakeMp4());
            expect(await player.text(session.url), contains('media.mp4'));
          }
          up.bytes(target, many);
          final watch = Stopwatch()..start();
          final (status, _, _) = await player.get(session.url);
          expect(status, HttpStatus.badGateway);
          expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
          expect(session.subtitleTracks, isEmpty);
        }
      });

      test('直播探测 FFmpeg 起播的倒数第 3 个分片；点播探测第一个；部分分片不算', () async {
        final probed = <String>[];
        for (final p in ['/l0', '/l1', '/l2', '/l3', '/part']) {
          up.routes[p] = (req) {
            probed.add(p);
            req.response.add(fakeMp4());
            return req.response.close();
          };
        }
        const segments =
            '#EXT-X-PRELOAD-HINT:TYPE=PART,URI="part"\n'
            '#EXTINF:1,\nl0\n#EXTINF:1,\nl1\n#EXTINF:1,\nl2\n#EXTINF:1,\nl3\n'
            '#EXT-X-PART:DURATION=0.5,URI="part"\n';
        up
          ..bytes('/live4.m3u8', utf8.encode('#EXTM3U\n$segments'))
          ..bytes(
            '/vod4.m3u8',
            utf8.encode('#EXTM3U\n$segments#EXT-X-ENDLIST\n'),
          )
          ..bytes(
            '/parts.m3u8',
            utf8.encode('#EXTM3U\n#EXT-X-PART:DURATION=0.5,URI="part"\n'),
          );
        expect(
          names(await player.text(openCrafted('/live4.m3u8').url)),
          everyElement('media.mp4'),
        );
        expect(probed, ['/l1']);
        await player.text(openCrafted('/vod4.m3u8').url);
        expect(probed, ['/l1', '/l0']);
        // 只有部分分片：不探测（FFmpeg 不支持低延迟分片）。
        expect(names(await player.text(openCrafted('/parts.m3u8').url)), [
          'media.ts',
        ]);
        expect(probed, ['/l1', '/l0']);
      });

      test(
        '探测一直失败：最多探测 ${MediaProxySession.maxSegmentProbes} 次，之后固定为 .ts',
        () async {
          var probes = 0;
          up
            ..bytes('/dead.m3u8', utf8.encode('#EXTM3U\n#EXTINF:1,\ngone\n'))
            ..routes['/gone'] = (req) {
              probes++;
              req.response.statusCode = 404;
              return req.response.close();
            };
          final session = openCrafted('/dead.m3u8');
          for (var i = 0; i < 4; i++) {
            expect(names(await player.text(session.url)), ['media.ts']);
          }
          expect(probes, MediaProxySession.maxSegmentProbes);
        },
      );
    });

    test('大量字幕轨且最高变体不引用字幕组：主播放列表只扫描一遍（审查意见：不能每条重扫）', () async {
      final master = StringBuffer('#EXTM3U\n');
      for (var i = 0; i < MediaProxySession.maxEntries - 1; i++) {
        master.write(
          '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="g",NAME="n$i",URI="s$i.m3u8"\n',
        );
      }
      master.write('#EXT-X-STREAM-INF:BANDWIDTH=9\nv.m3u8\n');
      up.bytes('/many.m3u8', utf8.encode('$master'));
      final session = openCrafted('/many.m3u8');
      final watch = Stopwatch()..start();
      final out = await player.text(session.url);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      expect(out, isNot(contains('TYPE=SUBTITLES')));
      expect(
        session.subtitleTracks,
        hasLength(MediaProxySession.maxSubtitleTracks),
      );
    });

    test('多个字幕组：只列播放器会选的变体（BANDWIDTH 最高）引用的那一组', () async {
      up.bytes(
        '/groups.m3u8',
        utf8.encode(
          '#EXTM3U\n'
          '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="lo",NAME="中文",URI="lo/zh.m3u8"\n'
          '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="hi",NAME="中文",URI="hi/zh.m3u8"\n'
          '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="hi",NAME="English",URI="hi/en.m3u8"\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=100,SUBTITLES="lo"\nlo.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=900,SUBTITLES="hi"\nhi.m3u8\n',
        ),
      );
      final session = openCrafted('/groups.m3u8');
      await player.text(session.url);
      expect(
        [for (final t in session.subtitleTracks) (t.groupId, t.name)],
        [('hi', '中文'), ('hi', 'English')],
      );
    });

    test('字幕播放列表中的 WebVTT 可以取得，其他文本不行', () async {
      up
        ..bytes(
          '/master.m3u8',
          utf8.encode(
            '#EXTM3U\n'
            '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="ja",URI="subs.m3u8"\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=1,SUBTITLES="s"\nv.m3u8\n',
          ),
        )
        ..bytes(
          '/subs.m3u8',
          utf8.encode('#EXTM3U\n#EXTINF:1,\n0.vtt\n#EXTINF:1,\n1.vtt\n'),
        )
        ..bytes(
          '/0.vtt',
          utf8.encode('WEBVTT\n\n00:00.000 --> 00:01.000\nhi\n'),
        )
        ..bytes('/1.vtt', utf8.encode('[playlist]\nFile1=http://x/\n'));
      final session = openCrafted('/master.m3u8');
      final master = await player.text(session.url);
      // 字幕轨不交给播放器（#84）：主播放列表中只剩变体，字幕轨记在会话上。
      expect(master, isNot(contains('EXT-X-MEDIA')));
      expect(proxiedUris(master), hasLength(1));
      final track = session.subtitleTracks.single;
      expect(track.name, 'ja');
      expect(track.language, isNull);
      final subs = await player.text(Uri.parse(track.url));
      final [vtt, bad] = proxiedUris(subs);
      expect(vtt.pathSegments.last, 'sub.vtt');
      final (status, headers, body) = await player.get(vtt);
      expect(status, 200);
      expect(headers['content-type'], startsWith('text/vtt'));
      expect(utf8.decode(body), startsWith('WEBVTT'));
      expect((await player.get(bad)).$1, 415);
    });

    test('MAP 分片仅在本轨 MAP 确认为 WebVTT 后向字幕层放行', () async {
      const app = {hlsSubtitleRequestHeader: '1'};
      up
        ..bytes(
          '/master.m3u8',
          utf8.encode(
            '#EXTM3U\n'
            '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="x",URI="subs.m3u8"\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=1,SUBTITLES="s"\nv.m3u8\n',
          ),
        )
        ..bytes(
          '/subs.m3u8',
          utf8.encode(
            '#EXTM3U\n#EXTINF:1,\nbody.vtt\n'
            '#EXT-X-MAP:URI="ok.vtt"\n#EXTINF:1,\nbody.vtt\n'
            '#EXT-X-MAP:URI="bad.vtt"\n#EXTINF:1,\nbody.vtt\n',
          ),
        )
        ..bytes('/ok.vtt', utf8.encode('WEBVTT\n\n'))
        ..bytes('/bad.vtt', utf8.encode('<html>bad</html>'))
        ..bytes('/body.vtt', utf8.encode('00:00.000 --> 00:01.000\n字幕\n'));
      final session = openCrafted('/master.m3u8');
      await player.text(session.url);
      final list = await player.text(
        Uri.parse(session.subtitleTracks.single.url),
      );
      final [bare, goodMap, good, badMap, bad] = proxiedUris(list);
      expect((await player.get(bare, headers: app)).$1, 415);
      expect((await player.get(good, headers: app)).$1, 415);
      expect((await player.get(goodMap, headers: app)).$1, 200);
      expect((await player.get(good)).$1, 403);
      expect((await player.get(good, headers: app)).$1, 200);
      expect((await player.get(badMap, headers: app)).$1, 415);
      expect((await player.get(bad, headers: app)).$1, 415);
    });

    test('有效 MAP + HTML 正文：代理放行，字幕层拒绝全部坏片', () async {
      const app = {hlsSubtitleRequestHeader: '1'};
      const html = '<html>error</html>';
      up
        ..bytes(
          '/master.m3u8',
          utf8.encode(
            '#EXTM3U\n'
            '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="x",URI="subs.m3u8"\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=1,SUBTITLES="s"\nv.m3u8\n',
          ),
        )
        ..bytes(
          '/subs.m3u8',
          utf8.encode(
            '#EXTM3U\n#EXT-X-MAP:URI="init.vtt"\n'
            '#EXTINF:1,\nerror.vtt\n#EXTINF:1,\nerror2.vtt\n',
          ),
        )
        ..bytes('/init.vtt', utf8.encode('WEBVTT\n\n'))
        ..bytes('/error.vtt', utf8.encode(html))
        ..bytes('/error2.vtt', utf8.encode(html));
      final session = openCrafted('/master.m3u8');
      await player.text(session.url);
      final playlist = Uri.parse(session.subtitleTracks.single.url);
      final [init, bad, _] = proxiedUris(await player.text(playlist));
      expect((await player.get(init, headers: app)).$1, 200);
      final (status, _, body) = await player.get(bad, headers: app);
      expect((status, utf8.decode(body)), (200, html));
      await expectLater(
        loadHlsSubtitles(playlist, presentationStart: Duration.zero),
        throwsA(isA<SubtitleFormatException>()),
      );
    });

    test('gzip 由客户端解压后照常返回（不带长度）；其他编码 502', () async {
      final mp4 = fakeMp4();
      up
        ..routes['/gz.mp4'] = (req) {
          req.response.headers
            ..set('content-type', 'video/mp4')
            ..set('content-encoding', 'gzip');
          req.response.add(gzip.encode(mp4));
          return req.response.close();
        }
        ..bytes('/br.mp4', mp4, headers: {'content-encoding': 'br'});
      final (s1, h1, b1) = await player.get(openCrafted('/gz.mp4').url);
      expect(s1, 200);
      expect(b1, mp4);
      expect(h1['content-length'], isNull);
      expect((await player.get(openCrafted('/br.mp4').url)).$1, 502);
    });

    test('密钥或填充错误的 AES-128 分片 502；密文“解密”成文本则 415', () async {
      up
        ..bytes(
          '/enc.m3u8',
          utf8.encode(
            '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k.bin",IV=0x01\n'
            '#EXTINF:1,\nbad.ts\n#EXTINF:1,\nshort.ts\n',
          ),
        )
        ..bytes('/k.bin', utf8.encode('0123456789abcdef'))
        ..bytes('/bad.ts', List.filled(64, 7))
        ..bytes('/short.ts', List.filled(10, 7));
      final uris = proxiedUris(await player.text(openCrafted('/enc.m3u8').url));
      expect([for (final u in uris) (await player.get(u)).$1], [502, 502]);
    });

    test('AES-128 与 EXT-X-BYTERANGE 同时出现：不支持（403）', () async {
      up.bytes(
        '/br.m3u8',
        utf8.encode(
          '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k.bin"\n'
          '#EXT-X-BYTERANGE:100@0\n#EXTINF:1,\nall.ts\n',
        ),
      );
      final uris = proxiedUris(await player.text(openCrafted('/br.m3u8').url));
      expect((await player.get(uris.single)).$1, 403);
    });

    test('等待上游响应体时播放器断开：立即取消上游（不等 prepareTimeout）', () async {
      final released = Completer<void>();
      up.routes['/hang.mp4'] = (req) async {
        // 只发响应头，迟迟不发响应体。
        req.response.headers.set('content-type', 'video/mp4');
        await req.response.flush();
        await released.future;
        await req.response.close();
      };
      final session = openCrafted('/hang.mp4');
      final raw = HttpClient();
      final req = await raw.getUrl(session.url);
      final pending = req.close().then((_) {}, onError: (Object _) {});
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(session.inFlight, 1);
      req.abort();
      await pending;
      final deadline = DateTime.now().add(const Duration(milliseconds: 400));
      while (session.inFlight > 0 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(session.inFlight, 0);
      released.complete();
      raw.close(force: true);
    });

    test('发送响应体期间播放器断开：立即取消上游，上游连接被关闭', () async {
      // 上游接管 socket 自己写（dart:io 的 HttpResponse 在连接被对方关闭后写入仍“成功”，
      // 看不出连接是否还在）：慢速持续写 TS 数据，读到 EOF / 写入失败即视为连接已关闭。
      final upstreamClosed = Completer<void>();
      var written = 0;
      up.routes['/endless.ts'] = (req) async {
        final socket = await req.response.detachSocket(writeHeaders: false);
        void closed([Object? _]) {
          if (!upstreamClosed.isCompleted) upstreamClosed.complete();
        }

        socket.listen((_) {}, onDone: closed, onError: closed);
        socket.done.then(closed, onError: closed);
        socket.write(
          'HTTP/1.1 200 OK\r\ncontent-type: video/mp2t\r\n'
          'content-length: ${64 * 1024 * 1024}\r\n\r\n',
        );
        // TS 包（188 字节，以 0x47 开头）。
        final chunk = Uint8List.fromList([
          for (var i = 0; i < 188 * 348; i++) i % 188 == 0 ? 0x47 : 0,
        ]);
        try {
          while (!upstreamClosed.isCompleted && written < 64 * 1024 * 1024) {
            socket.add(chunk);
            await socket.flush();
            written += chunk.length;
            await Future<void>.delayed(const Duration(milliseconds: 2));
          }
        } catch (e) {
          closed(e);
        }
        socket.destroy();
      };
      final session = openCrafted('/endless.ts');

      // 播放器：原始 socket，读到一部分响应体后直接断开。
      final url = session.url;
      final player = await Socket.connect(url.host, url.port);
      player.write(
        'GET ${url.path} HTTP/1.1\r\nhost: ${url.host}:${url.port}\r\n\r\n',
      );
      var received = 0;
      final enough = Completer<void>();
      final sub = player.listen((c) {
        received += c.length;
        if (received > 512 * 1024 && !enough.isCompleted) enough.complete();
      });
      await enough.future.timeout(const Duration(seconds: 5));
      expect(upstreamClosed.isCompleted, isFalse);
      await sub.cancel();
      player.destroy();

      await upstreamClosed.future.timeout(const Duration(seconds: 3));
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (session.inFlight > 0 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(session.inFlight, 0);
      expect(written, lessThan(64 * 1024 * 1024));
    });

    test('关闭会话取消进行中的请求', () async {
      final released = Completer<void>();
      up.routes['/hang2.mp4'] = (req) async {
        await req.response.flush();
        await released.future;
        await req.response.close();
      };
      final session = openCrafted('/hang2.mp4');
      final result = player.get(session.url);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      session.close();
      final (status, _, _) = await result.timeout(const Duration(seconds: 2));
      expect(status, anyOf(404, 502));
      expect(session.inFlight, 0);
      released.complete();
    });
  });

  test('非 http(s) 地址得到总是 403 的代理地址', () async {
    final session = open('file:///etc/passwd');
    expect((await player.get(session.url)).$1, 403);
  });

  test('上游错误状态原样返回；白名单外的根地址为 403', () async {
    expect(
      (await player.get(open('http://video.example.com/status/404').url)).$1,
      404,
    );
    final outside = open('http://outside.example.net/a.mp4');
    expect((await player.get(outside.url)).$1, 403);
    expect(outside.lastFailure?.kind, NetworkErrorKind.hostNotAllowed);
    expect(
      server.requests.where((r) => r.host == 'outside.example.net'),
      isEmpty,
    );
  });

  test('未知令牌 / 编号、关闭后的会话返回 404；只接受 GET / HEAD', () async {
    final session = open('http://video.example.com/video/media/clip.mp4');
    final seg = session.url.pathSegments;
    final base = session.url;
    expect(
      (await player.get(base.replace(pathSegments: ['x' * 32, ...seg.skip(1)])))
          .$1,
      404,
    );
    expect(
      (await player.get(base.replace(pathSegments: [seg[0], '7', seg[2]]))).$1,
      404,
    );
    expect((await player.get(base, method: 'POST')).$1, 405);
    session.close();
    expect((await player.get(base)).$1, 404);
  });
}
