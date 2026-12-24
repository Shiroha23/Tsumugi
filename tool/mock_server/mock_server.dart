/// 本地 mock HTTP 服务器：用 `test/fixtures/mock_site/` 中的虚构页面模拟漫画 / 小说站点，
/// 供单元测试与手动调试规则使用，不访问任何外部网络。
///
/// 服务器不区分 Host（任何虚构主机名都映射到同一套路由），请求的 Host 会记录在
/// [MockServer.requests] 中，并在 `/echo` 中返回。
///
/// 路由：
///
/// | 路径 | 说明 |
/// |---|---|
/// | `GET /comic/search?q=&page=` | 漫画搜索（第 1、2 页有结果，之后为空页） |
/// | `GET /comic/explore/<latest\|rank>?page=` | 漫画发现页分类：`latest` 第 1、2 页有结果，`rank` 只有第 1 页；之后为空页，未知分类 404 |
/// | `GET /comic/book/1` | 漫画详情（章节倒序） |
/// | `GET /comic/book/1/chapter/1` | 漫画章节（图片列表） |
/// | `GET /novel/search?q=` | 小说搜索 |
/// | `GET /novel/book/1` | 小说详情 |
/// | `GET /novel/book/1/chapter/1?p=1\|2` | 小说章节（章节内分页） |
/// | `GET /novel/book/1/chapter/2` | 小说章节（无分页） |
/// | `GET /api/search?q=&page=` | JSON 搜索 API（分页） |
/// | `GET /api/book/b101` | JSON 详情 API |
/// | `GET /app/home/banner`、`/app/home/genres`、`/app/home/hot`、`/app/home/new` | 源应用首页：横幅、题材链接、热门行、新作网格 |
/// | `GET /app/ranking?period=day\|week\|month` | 源应用排行，按周期排序 |
/// | `GET /app/browse/tags`、`/app/browse?genre=&region=&sort=&tag=&page=` | 动态选项、组合筛选及两页结果 |
/// | `GET /app/updates?page=`、`/app/author?id=&page=` | 更新与作者作品 |
/// | `GET /app/search?q=&page=`、`/app/book/<id>`、`/app/chapter/1` | 搜索、详情（带作者跳转）与漫画章节 |
/// | `GET /gbk/search?q=` | GBK 编码的小说搜索页：`Content-Type` 不带 charset，只靠 `<meta http-equiv>`（gb2312） |
/// | `GET /gbk/book/1` | GBK 小说详情：不带 charset，只靠 `<meta charset="gbk">` |
/// | `GET /gbk/book/1/chapter/1\|2` | GBK 章节：`Content-Type: text/html; charset=GBK` |
/// | `GET /gbk/mislabeled/chapter/1` | 同第 1 章，但响应头错误地声明 `charset=utf-8`（测试显式 `charset`） |
/// | `GET /big5/book/1` | Big5 小说详情：`Content-Type: text/html; charset=Big5` |
/// | `GET /big5/book/1/meta-only` | 同上，但不带 charset，只靠 `<meta charset="big5">` |
/// | `GET /static/*`、`GET /covers/*`、`GET /pages/*` | 1×1 PNG |
/// | `GET /repo/<目录>/<路径>` | `test/fixtures/repository/<目录>/` 中的规则仓库索引与清单，按字节原样返回（索引中记录了 sha256） |
/// | `GET /repo/live/<路径>` | 同上，目录为 [MockServer.liveRepository]（默认 `flow-v1`，测试改为 `flow-v2` 模拟“发布新版本”） |
/// | `* /echo` | 以 JSON 返回 method / host / path / query / headers / cookies / body |
/// | `POST /login`（form：user、pass=secret） | 成功时 `Set-Cookie: session=…` 并 303 到 `/members` |
/// | `GET /members` | 需要 `session` Cookie，否则 401 |
/// | `GET /token/login`、`/token/blank`、`/token/me` | 网页存储登录页、空白页与 Bearer 令牌接口 |
/// | `GET /cookie/set?name=&value=` | 设置任意 Cookie |
/// | `GET /challenge` | 403 + `cf-mitigated: challenge` 响应头 |
/// | `GET /challenge/page` | 无 `verified` Cookie 时 503 + 含验证表单的页面，有则 200 |
/// | `POST /challenge/verify` | 设置 HttpOnly 的 `verified=1` 并 303 到 `/challenge/page`（手动验证用） |
/// | `GET /login` | 登录表单（POST 到 `/login`，密码 secret） |
/// | `GET /` | 首页：验证 / 登录 / 白名单外链接 |
/// | `GET /gated/<path>` | 有 `verified` Cookie 时等同 `<path>`，否则 503 验证页 |
/// | `GET /members-only/<path>` | 有 `session` Cookie 时等同 `<path>`，否则 401 |
/// | `GET /slow?ms=` | 延迟 ms 毫秒后响应 |
/// | `GET /slow-body?ms=` | 先发送响应头，延迟后再发送响应体 |
/// | `GET /status/<code>` | 返回指定状态码 |
/// | `* /flaky?key=&fail=N&status=503` | 同一 key 的前 N 次返回 status（默认 503），之后 200 |
/// | `GET /drop` | 不发送响应直接断开连接 |
/// | `GET /large?bytes=N&status=200` | N 字节响应体（可指定状态码） |
/// | `GET /chunked?bytes=N&chunk=K&ms=D&length=1&key=` | N 字节响应体，每 K 字节 flush 一次、间隔 D 毫秒（慢速分块）；`length=0` 时不带 `Content-Length`。连接被客户端中止时停止发送，已发送字节数记入 `chunkedSent` |
/// | `* /redirect?to=<url>&status=302` | 重定向到任意地址（相对或绝对） |
/// | `GET /redirect/chain?n=N` | 连续重定向 N 次后到 `/echo` |
/// | `GET /redirect/outside` | 302 到虚构的白名单外主机 `outside.example.net` |
/// | `GET /video/search?q=` | 视频搜索（一部虚构剧集） |
/// | `GET /video/show/1` | 视频详情（6 集，第 5、6 集为诊断用的 MPEG-TS）；种下 `vtoken=1` Cookie |
/// | `GET /video/show/1/ep/1..6` | 剧集页：`<video><source src=…>` 指向下面的素材 |
/// | `GET\|HEAD /video/media/<文件>` | `test/fixtures/mock_site/video/` 中的测试视频（`clip.mp4`、`hls/*`）与字幕（`subs/*`），支持 `Range` |
/// | `GET\|HEAD /video/noetag/<文件>` | 同 `/video/media/`，但不带 `ETag` / `Last-Modified`（单文件下载无校验值时不续传） |
/// | `GET\|HEAD /video/protected/<文件>` | 同上，但要求 `Referer` 的路径以 `/video/` 开头（否则 403）；`hls/key.bin` 另需 `vtoken` Cookie |
/// | `GET /video/api/search?q=` | 视频 JSON 接口（脚本源）：搜索，一部多线路的虚构剧集 |
/// | `GET /video/api/show/2` | JSON 详情：两条线路（A：需要 Referer / Cookie；B：无保护）各 3 集；种下 `vtoken=1` Cookie |
/// | `PROPFIND\|MKCOL\|GET\|PUT /dav/<路径>` | 内存中的最小 WebDAV（Basic 认证 `alice` / `secret`，ETag、`If-Match` / `If-None-Match`、412），见 [MockWebDav] |
/// | `GET /video/api/play/<a\|b>/<1..3>` | JSON 剧集：两个清晰度（`720p` 为带 HLS 字幕轨的 AES-128 HLS，`360p` 为 MP4）与 5 条外挂字幕（含 GBK 编码的 srt 与伪装成 srt 的 HTML） |
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http2/http2.dart';
import 'package:http2/multiprotocol_server.dart';
// 测试对端用内部队列发出公开 API 无法指定的 RST_STREAM / GOAWAY。
// ignore: implementation_imports
import 'package:http2/src/flowcontrol/queue_messages.dart';
// ignore: implementation_imports
import 'package:http2/src/streams/stream_handler.dart';
import 'package:pointycastle/export.dart'
    show
        AESEngine,
        CBCBlockCipher,
        KeyParameter,
        PKCS7Padding,
        PaddedBlockCipherImpl,
        PaddedBlockCipherParameters,
        ParametersWithIV;

