import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/network/negotiating_http_adapter.dart';
import 'package:tsumugi/core/network/source_http_client.dart';

import 'mock_source_connector.dart';
import 'mock_support.dart';

const _target = 'h2.example.com:443';
const _proxyHost = 'proxy.example.com';
const _caPath = 'test/fixtures/tls/ca.pem';
const _request = NetRequest('https://h2.example.com/h2/info');

void main() {
  late MockServer mock;
  late _ConnectProxy proxy;
  late MockSourceConnector connector;

  setUp(() async {
    mock = await MockServer.start(tlsPort: 0);
    addTearDown(mock.close);
    proxy = await _ConnectProxy.start(mock.tlsPort!);
    addTearDown(proxy.close);
    connector = MockSourceConnector(
      InternetAddress.loopbackIPv4,
      proxy.port,
      tlsPort: mock.tlsPort!,
      caPem: await File(_caPath).readAsString(),
    );
  });

  DioSourceHttpClient createClient({String? noProxy}) {
    final client = DioSourceHttpClient(
      SourceNetworkConfig(
        sourceId: 'com.example.h2',
        baseUrl: Uri.parse('https://h2.example.com'),
        maxRetries: 0,
      ),
      adapter: NegotiatingHttpAdapter(
        connector: connector,
        proxyEnvironment: {
          'https_proxy': '$_proxyHost:${proxy.port}',
          'no_proxy': ?noProxy,
        },
      ),
    );
    addTearDown(client.close);
    return client;
  }

  test('HTTPS 经代理建立 CONNECT 隧道并使用 HTTP/1.1', () async {
    final client = createClient();
    final response = await HttpOverrides.runWithHttpOverrides(
      () => client.request(_request),
      _MockCaOverrides(),
    );

    expect(response.status, 200);
    expect(mock.requests.single.protocol, 'http/1.1');
    expect(proxy.targets, [_target]);
    final connection = connector.connections.single;
    expect(connection.host, _proxyHost);
    expect(connection.port, proxy.port);
    expect(connection.tls, isFalse);
    expect(connection.protocols, isEmpty);
  });

  test('no_proxy 命中目标时直连并协商 HTTP/2', () async {
    final client = createClient(noProxy: 'h2.example.com');
    final response = await client.request(_request);

    expect(response.status, 200);
    expect(mock.requests.single.protocol, 'h2');
    expect(proxy.targets, isEmpty);
    final connection = connector.connections.single;
    expect(connection.host, 'h2.example.com');
    expect(connection.port, 443);
    expect(connection.tls, isTrue);
    expect(connection.protocols, ['h2', 'http/1.1']);
  });
}

// CONNECT 之后的 TLS 握手由 HttpClient 发起，测试 CA 只在请求所在的 zone 生效。
class _MockCaOverrides extends HttpOverrides {
  final _context = SecurityContext()..setTrustedCertificates(_caPath);

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context ?? _context);
}

// 代理只接受固定的测试目标，并把原始字节转发给本地 TLS 端口。
class _ConnectProxy {
  _ConnectProxy(this._server, this._tlsPort);

  final HttpServer _server;
  final int _tlsPort;
  final _sockets = <Socket>{};
  final targets = <String>[];

  int get port => _server.port;

  static Future<_ConnectProxy> start(int tlsPort) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final proxy = _ConnectProxy(server, tlsPort);
    server.listen(proxy._handle);
    return proxy;
  }

  Future<void> _handle(HttpRequest request) async {
    final target = request.uri.toString();
    if (request.method != 'CONNECT' || target != _target) {
      request.response.statusCode = HttpStatus.badRequest;
      await request.response.close();
      return;
    }
    targets.add(target);

    final upstream = await Socket.connect(
      InternetAddress.loopbackIPv4,
      _tlsPort,
    );
    _sockets.add(upstream);
    upstream.done.ignore();
    Socket? client;
    try {
      client = await request.response.detachSocket(writeHeaders: false);
      _sockets.add(client);
      client.done.ignore();
      client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      await client.flush();
      await Future.any<void>([
        upstream.addStream(client),
        client.addStream(upstream),
      ]);
    } finally {
      upstream.destroy();
      client?.destroy();
      _sockets.remove(upstream);
      _sockets.remove(client);
    }
  }

  Future<void> close() async {
    await _server.close(force: true);
    for (final socket in _sockets) {
      socket.destroy();
    }
  }
}
