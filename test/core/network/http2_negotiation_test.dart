import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http2/http2.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/network/negotiating_http_adapter.dart';
import 'package:tsumugi/core/network/network_exception.dart';
import 'package:tsumugi/core/network/source_http_client.dart';
import 'package:tsumugi/core/network/source_session.dart';

import 'mock_source_connector.dart';
import 'mock_support.dart';

void main() {
  late MockServer mock;
  late MockSourceConnector connector;
  late SourceNetworkConfig config;
  late DioSourceHttpClient client;

  setUp(() async {
    mock = await MockServer.start(tlsPort: 0, tlsH1Port: 0);
    addTearDown(mock.close);
    connector = MockSourceConnector(
      InternetAddress.loopbackIPv4,
      mock.port,
      tlsPort: mock.tlsPort!,
      tlsH1Port: mock.tlsH1Port,
      caPem: await File('test/fixtures/tls/ca.pem').readAsString(),
    );
    config = SourceNetworkConfig(
      sourceId: 'com.example.h2',
      baseUrl: Uri.parse('https://h2.example.com'),
      allowedHosts: const ['other.example.com'],
      retryBaseDelay: const Duration(milliseconds: 1),
    );
    client = DioSourceHttpClient(config, connector: connector);
    addTearDown(client.close);
  });

  test('并发直连复用一个 TLS 握手和 HTTP/2 连接', () async {
    final responses = await Future.wait([
      for (var i = 0; i < 6; i++) client.request(NetRequest('/h2/info?i=$i')),
    ]);
    expect(responses.map((r) => r.status), everyElement(200));
    expect(mock.requests.map((r) => r.protocol), everyElement('h2'));
    expect(mock.h2Connections, 1);
    expect(connector.connections.single.protocols, ['h2', 'http/1.1']);
  });

  test('TLS 回退复用握手，30 分钟到期后重新协商', () async {
    var now = DateTime.utc(2026);
    final h1Client = DioSourceHttpClient(
      config,
      adapter: NegotiatingHttpAdapter(
        connector: connector,
        clock: () => now,
        proxyEnvironment: const {},
      ),
    );
    addTearDown(h1Client.close);
    final url = 'https://h2.example.com:${mock.tlsH1Port}/h2/info';
    expect((await h1Client.request(NetRequest(url))).status, 200);
    expect(connector.connections.single.protocols, ['h2', 'http/1.1']);
    expect(mock.requests.single.protocol, 'http/1.1');

    now = now.add(const Duration(minutes: 29));
    expect((await h1Client.request(NetRequest(url))).status, 200);
    expect(connector.connections, hasLength(1));
    now = now.add(const Duration(minutes: 2));
    expect((await h1Client.request(NetRequest(url))).status, 200);
    expect(connector.connections, hasLength(2));
    expect(connector.connections.last.protocols, ['h2', 'http/1.1']);
  });

  test('明文端点支持先验 h2c，源客户端仍发送 HTTP/1.1', () async {
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      mock.port,
    );
    addTearDown(socket.destroy);
    final h2c = ClientTransportConnection.viaSocket(socket);
    final stream = h2c.makeRequest([
      Header.ascii(':method', 'GET'),
      Header.ascii(':scheme', 'http'),
      Header.ascii(':authority', 'h2.example.com'),
      Header.ascii(':path', '/h2/info'),
    ], endStream: true);
    await stream.incomingMessages.drain<void>();
    expect(mock.requests.single.protocol, 'h2c');
    await h2c.finish();

    final response = await client.request(
      const NetRequest('http://h2.example.com/echo'),
    );
    expect(response.status, 200);
    expect(mock.requests.last.protocol, 'http/1.1');
  });

  test('默认头、会话 UA、请求优先级与 HTTP/2 头转换', () async {
    final defaults = HttpClient();
    addTearDown(defaults.close);
    await client.request(const NetRequest('/h2/interim'));
    expect(mock.requests.single.headers['user-agent'], defaults.userAgent);
    expect(mock.requests.single.headers['accept-encoding'], 'gzip');

    final session = SourceSession()..userAgent = 'session-UA';
    final custom = DioSourceHttpClient(
      SourceNetworkConfig(
        sourceId: config.sourceId,
        baseUrl: config.baseUrl,
        defaultHeaders: const {'X-Default': 'default', 'X-Order': 'default'},
      ),
      connector: connector,
      session: session,
    );
    addTearDown(custom.close);
    await custom.request(const NetRequest('/echo'));
    expect(mock.requests.last.headers['user-agent'], 'session-UA');
    await custom.request(
      const NetRequest(
        '/echo',
        headers: {
          'X-Order': 'request',
          'User-Agent': 'request-UA',
          'Host': 'alternate.example.com',
          'Connection': 'x-drop',
          'X-Drop': 'drop',
          'Keep-Alive': 'timeout=5',
          'Proxy-Connection': 'close',
          'Transfer-Encoding': 'chunked',
          'Upgrade': 'h2c',
          'TE': 'gzip',
          'Accept-Encoding': 'identity',
        },
      ),
    );
    final headers = mock.requests.last.headers;
    expect(headers[':authority'], 'alternate.example.com');
    expect(headers['x-default'], 'default');
    expect(headers['x-order'], 'request');
    expect(headers['user-agent'], 'request-UA');
    expect(headers['accept-encoding'], 'identity');
    for (final name in [
      'host',
      'connection',
      'x-drop',
      'keep-alive',
      'proxy-connection',
      'transfer-encoding',
      'upgrade',
      'te',
    ]) {
      expect(headers, isNot(contains(name)));
    }
    await custom.request(
      const NetRequest('/echo', headers: {'TE': 'trailers'}),
    );
    expect(mock.requests.last.headers['te'], 'trailers');
  });

  test('HTTP/2 与 HTTP/1.1 都拒绝非法请求头值', () async {
    for (final scheme in ['https', 'http']) {
      for (final value in ['invalid\nline', '中文']) {
        await expectLater(
          client.request(
            NetRequest(
              '$scheme://h2.example.com/echo',
              headers: {'X-Invalid': value},
            ),
          ),
          throwsA(isA<NetworkException>()),
        );
      }
    }
    expect(mock.requests, isEmpty);
  });

  test('多 Cookie 入库，逐跳检查白名单与跨主机敏感头', () async {
    final response = await client.request(
      const NetRequest('/cookie/set?name=one&second=two'),
    );
    expect(response.headersAll['set-cookie'], hasLength(2));
    expect(await client.getCookies('https://h2.example.com'), {
      'one': '1',
      'two': '2',
    });
    await client.request(const NetRequest('/echo'));
    expect(mock.requests.last.headers['cookie'], contains('one=1'));
    expect(mock.requests.last.headers['cookie'], contains('two=2'));

    final target = Uri.encodeQueryComponent('https://other.example.com/echo');
    final redirect = '/redirect?to=$target';
    final stopped = await client.request(
      NetRequest(redirect, followRedirects: false),
    );
    expect(stopped.status, 302);
    expect(mock.requests.last.path, '/redirect');
    await client.request(
      NetRequest(
        redirect,
        headers: {
          'Authorization': 'Bearer example',
          'Cookie': 'manual=1',
          'X-Sensitive': 'example',
        },
        sensitiveHeaders: {'X-Sensitive'},
      ),
    );
    final last = mock.requests.last;
    expect(last.host, 'other.example.com');
    expect(last.protocol, 'h2');
    for (final name in ['authorization', 'cookie', 'x-sensitive']) {
      expect(last.headers, isNot(contains(name)));
    }

    await expectLater(
      client.request(const NetRequest('/redirect/outside')),
      throwsA(_error(NetworkErrorKind.hostNotAllowed)),
    );
    expect(mock.requests.last.path, '/redirect/outside');
    await client.request(const NetRequest('/redirect/chain?n=3'));
    expect(mock.hits('/redirect/chain'), 3);
  });

  test('302 和 303 转为 GET，307 保留方法与请求体', () async {
    for (final status in [302, 303, 307]) {
      await client.request(
        NetRequest(
          '/redirect?status=$status',
          method: 'POST',
          body: const NetBody.text('payload'),
        ),
      );
      final recorded = mock.requests.last;
      expect(recorded.method, status == 307 ? 'POST' : 'GET');
      expect(recorded.body, status == 307 ? 'payload' : '');
    }
  });

  test('等待头、读取完整响应与 openStream 块间隔超时', () async {
    await client.request(const NetRequest('/echo'));
    const timeout = Duration(milliseconds: 200);
    for (final path in ['/slow?ms=1500', '/slow-body?ms=1500']) {
      await expectLater(
        client.request(NetRequest(path, timeout: timeout)),
        throwsA(_error(NetworkErrorKind.timeout)),
      );
    }
    final res = await client.openStream(
      const NetRequest('/slow-body?ms=1500', timeout: timeout),
    );
    await expectLater(
      res.body,
      emitsInOrder([
        ascii.encode('start;'),
        emitsError(_error(NetworkErrorKind.timeout)),
        emitsDone,
      ]),
    );
    expect(mock.h2Connections, 1);
  });

  test('响应头前和响应体读取中取消，只重置对应流', () async {
    for (final path in ['/slow', '/slow-body']) {
      final cancellation = NetCancellation();
      final request = client.request(
        NetRequest('$path?ms=5000', cancellation: cancellation),
      );
      final cancelled = expectLater(
        request,
        throwsA(_error(NetworkErrorKind.cancelled)),
      );
      await _until(() => mock.hits(path) == 1);
      cancellation.cancel();
      await cancelled;
      await _until(() => mock.h2Cancellations[path] == 1);
      expect((await client.request(const NetRequest('/h2/info'))).status, 200);
      expect(mock.h2Connections, 1);
    }
  });

  test('openStream 暂停后背压生效，取消后连接可复用', () async {
    final res = await client.openStream(
      const NetRequest('/chunked?bytes=12582912&chunk=65536&ms=0&key=flow'),
    );
    final received = Completer<void>();
    late StreamSubscription<List<int>> sub;
    sub = res.body.listen((_) {
      if (!received.isCompleted) {
        sub.pause();
        received.complete();
      }
    });
    await received.future;
    await _until(() => (mock.chunkedSent['flow'] ?? 0) >= 1024 * 1024);
    expect(mock.chunkedSent['flow'], lessThan(2 * 1024 * 1024));
    await sub.cancel();
    await _until(() => mock.h2Cancellations['/chunked'] == 1);
    expect((await client.request(const NetRequest('/h2/info'))).status, 200);
    expect(mock.h2Connections, 1);
  });

  test('8 条填满流窗口的暂停流仍允许同连接接收其他响应', () async {
    final subscriptions = <StreamSubscription<List<int>>>[];
    addTearDown(() => Future.wait(subscriptions.map((sub) => sub.cancel())));
    for (var i = 0; i < 8; i++) {
      final res = await client.openStream(
        NetRequest('/chunked?bytes=8388608&chunk=16384&ms=0&key=paused$i'),
      );
      final sub = res.body.listen((_) {});
      sub.pause();
      subscriptions.add(sub);
    }
    await _until(
      () => List.generate(
        8,
        (i) => mock.chunkedSent['paused$i'] ?? 0,
      ).every((sent) => sent >= 1024 * 1024),
    );
    final response = await client.request(
      const NetRequest('/h2/info', timeout: Duration(seconds: 2)),
    );
    expect(response.status, 200);
    expect(mock.h2Connections, 1);
  });

  test('HTTP/2 gzip 解压后超过 20 MiB 时拒绝响应', () async {
    await expectLater(
      client.request(const NetRequest('/gzip?bytes=20971521')),
      throwsA(_error(NetworkErrorKind.responseTooLarge)),
    );
    expect(mock.requests.single.protocol, 'h2');
  });

  test('HTTP/2 拒绝冲突的 Content-Length 并接受一致的重复长度', () async {
    await expectLater(
      client.request(
        const NetRequest('/content-length/duplicate?second=5', method: 'POST'),
      ),
      throwsA(_error(NetworkErrorKind.connection)),
    );
    final result = await client.request(
      const NetRequest('/content-length/duplicate'),
    );
    expect(result.text, 'body');
    expect(result.headersAll['content-length'], ['4', '4']);
    expect(mock.h2Connections, 1);
  });

  test('20 MiB 上限、gzip、GBK、5xx 重试与挑战检测', () async {
    await expectLater(
      client.request(const NetRequest('/large')),
      throwsA(_error(NetworkErrorKind.responseTooLarge)),
    );
    final response = await client.request(const NetRequest('/gzip'));
    expect(response.text, 'gzip response');
    expect(response.headersAll['content-encoding'], ['gzip']);
    final streamed = await client.openStream(const NetRequest('/gzip'));
    expect(await utf8.decodeStream(streamed.body), 'gzip response');

    final gbk = await client.request(const NetRequest('/gbk/book/1'));
    final h1 = await client.request(
      NetRequest('https://h2.example.com:${mock.tlsH1Port}/gbk/book/1'),
    );
    expect(gbk.text, equals(h1.text));
    expect(gbk.text, isNot(contains('\uFFFD')));
    expect(
      (await client.request(const NetRequest('/flaky?fail=2'))).status,
      200,
    );
    expect(mock.hits('/flaky'), 3);
    await expectLater(
      client.request(const NetRequest('/challenge')),
      throwsA(_error(NetworkErrorKind.challenge)),
    );
    expect(mock.hits('/challenge'), 1);
  });

  test('HTTP/2 与 HTTP/1.1 响应体短于 Content-Length 时都报连接错误', () async {
    for (final (scheme, protocol) in [('https', 'h2'), ('http', 'http/1.1')]) {
      final cause = scheme == 'https'
          ? isA<DioException>()
                .having((e) => e.type, 'type', DioExceptionType.connectionError)
                .having((e) => e.error, 'error', isA<HttpException>())
          : isA<HttpException>();
      await expectLater(
        client.request(
          NetRequest('$scheme://h2.example.com/content-length/short'),
        ),
        throwsA(
          isA<NetworkException>()
              .having((e) => e.kind, 'kind', NetworkErrorKind.connection)
              .having((e) => e.cause, 'cause', cause),
        ),
      );
      expect(mock.requests.last.protocol, protocol);
    }
  });

  test('HTTP/2 响应体超过 Content-Length 时立即重置流', () async {
    const path = '/content-length/long';
    await expectLater(
      client.request(
        const NetRequest(path, method: 'POST', timeout: Duration(seconds: 2)),
      ),
      throwsA(_error(NetworkErrorKind.connection)),
    );
    await _until(() => mock.h2Cancellations[path] == 1);
    expect((await client.request(const NetRequest('/h2/info'))).status, 200);
    expect(mock.h2Connections, 1);
  });

  test('HTTP/2 的 HEAD、204 与 304 可以带有 Content-Length', () async {
    for (final (method, status, query) in [
      ('HEAD', 200, ''),
      ('GET', 204, '?status=204'),
      ('GET', 304, '?status=304'),
    ]) {
      final response = await client.request(
        NetRequest('/content-length/short$query', method: method),
      );
      expect(response.status, status);
      expect(response.headersAll['content-length'], ['8']);
      expect(response.bytes, isEmpty);
      expect(mock.requests.last.protocol, 'h2');
    }
  });

  test('REFUSED_STREAM 与未处理的 GOAWAY 在新连接重发 POST', () async {
    const rateLimit = RateLimitConfig(requests: 10, per: Duration(seconds: 1));
    final counting = CountingSession();
    final limited = DioSourceHttpClient(
      SourceNetworkConfig(
        sourceId: config.sourceId,
        baseUrl: config.baseUrl,
        rateLimit: rateLimit,
      ),
      connector: connector,
      session: counting.session,
    );
    addTearDown(limited.close);
    var sent = 0;
    for (final path in ['/h2/refused', '/h2/goaway']) {
      final before = mock.h2Connections;
      final result = await limited.request(
        NetRequest(
          path,
          method: 'POST',
          body: const NetBody.text('body to replay'),
        ),
      );
      expect(result.status, 200);
      expect(mock.hits(path), 2);
      expect(
        mock.requests.where((r) => r.path == path).map((r) => r.body),
        everyElement('body to replay'),
      );
      expect(mock.h2Connections, greaterThan(before));
      expect(counting.acquiredWith(rateLimit), ++sent);
    }
  });

  test('响应头之后的 GOAWAY 和流错误按幂等规则重试', () async {
    final result = await client.request(
      const NetRequest('/h2/goaway-after-headers'),
    );
    expect(result.status, 200);
    expect(mock.hits('/h2/goaway-after-headers'), 2);
    expect(mock.h2Connections, 2);
  });

  test('close 关闭本客户端的所有连接', () async {
    await client.request(const NetRequest('/h2/info'));
    await client.request(const NetRequest('https://other.example.com/h2/info'));
    expect(mock.activeH2Connections, 2);
    client.close();
    await _until(() => mock.activeH2Connections == 0);
    expect(connector.closedConnections, 2);
  });
}

Matcher _error(NetworkErrorKind kind) =>
    isA<NetworkException>().having((e) => e.kind, 'kind', kind);

Future<void> _until(bool Function() ready) async {
  final timer = Stopwatch()..start();
  while (!ready() && timer.elapsed < const Duration(seconds: 3)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ready(), isTrue);
}