part 'mock_http2.dart';

/// 仅用于回环地址上的网页存储测试。
const mockLoginToken = 'example-local-storage-token';

class MockServer {
  MockServer._(
    this._server,
    this.fixturesDir,
    this.rewriteFictionalHosts,
    this.testControl,
  );

  /// 在设备上运行集成测试用（`main.dart --test-control`）：开启 `/__test/*` 控制接口——
  /// `GET /__test/requests`（已记录的请求，JSON）、`POST /__test/reset`（清空请求记录与计数器）、
  /// `POST /__test/repo-live?dir=<目录>`（设置 [liveRepository]）、
  /// `GET /__test/fixture?path=<test/fixtures 下的相对路径>`（原样返回测试数据，如虚构源清单）、
  /// `POST /__test/offline?on=1|0`（模拟断网，见 [offline]）。
  /// 控制接口的请求本身不记录。设备读不到电脑上的 `test/fixtures/`，测试经这些接口取数据与断言请求。
  final bool testControl;

  /// 手动调试模式：把页面 / JSON 中虚构的图片主机（[fictionalImageOrigin]）换成本次请求所用的地址，
  /// 这样在桌面或真机上直接访问本服务器时，封面与漫画页也能加载。
  ///
  /// 单元测试不开启：测试通过自定义连接把虚构主机名接到本服务器，并断言虚构主机名本身。
  final bool rewriteFictionalHosts;

  /// 页面与 JSON 中的虚构图片主机；`/covers/*`、`/pages/*` 在任意主机名下都会返回图片。
  static const fictionalImageOrigin = 'http://img.example.com';

  /// 开启 [rewriteFictionalHosts] 时，每个响应要改写成的地址。
  final _rewriteTo = Expando<String>();

  final HttpServer _server;
  _CleartextProtocols? _cleartext;
  MultiProtocolHttpServer? _tls;
  HttpServer? _tlsH1;
  final _h2ConnectionIds = Expando<int>();
  final _h2Faults = <String>{};
  final h2Cancellations = <String, int>{};
  int h2Connections = 0;
  int activeH2Connections = 0;

  /// `test/fixtures/mock_site` 目录。
  final Directory fixturesDir;

  /// 收到的全部请求（按到达顺序），便于断言重试次数、Host 等。
  final List<RecordedRequest> requests = [];

  final Map<String, int> _flakyCounters = {};

  /// `/repo/live/` 对应的 `test/fixtures/repository/` 子目录。
  String liveRepository = defaultLiveRepository;
  static const defaultLiveRepository = 'flow-v1';

  /// 模拟断网（下载后离线阅读的集成测试）：除 `/__test/*` 控制接口外，所有连接不发送响应直接断开，
  /// 也不记入 [requests]。`POST /__test/reset` 时恢复。
  bool offline = false;

  /// `/dav/` 下的最小 WebDAV 服务器（M6 同步测试用，见 [MockWebDav]）。
  final dav = MockWebDav();

  /// `/chunked?key=` 每个 key 已 flush 出去的字节数（测试用来确认超限后服务端停止发送）。
  final Map<String, int> chunkedSent = {};

  int get port => _server.port;
  int? get tlsPort => _tls?.port;
  int? get tlsH1Port => _tlsH1?.port;

  static SecurityContext testTlsContext([
    String directory = 'test/fixtures/tls',
  ]) => SecurityContext()
    ..useCertificateChain('$directory/server.pem')
    ..usePrivateKey('$directory/server.key');

  /// 例如 `http://127.0.0.1:54321`。
  Uri get origin => Uri(scheme: 'http', host: _server.address.host, port: port);

  /// [port] 为 0 时使用随机端口。[fixturesDir] 默认为当前目录下的 `test/fixtures/mock_site`。
  static Future<MockServer> start({
    int port = 0,
    InternetAddress? address,
    String? fixturesDir,
    bool rewriteFictionalHosts = false,
    bool testControl = false,
    SecurityContext Function()? tlsContext,
    int? tlsPort,
    int? tlsH1Port,
    ServerSettings? h2Settings,
  }) async {
    final dir = Directory(fixturesDir ?? 'test/fixtures/mock_site');
    if (!dir.existsSync()) {
      throw StateError('fixtures directory not found: ${dir.absolute.path}');
    }
    final bindAddress = address ?? InternetAddress.loopbackIPv4;
    final enableTls =
        tlsContext != null || tlsPort != null || tlsH1Port != null;
    final cleartext = enableTls
        ? await _CleartextProtocols.bind(bindAddress, port, h2Settings)
        : null;
    final server = cleartext?.http ?? await HttpServer.bind(bindAddress, port);
    final mock = MockServer._(server, dir, rewriteFictionalHosts, testControl);
    mock._cleartext = cleartext;
    server.listen(mock._handle);
    cleartext?.serve((stream) => mock._handleH2(stream, 'h2c'));
    try {
      final context = tlsContext ?? testTlsContext;
      if (tlsPort != null || (tlsContext != null && tlsH1Port == null)) {
        final tls = mock._tls = await MultiProtocolHttpServer.bind(
          bindAddress,
          tlsPort ?? 0,
          context(),
          settings: h2Settings,
        );
        tls.startServing(
          mock._handle,
          (stream) => mock._handleH2(stream, 'h2'),
          onError: (dynamic _, StackTrace _) {},
        );
      }
      if (tlsH1Port != null) {
        mock._tlsH1 =
            await HttpServer.bindSecure(bindAddress, tlsH1Port, context())
              ..listen(mock._handle);
      }
      return mock;
    } catch (_) {
      await mock.close();
      rethrow;
    }
  }

  Future<void> close() async {
    await Future.wait([
      _server.close(force: true),
      if (_cleartext case final cleartext?) cleartext.close(),
      if (_tls case final tls?) tls.close(force: true),
      if (_tlsH1 case final tlsH1?) tlsH1.close(force: true),
    ]);
  }

  /// 路径等于 [path] 的请求次数。
  int hits(String path) => requests.where((r) => r.path == path).length;

  Future<void> _handle(HttpRequest req) async {
    final rawBody = await req.fold<BytesBuilder>(
      BytesBuilder(copy: false),
      (b, chunk) => b..add(chunk),
    );
    final bytes = rawBody.takeBytes();
    final isDav = req.uri.path == '/dav' || req.uri.path.startsWith('/dav/');
    // WebDAV 的请求体是二进制（gzip），不按文本解码。
    final body = isDav
        ? '<${bytes.length} bytes>'
        : utf8.decode(bytes, allowMalformed: true);
    if (testControl && req.uri.path.startsWith('/__test/')) {
      return _testControl(req);
    }
    if (offline) {
      (await req.response.detachSocket(writeHeaders: false)).destroy();
      return;
    }
    requests.add(
      RecordedRequest(
        protocol: 'http/${req.protocolVersion}',
        method: req.method,
        host: req.headers.host ?? '',
        path: req.uri.path,
        query: req.uri.queryParameters,
        headers: {
          for (final MapEntry(:key, :value) in _headerMap(req.headers).entries)
            key: value.join(', '),
        },
        body: body,
      ),
    );
    try {
      if (isDav) return await dav.handle(req, bytes);
      await _route(req, body);
    } catch (e, st) {
      stderr.writeln('mock_server: ${req.method} ${req.uri} failed: $e\n$st');
      try {
        req.response.statusCode = 500;
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> _testControl(HttpRequest req) async {
    final res = req.response;
    switch ((req.method, req.uri.path)) {
      case ('GET', '/__test/requests'):
        return _json(res, [
          for (final r in requests)
            {
              'method': r.method,
              'protocol': r.protocol,
              'host': r.host,
              'path': r.path,
              'query': r.query,
              'headers': r.headers,
              'body': r.body,
            },
        ]);
      case ('POST', '/__test/reset'):
        requests.clear();
        videoRevision = 0;
        _flakyCounters.clear();
        _h2Faults.clear();
        h2Cancellations.clear();
        liveRepository = defaultLiveRepository;
        offline = false;
        dav.reset();
        return res.close();
      case ('POST', '/__test/repo-live'):
        final dir = req.uri.queryParameters['dir'] ?? '';
        if (!RegExp(r'^[\w-]+$').hasMatch(dir)) {
          res.statusCode = HttpStatus.badRequest;
          return res.close();
        }
        liveRepository = dir;
        return res.close();
      case ('POST', '/__test/offline'):
        offline = req.uri.queryParameters['on'] != '0';
        return res.close();
      case ('GET', '/__test/fixture'):
        final rel = req.uri.queryParameters['path'] ?? '';
        // 只允许 test/fixtures 下的普通相对路径。
        if (!RegExp(r'^[\w.-]+(/[\w.-]+)*$').hasMatch(rel) ||
            rel.split('/').any((s) => s == '..' || s == '.')) {
          res.statusCode = HttpStatus.badRequest;
          return res.close();
        }
        final file = File('${fixturesDir.parent.path}/$rel');
        if (!file.existsSync()) {
          res.statusCode = HttpStatus.notFound;
          return res.close();
        }
        res.add(await file.readAsBytes());
        return res.close();
    }
    res.statusCode = HttpStatus.notFound;
    return res.close();
  }

  /// 虚构源固定写的地址；[_source] 会把它换成请求实际使用的地址。
  static const fixtureOrigin = 'http://127.0.0.1:8080';

  Future<void> _source(HttpRequest req, String name) async {
    final res = req.response;
    final dir = Directory(
      '${fixturesDir.parent.path}${Platform.pathSeparator}sources',
    );
    if (name.isEmpty) {
      final files =
          dir
              .listSync()
              .whereType<File>()
              .map((f) => f.uri.pathSegments.last)
              .where((n) => n.endsWith('.json'))
              .toList()
            ..sort();
      res.headers.contentType = ContentType.html;
      res.write(
        '<!doctype html><meta charset="utf-8"><title>sources</title><ul>'
        '${files.map((f) => '<li><a href="/sources/$f">$f</a></li>').join()}'
        '</ul>',
      );
      return res.close();
    }
    // 只允许目录内的 .json 文件名，防止路径穿越。
    if (!RegExp(r'^[A-Za-z0-9._-]+\.json$').hasMatch(name)) {
      res.statusCode = HttpStatus.badRequest;
      return res.close();
    }
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    if (!file.existsSync()) {
      res.statusCode = HttpStatus.notFound;
      return res.close();
    }
    res.headers.contentType = ContentType.json;
    res.write(
      file.readAsStringSync().replaceAll(fixtureOrigin, _requestOrigin(req)),
    );
    return res.close();
  }

  /// 规则仓库测试数据：`/repo/<目录>/<路径>`，按字节原样返回。
  Future<void> _repository(HttpRequest req, String rest) async {
    final res = req.response;
    var rel = rest;
    if (rel.startsWith('live/')) {
      rel = '$liveRepository/${rel.substring('live/'.length)}';
    }
    // 只允许普通相对路径，防止路径穿越。
    if (!RegExp(r'^[\w-]+(/[\w.-]+)+$').hasMatch(rel) ||
        rel.split('/').any((s) => s == '..' || s == '.')) {
      res.statusCode = HttpStatus.badRequest;
      return res.close();
    }
    final file = File('${fixturesDir.parent.path}/repository/$rel');
    if (!file.existsSync()) {
      res.statusCode = HttpStatus.notFound;
      return res.close();
    }
    res.headers.contentType = ContentType.json;
    res.add(await file.readAsBytes());
    return res.close();
  }

  /// 请求实际使用的地址（Host 头），如 `http://192.168.1.5:8080`。
  String _requestOrigin(HttpRequest req) {
    final host = req.headers.host ?? '127.0.0.1';
    final port = req.headers.port ?? this.port;
    final h = host.contains(':') ? '[$host]' : host;
    return 'http://$h:$port';
  }

  String _rewrite(HttpResponse res, String text) => switch (_rewriteTo[res]) {
    final origin? => text.replaceAll(fictionalImageOrigin, origin),
    null => text,
  };

  Future<void> _route(HttpRequest req, String body) async {
    final res = req.response;
    if (rewriteFictionalHosts) _rewriteTo[res] = _requestOrigin(req);
    var path = req.uri.path;
    final q = req.uri.queryParameters;
    final verified = req.cookies.any(
      (c) => c.name == 'verified' && c.value == '1',
    );
    final loggedIn = req.cookies.any(
      (c) => c.name == 'session' && c.value.startsWith('ok-'),
    );
    // 供真机调试：返回 test/fixtures/sources/ 中的虚构源，把其中的
    // `http://127.0.0.1:8080` 换成本次请求所用的地址（如局域网 IP），手机上即可直接导入。
    if (path.startsWith('/sources/')) {
      return _source(req, path.substring('/sources/'.length));
    }
    if (path.startsWith('/repo/')) {
      return _repository(req, path.substring('/repo/'.length));
    }
    if (path.startsWith('/gated/')) {
      if (!verified) {
        res.statusCode = HttpStatus.serviceUnavailable;
        return _html(res, 'pages/challenge.html');
      }
      path = path.substring('/gated'.length);
    } else if (path.startsWith('/members-only/')) {
      if (!loggedIn) {
        res.statusCode = HttpStatus.unauthorized;
        return _json(res, {'error': 'login required'});
      }
      path = path.substring('/members-only'.length);
    }
    final segments = req.uri.pathSegments;

    if (path.startsWith('/video/media/')) {
      return _video(req, path.substring('/video/media/'.length));
    }
    if (path.startsWith('/video/noetag/')) {
      return _video(
        req,
        path.substring('/video/noetag/'.length),
        validators: false,
      );
    }
    if (path.startsWith('/video/protected/')) {
      final referer = Uri.tryParse(req.headers.value('referer') ?? '');
      final file = path.substring('/video/protected/'.length);
      final hasToken = req.cookies.any(
        (c) => c.name == 'vtoken' && c.value == '1',
      );
      if (referer == null ||
          !referer.path.startsWith('/video/') ||
          (file == 'hls/key.bin' && !hasToken)) {
        res.statusCode = HttpStatus.forbidden;
        return _json(res, {'error': 'referer or token required'});
      }
      return _video(req, file);
    }
    if (path.startsWith('/video/api/')) return _videoApi(req, path);
    if (segments.length == 5 &&
        path.startsWith('/video/show/1/ep/') &&
        _episodes[segments[4]] != null) {
      final (title, src) = _episodes[segments[4]]!;
      return _html(res, 'video/episode.html', {'title': title, 'src': src});
    }

    if (segments.length == 3 && path.startsWith('/comic/explore/')) {
      final category = segments[2];
      final page = int.tryParse(q['page'] ?? '1') ?? 1;
      final pages = switch (category) {
        'latest' => 2,
        'rank' => 1,
        _ => null,
      };
      if (pages == null) {
        res.statusCode = HttpStatus.notFound;
        return res.close();
      }
      return _html(
        res,
        page >= 1 && page <= pages
            ? 'comic/explore_${category}_$page.html'
            : 'comic/search_empty.html',
        {'page': '$page'},
      );
    }

    switch (path) {
      case '/':
        return _html(res, 'pages/index.html');
      case final appPath when appPath.startsWith('/app/'):
        return _app(res, appPath, q);
      case '/comic/search':
        final page = int.tryParse(q['page'] ?? '1') ?? 1;
        final file = switch (page) {
          1 => 'comic/search_1.html',
          2 => 'comic/search_2.html',
          _ => 'comic/search_empty.html',
        };
        return _html(res, file, {'keyword': q['q'] ?? '', 'page': '$page'});
      case '/comic/book/1':
        return _html(res, 'comic/detail_1.html');
      case '/comic/book/1/chapter/1':
        return _html(res, 'comic/chapter_1_1.html');
      case '/novel/search':
        return _html(res, 'novel/search.html', {'keyword': q['q'] ?? ''});
      case '/novel/book/1':
        return _html(res, 'novel/book_1.html');
      case '/novel/book/1/chapter/1':
        return _html(
          res,
          q['p'] == '2'
              ? 'novel/chapter_1_1_p2.html'
              : 'novel/chapter_1_1_p1.html',
        );
      case '/novel/book/1/chapter/2':
        return _html(res, 'novel/chapter_1_2.html');
      case '/api/search':
        final page = int.tryParse(q['page'] ?? '1') ?? 1;
        if (page > 2) {
          return _json(res, {
            'code': 0,
            'data': {'page': page, 'hasMore': false, 'list': []},
          });
        }
        return _file(res, 'api/search_$page.json', ContentType.json);
      case '/video/search':
        return _html(res, 'video/search.html', {'keyword': q['q'] ?? ''});
      case '/video/show/1':
        res.cookies.add(Cookie('vtoken', '1')..path = '/');
        return _html(res, 'video/show_1.html');
      case '/api/book/b101':
        return _file(res, 'api/book_b101.json', ContentType.json);
      // 非 UTF-8 编码的虚构页面（原样发送字节，不做模板替换与主机改写）。
      case '/gbk/search':
        return _encoded(res, 'gbk/search.html', 'text/html');
      case '/gbk/book/1':
        return _encoded(res, 'gbk/book_1.html', 'text/html');
      case '/gbk/book/1/chapter/1' || '/gbk/book/1/chapter/2':
        return _encoded(
          res,
          'gbk/chapter_${segments.last}.html',
          'text/html; charset=GBK',
        );
      case '/gbk/mislabeled/chapter/1':
        return _encoded(res, 'gbk/chapter_1.html', 'text/html; charset=utf-8');
      case '/big5/book/1':
        return _encoded(res, 'big5/book_1.html', 'text/html; charset=Big5');
      case '/big5/book/1/meta-only':
        return _encoded(res, 'big5/book_1.html', 'text/html');
      case '/h2/info':
        return _json(res, {
          'protocol': 'http/${req.protocolVersion}',
          'method': req.method,
          'headers': _headerMap(req.headers),
        });
      case '/gzip':
        final bytes = gzip.encode(utf8.encode('gzip response'));
        res.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
        res.contentLength = bytes.length;
        res.add(bytes);
        return res.close();
      case '/echo':
        return _json(res, {
          'method': req.method,
          'host': req.headers.host,
          'path': path,
          'query': q,
          'headers': {
            for (final e in _headerMap(req.headers).entries)
              e.key: e.value.join(', '),
          },
          'cookies': {for (final c in req.cookies) c.name: c.value},
          'body': body,
        });
      case '/login' when req.method == 'GET':
        return _html(res, 'pages/login.html');
      case '/login':
        final form = Uri.splitQueryString(body);
        if (req.method == 'POST' && form['pass'] == 'secret') {
          final user = form['user'] ?? 'guest';
          res.cookies.add(
            Cookie('session', 'ok-${Uri.encodeComponent(user)}')
              ..path = '/'
              ..httpOnly = true,
          );
          res.statusCode = HttpStatus.seeOther;
          res.headers.set(HttpHeaders.locationHeader, '/members');
          return res.close();
        }
        res.statusCode = HttpStatus.unauthorized;
        return _json(res, {'error': 'bad credentials'});
      case '/token/login' when req.method == 'GET':
        return _html(res, 'pages/token_login.html', {'token': mockLoginToken});
      case '/token/blank' when req.method == 'GET':
        return _html(res, 'pages/token_blank.html');
      case '/token/me' when req.method == 'GET':
        if (req.headers.value(HttpHeaders.authorizationHeader) !=
            'Bearer $mockLoginToken') {
          res.statusCode = HttpStatus.unauthorized;
          return _json(res, {'error': 'login required'});
        }
        return _json(res, {
          'items': [
            {'id': 'me', 'title': '已登录'},
          ],
        });
      case '/members':
        final session = req.cookies
            .where((c) => c.name == 'session')
            .firstOrNull;
        if (session == null || !session.value.startsWith('ok-')) {
          res.statusCode = HttpStatus.unauthorized;
          return _json(res, {'error': 'login required'});
        }
        return _html(res, 'pages/members.html', {
          'user': Uri.decodeComponent(session.value.substring(3)),
        });
      case '/cookie/set':
        res.cookies.add(
          Cookie(q['name'] ?? 'c', q['value'] ?? '1')..path = '/',
        );
        if (q['second'] case final second?) {
          res.cookies.add(Cookie(second, '2')..path = '/');
        }
        return _json(res, {'ok': true});
      case '/challenge':
        res.statusCode = HttpStatus.forbidden;
        res.headers.set('cf-mitigated', 'challenge');
        res.headers.contentType = ContentType.html;
        res.write('<!doctype html><title>Access denied</title>');
        return res.close();
      case '/challenge/page':
        if (verified) return _html(res, 'pages/verified.html');
        res.statusCode = HttpStatus.serviceUnavailable;
        return _html(res, 'pages/challenge.html');
      case '/challenge/verify' when req.method == 'POST':
        res.cookies.add(
          Cookie('verified', '1')
            ..path = '/'
            ..httpOnly = true,
        );
        res.statusCode = HttpStatus.seeOther;
        res.headers.set(HttpHeaders.locationHeader, '/challenge/page');
        return res.close();
      case '/slow':
        await Future<void>.delayed(_ms(q['ms'], 1000));
        return _json(res, {'slow': true});
      case '/slow-body':
        res.headers.contentType = ContentType.text;
        res.write('start;');
        await res.flush();
        await Future<void>.delayed(_ms(q['ms'], 1000));
        res.write('end');
        return res.close();
      case '/flaky':
        final key = q['key'] ?? '';
        final fail = int.tryParse(q['fail'] ?? '1') ?? 1;
        final count = _flakyCounters[key] = (_flakyCounters[key] ?? 0) + 1;
        if (count <= fail) {
          res.statusCode = int.tryParse(q['status'] ?? '') ?? 503;
          return _json(res, {'attempt': count, 'ok': false});
        }
        return _json(res, {'attempt': count, 'ok': true});
      case '/drop':
        final socket = await res.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      case '/content-length/short':
        final socket = await res.detachSocket(writeHeaders: false);
        socket.write(
          'HTTP/1.1 200 OK\r\n'
          'Content-Length: 8\r\n'
          'Connection: close\r\n\r\n'
          'short',
        );
        await socket.flush();
        await socket.close();
        return;
      case '/large':
        final n = int.tryParse(q['bytes'] ?? '') ?? 1024;
        res.statusCode = int.tryParse(q['status'] ?? '') ?? 200;
        res.headers.contentType = ContentType.binary;
        res.contentLength = n;
        const chunk = 64 * 1024;
        for (var sent = 0; sent < n; sent += chunk) {
          res.add(List.filled(chunk < n - sent ? chunk : n - sent, 0x61));
        }
        return res.close();
      case '/chunked':
        final n = int.tryParse(q['bytes'] ?? '') ?? 4096;
        final k = math.max(1, int.tryParse(q['chunk'] ?? '') ?? 1024);
        final delay = _ms(q['ms'], 20);
        res.headers.contentType = ContentType.binary;
        if (q['length'] != '0') res.contentLength = n;
        var sent = 0;
        try {
          while (sent < n) {
            final size = math.min(k, n - sent);
            res.add(List.filled(size, 0x62));
            await res.flush();
            sent += size;
            chunkedSent[q['key'] ?? ''] = sent;
            if (sent < n) await Future<void>.delayed(delay);
          }
          await res.close();
        } on Object {
          // 客户端中止（超限 / 取消）：停止发送。
        }
        return;
      case '/redirect':
        res.statusCode = int.tryParse(q['status'] ?? '') ?? 302;
        res.headers.set(HttpHeaders.locationHeader, q['to'] ?? '/echo');
        return res.close();
      case '/redirect/chain':
        final n = int.tryParse(q['n'] ?? '') ?? 1;
        res.statusCode = HttpStatus.found;
        res.headers.set(
          HttpHeaders.locationHeader,
          n <= 1 ? '/echo' : '/redirect/chain?n=${n - 1}',
        );
        return res.close();
      case '/redirect/outside':
        res.statusCode = HttpStatus.found;
        res.headers.set(
          HttpHeaders.locationHeader,
          'http://outside.example.net/landing',
        );
        return res.close();
    }

    if (segments.length == 2 && segments[0] == 'status') {
      res.statusCode = int.tryParse(segments[1]) ?? 500;
      return _json(res, {'status': res.statusCode});
    }
    if (segments.isNotEmpty &&
        {'static', 'covers', 'pages'}.contains(segments.first) &&
        path.endsWith('.png')) {
      res.headers.contentType = ContentType('image', 'png');
      res.add(_png1x1);
      return res.close();
    }

    res.statusCode = HttpStatus.notFound;
    return _json(res, {'error': 'not found', 'path': path});
  }

  /// 源应用示例的 JSON 接口（`/app/...`，数据见 `mock_site/app/catalog.json`）。
  Future<void> _app(
    HttpResponse res,
    String path,
    Map<String, String> query,
  ) async {
    final catalog = jsonDecode(
      await File('${fixturesDir.path}/app/catalog.json').readAsString(),
    ) as Map<String, dynamic>;
    final books = (catalog['books'] as List).cast<Map<String, Object?>>();
    final page = int.tryParse(query['page'] ?? '') ?? 1;
    Future<void> items(Iterable<Object?> values) =>
        _json(res, {'items': values.toList()});
    Future<void> feed(Iterable<Object?> values) => _json(res, {
      'items': page < 1 || page > 2
          ? []
          : values.skip((page - 1) * 2).take(2).toList(),
      'hasMore': page == 1 && values.length > 2,
    });

    switch (path) {
      case '/app/home/banner':
        return items(catalog['banners'] as List);
      case '/app/home/genres':
        return items(catalog['genres'] as List);
      case '/app/home/hot':
        return items(books);
      case '/app/home/new':
        return items(books.reversed);
      case '/app/ranking':
        final period = switch (query['period']) {
          'week' => 'week',
          'month' => 'month',
          _ => 'day',
        };
        final ranked = [...books]
          ..sort((a, b) => (b[period] as int).compareTo(a[period] as int));
        return items(ranked);
      case '/app/browse/tags':
        return items(catalog['tags'] as List);
      case '/app/browse':
        bool matches(Map<String, Object?> book, String key) {
          final value = query[key];
          return value == null || value.isEmpty || book[key] == value;
        }
        final sorted = query['sort'] == 'new' ? books.reversed : books;
        return feed(
          sorted.where(
            (book) =>
                matches(book, 'genre') &&
                matches(book, 'region') &&
                matches(book, 'tag'),
          ),
        );
      case '/app/updates':
        return feed(books.reversed);
      case '/app/author':
        return feed(books.where((book) => book['authorId'] == query['id']));
      case '/app/search':
        final keyword = (query['q'] ?? '').toLowerCase();
        return feed(
          books.where(
            (book) => (book['title'] as String).toLowerCase().contains(keyword),
          ),
        );
      case '/app/chapter/1':
        return _file(res, 'app/chapter.json', ContentType.json);
      default:
        final book = books.where((book) => book['id'] == path).firstOrNull;
        if (book == null) {
          res.statusCode = HttpStatus.notFound;
          return res.close();
        }
        return _json(res, {
          ...book,
          'authors': [
            {'id': book['authorId'], 'name': book['author']},
          ],
          'chapters': catalog['chapters'],
        });
    }
  }

  /// 多线路 / 多清晰度的 JSON 接口（`mock_video_script.json` 使用）。
  Future<void> _videoApi(HttpRequest req, String path) {
    final res = req.response;
    const lines = {
      'a': ('线路 A', '/video/protected/'),
      'b': ('线路 B', '/video/media/'),
    };
    if (path == '/video/api/search') {
      return _json(res, {
        'list': [
          {
            'id': '/video/api/show/2',
            'title': '测试彩条（多线路）',
            'note': '2 条线路 × 3 集，每集 2 个清晰度',
          },
        ],
      });
    }
    if (path == '/video/api/show/2') {
      res.cookies.add(Cookie('vtoken', '1')..path = '/');
      return _json(res, {
        'title': '测试彩条（多线路）',
        'intro': '虚构剧集：线路 A 需要 Referer 与 Cookie，线路 B 不需要。',
        'lines': [
          for (final MapEntry(:key, value: (name, _)) in lines.entries)
            {
              'name': name,
              'episodes': [
                for (var i = 1; i <= 3; i++)
                  {'id': '/video/api/play/$key/$i', 'title': '第 $i 集'},
              ],
            },
        ],
      });
    }
    final m = RegExp(r'^/video/api/play/([ab])/([1-3])$').firstMatch(path);
    if (m != null) {
      final (_, base) = lines[m[1]]!;
      return _json(res, {
        'streams': [
          {
            'url': '${base}hls/master_sub.m3u8',
            'type': 'hls',
            'quality': '720p',
          },
          {'url': '${base}clip.mp4', 'type': 'mp4', 'quality': '360p'},
        ],
        // 外挂字幕（architecture §6.4.7）：GBK 的 srt 不声明编码（按 GB18030 回退），
        // bad.srt 是伪装成字幕的 HTML（应被拒绝）。
        'subtitles': [
          {'url': '${base}subs/zh.srt', 'lang': '简体中文', 'format': 'srt'},
          {'url': '${base}subs/zh_gbk.srt', 'lang': '简体中文（GBK）'},
          {'url': '${base}subs/en.vtt', 'lang': 'English', 'format': 'vtt'},
          {'url': '${base}subs/ja.ass', 'lang': '日本語', 'format': 'ass'},
          {'url': '${base}subs/bad.srt', 'lang': '损坏示例', 'format': 'srt'},
        ],
      });
    }
    res.statusCode = HttpStatus.notFound;
    return _json(res, {'error': 'not found', 'path': path});
  }

  /// 剧集编号 → (标题, 素材地址)。
  static const _episodes = {
    '1': ('第 1 集 MP4', '/video/media/clip.mp4'),
    '2': ('第 2 集 HLS（AES-128）', '/video/media/hls/master.m3u8'),
    '3': ('第 3 集 MP4（需要 Referer）', '/video/protected/clip.mp4'),
    '4': ('第 4 集 HLS（需要 Referer 与 Cookie）', '/video/protected/hls/master.m3u8'),
    // 诊断用：同一段视频的单个 MPEG-TS 文件（不经 HLS），时间戳从 1.4 s / 0 开始。
    '5': ('第 5 集 MPEG-TS（诊断）', '/video/media/clip.ts'),
    '6': ('第 6 集 MPEG-TS，时间戳从 0 开始（诊断）', '/video/media/clip_pts0.ts'),
  };

  static const _videoFiles = {
    'clip.mp4': 'video/mp4',
    'clip.ts': 'video/mp2t',
    'clip_pts0.ts': 'video/mp2t',
    'hls/master.m3u8': 'application/vnd.apple.mpegurl',
    'hls/master_sub.m3u8': 'application/vnd.apple.mpegurl',
    'hls/sub.m3u8': 'application/vnd.apple.mpegurl',
    'hls/sub0.vtt': 'text/vtt',
    'hls/sub1.vtt': 'text/vtt',
    'hls/sub2.vtt': 'text/vtt',
    'hls/master_sub_framed.m3u8': 'application/vnd.apple.mpegurl',
    'hls/sub_ranges.m3u8': 'application/vnd.apple.mpegurl',
    'hls/sub_map.m3u8': 'application/vnd.apple.mpegurl',
    'hls/sub_ranges.vtt': 'text/vtt',
    'hls/sub_header.vtt': 'text/vtt',
    'hls/sub_body0.vtt': 'text/vtt',
    'hls/sub_body1.vtt': 'text/vtt',
    'hls/sub_body2.vtt': 'text/vtt',
    'hls/index.m3u8': 'application/vnd.apple.mpegurl',
    'hls/mixed.m3u8': 'application/vnd.apple.mpegurl',
    'hls/key.bin': 'application/octet-stream',
    'hls/seg0.ts': 'video/mp2t',
    'hls/seg1.ts': 'video/mp2t',
    'hls/seg2.ts': 'video/mp2t',
    // 视频下载（architecture §4.5.1）：明文 HLS（分片由加密分片即时解密得到）、直播、SAMPLE-AES、
    // 两个变体的主播放列表（带宽高的为明文）。
    'hls/plain.m3u8': 'application/vnd.apple.mpegurl',
    'hls/live.m3u8': 'application/vnd.apple.mpegurl',
    'hls/sample_aes.m3u8': 'application/vnd.apple.mpegurl',
    'hls/master_plain.m3u8': 'application/vnd.apple.mpegurl',
    'hls/plain/seg0.ts': 'video/mp2t',
    'hls/plain/seg1.ts': 'video/mp2t',
    'hls/plain/seg2.ts': 'video/mp2t',
    // 字幕：srt / ass 不带 charset（GBK 的按回退规则识别），bad.srt 实为 HTML。
    'subs/zh.srt': 'text/plain',
    'subs/zh_gbk.srt': 'text/plain',
    'subs/en.vtt': 'text/vtt; charset=utf-8',
    'subs/ja.ass': 'text/plain',
    'subs/bad.srt': 'text/html',
  };

  /// 改变 `/video/media/` 素材的内容版本（`ETag` / `Last-Modified` 随之改变，内容末尾多一个字节）：
  /// 测试单文件续传时“上游内容变了”的情形。
  int videoRevision = 0;

  /// 发送 `video/` 下的测试素材（只认 [_videoFiles] 中的文件名），支持单个 `Range`；
  /// [validators] 时带 `ETag`（强）与 `Last-Modified`，并按 `If-Range` 决定是否按区间返回。
  /// `hls/plain/segN.ts` 为 `hls/segN.ts` 解密后的明文。
  Future<void> _video(
    HttpRequest req,
    String name, {
    bool validators = true,
  }) async {
    final res = req.response;
    final type = _videoFiles[name];
    if (type == null || (req.method != 'GET' && req.method != 'HEAD')) {
      res.statusCode = type == null
          ? HttpStatus.notFound
          : HttpStatus.methodNotAllowed;
      return res.close();
    }
    var bytes = name.startsWith('hls/plain/')
        ? await _plainSegment(name.substring('hls/plain/'.length))
        : await File('${fixturesDir.path}/video/$name').readAsBytes();
    if (videoRevision > 0 && !name.endsWith('.m3u8')) {
      bytes = Uint8List.fromList([...bytes, videoRevision & 0xFF]);
    }
    res.headers
      ..set(HttpHeaders.contentTypeHeader, type)
      ..set(HttpHeaders.acceptRangesHeader, 'bytes');
    final etag = '"v$videoRevision-${bytes.length}"';
    final lastModified = HttpDate.format(
      DateTime.utc(2026, 11, 1).add(Duration(days: videoRevision)),
    );
    if (validators) {
      res.headers
        ..set(HttpHeaders.etagHeader, etag)
        ..set(HttpHeaders.lastModifiedHeader, lastModified);
    }
    var start = 0, end = bytes.length - 1;
    // If-Range 与当前版本不符（或没有校验值）时忽略 Range，返回整个文件（RFC 9110 §13.1.5）。
    final ifRange = req.headers.value('if-range');
    final rangeAllowed =
        ifRange == null ||
        (validators && (ifRange == etag || ifRange == lastModified));
    final range = !rangeAllowed
        ? null
        : RegExp(r'^bytes=(\d*)-(\d*)$')
              .firstMatch(req.headers.value(HttpHeaders.rangeHeader) ?? '');
    if (range != null) {
      final (a, b) = (int.tryParse(range[1]!), int.tryParse(range[2]!));
      if (a != null) {
        start = a;
        if (b != null && b < end) end = b;
      } else if (b != null) {
        start = bytes.length - b < 0 ? 0 : bytes.length - b;
      }
      if (start > end || start >= bytes.length) {
        res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        res.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes */${bytes.length}',
        );
        return res.close();
      }
      res.statusCode = HttpStatus.partialContent;
      res.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/${bytes.length}',
      );
    }
    res.contentLength = end - start + 1;
    if (req.method == 'GET') res.add(bytes.sublist(start, end + 1));
    return res.close();
  }

  /// `hls/segN.ts`（AES-128，密钥 `hls/key.bin`，IV = 1）解密后的明文。
  Future<Uint8List> _plainSegment(String name) async {
    final dir = '${fixturesDir.path}/video/hls';
    final key = await File('$dir/key.bin').readAsBytes();
    final iv = Uint8List(16)..[15] = 1;
    final cipher =
        PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
          ..init(
            false,
            PaddedBlockCipherParameters(
              ParametersWithIV(KeyParameter(key), iv),
              null,
            ),
          );
    return cipher.process(await File('$dir/$name').readAsBytes());
  }

  Future<void> _file(HttpResponse res, String name, ContentType type) async {
    res.headers.contentType = type;
    final file = File('${fixturesDir.path}/$name');
    if (_rewriteTo[res] != null && type.primaryType != 'image') {
      res.write(_rewrite(res, await file.readAsString()));
    } else {
      await res.addStream(file.openRead());
    }
    return res.close();
  }

  /// 原样发送 `encoding/` 下的字节，[contentType] 原样写入响应头。
  Future<void> _encoded(HttpResponse res, String name, String contentType) {
    res.headers.set(HttpHeaders.contentTypeHeader, contentType);
    res.add(File('${fixturesDir.path}/encoding/$name').readAsBytesSync());
    return res.close();
  }

  Future<void> _html(
    HttpResponse res,
    String name, [
    Map<String, String> vars = const {},
  ]) async {
    var text = await File('${fixturesDir.path}/$name').readAsString();
    vars.forEach((k, v) => text = text.replaceAll('{{$k}}', _escape(v)));
    res.headers.contentType = ContentType.html;
    res.write(_rewrite(res, text));
    return res.close();
  }

  Future<void> _json(HttpResponse res, Object? value) {
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(value));
    return res.close();
  }

  static Duration _ms(String? v, int fallback) =>
      Duration(milliseconds: int.tryParse(v ?? '') ?? fallback);

  static String _escape(String s) => const HtmlEscape().convert(s);

  static Map<String, List<String>> _headerMap(HttpHeaders headers) {
    final map = <String, List<String>>{};
    headers.forEach((name, values) => map[name] = values);
    return map;
  }

  /// 1×1 透明 PNG。
  static final _png1x1 = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );
}

class RecordedRequest {
  RecordedRequest({
    this.protocol = 'http/1.1',
    required this.method,
    required this.host,
    required this.path,
    required this.query,
    required this.headers,
    required this.body,
  });

  final String method;
  final String protocol;

  /// 不含端口的 Host。
  final String host;
  final String path;
  final Map<String, String> query;
  final Map<String, String> headers;
  final String body;

  @override
  String toString() => '$method $host$path';
}

/// 内存中的最小 WebDAV 服务器（architecture §4.6 的同步测试用），挂在 `/dav/` 下。
///
/// - Basic 认证，用户名 [username]、密码 [password]（虚构），不符时 401；
/// - `PROPFIND`（只回答存在与否：207 / 404）、`MKCOL`（父目录不存在 409，已存在 405）；
/// - `GET` 带 `ETag`，`If-None-Match` 相同时 304；
/// - `PUT`：父目录不存在 409；`If-Match` 不符、`If-None-Match: *` 而文件已存在时 412；
/// - `/dav/stall/<路径>` 发出响应头后极慢地发送响应体；[weakEtags] 为 true 时返回弱 ETag；
/// - `/dav/moved/<路径>` 301 到 `/dav/<路径>`；
/// - [etags] 为 false 时模拟不支持 ETag 的服务器；[force412] 大于 0 时接下来的若干次 `PUT` 直接 412。
class MockWebDav {
  static const username = 'alice';
  static const password = 'secret';

  /// 文件：路径（不含 `/dav` 前缀，如 `/Tsumugi/sync-v1.json`）→ 内容与 ETag。
  final Map<String, ({List<int> bytes, String etag})> files = {};

  /// 已存在的目录（以 `/` 结尾，根目录为 `/`）。
  final Set<String> collections = {'/'};

  bool etags = true;

  /// 返回弱 ETag（`W/"…"`），模拟经压缩代理改写后的 ETag；此时不处理条件请求。
  bool weakEtags = false;
  int force412 = 0;
  var _version = 0;

  void reset() {
    files.clear();
    collections
      ..clear()
      ..add('/');
    etags = true;
    weakEtags = false;
    force412 = 0;
  }

  static String _parent(String path) {
    final trimmed = path.endsWith('/')
        ? path.substring(0, path.length - 1)
        : path;
    return trimmed.substring(0, trimmed.lastIndexOf('/') + 1);
  }

  Future<void> handle(HttpRequest req, List<int> body) async {
    final res = req.response;
    final expected =
        'Basic ${base64Encode(utf8.encode('$username:$password'))}';
    if (req.headers.value('authorization') != expected) {
      res.statusCode = HttpStatus.unauthorized;
      res.headers.set('WWW-Authenticate', 'Basic realm="mock"');
      return res.close();
    }
    var path = Uri.decodeComponent(req.uri.path.substring('/dav'.length));
    if (path.isEmpty) path = '/';
    final dirPath = path.endsWith('/') ? path : '$path/';
    // `/dav/stall/...`：发出响应头后每 50 ms 发 1 字节，持续 10 s（测试请求总时限）。
    if (path.startsWith('/stall/')) {
      res.statusCode = HttpStatus.notFound;
      res.bufferOutput = false;
      try {
        for (var i = 0; i < 200; i++) {
          res.add(const [0x20]);
          await res.flush();
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        await res.close();
      } catch (_) {
        // 客户端已断开。
      }
      return;
    }
    // `/dav/moved/<路径>`：301 到 `/dav/<路径>`（测试客户端不跟随重定向）。
    if (path.startsWith('/moved/')) {
      res.statusCode = HttpStatus.movedPermanently;
      res.headers.set(
        HttpHeaders.locationHeader,
        '/dav${path.substring('/moved'.length)}',
      );
      return res.close();
    }
    switch (req.method) {
      case 'PROPFIND':
        final exists = collections.contains(dirPath) || files.containsKey(path);
        res.statusCode = exists ? 207 : HttpStatus.notFound;
        if (exists) {
          res.headers.contentType = ContentType(
            'application',
            'xml',
            charset: 'utf-8',
          );
          res.write(
            '<?xml version="1.0" encoding="utf-8"?>'
            '<d:multistatus xmlns:d="DAV:"><d:response><d:href>${req.uri.path}</d:href>'
            '<d:propstat><d:status>HTTP/1.1 200 OK</d:status></d:propstat>'
            '</d:response></d:multistatus>',
          );
        }
        return res.close();
      case 'MKCOL':
        if (collections.contains(dirPath)) {
          res.statusCode = HttpStatus.methodNotAllowed;
        } else if (!collections.contains(_parent(dirPath))) {
          res.statusCode = HttpStatus.conflict;
        } else {
          collections.add(dirPath);
          res.statusCode = HttpStatus.created;
        }
        return res.close();
      case 'GET':
        final file = files[path];
        if (file == null) {
          res.statusCode = HttpStatus.notFound;
          return res.close();
        }
        if (weakEtags) {
          res.headers.set('ETag', 'W/${file.etag}');
        } else if (etags) {
          res.headers.set('ETag', file.etag);
          if (req.headers.value('if-none-match') == file.etag) {
            res.statusCode = HttpStatus.notModified;
            return res.close();
          }
        }
        res.headers.contentType = ContentType.binary;
        res.add(file.bytes);
        return res.close();
      case 'PUT':
        final existing = files[path];
        final ifMatch = req.headers.value('if-match');
        final ifNoneMatch = req.headers.value('if-none-match');
        if (!collections.contains(_parent(path))) {
          res.statusCode = HttpStatus.conflict;
          return res.close();
        }
        if (force412 > 0 ||
            (etags &&
                !weakEtags &&
                ((ifMatch != null && existing?.etag != ifMatch) ||
                    (ifNoneMatch == '*' && existing != null)))) {
          if (force412 > 0) force412--;
          res.statusCode = HttpStatus.preconditionFailed;
          return res.close();
        }
        final etag = '"v${++_version}"';
        files[path] = (bytes: body, etag: etag);
        res.statusCode = existing == null
            ? HttpStatus.created
            : HttpStatus.noContent;
        if (weakEtags) {
          res.headers.set('ETag', 'W/$etag');
        } else if (etags) {
          res.headers.set('ETag', etag);
        }
        return res.close();
    }
    res.statusCode = HttpStatus.methodNotAllowed;
    return res.close();
  }
}
