import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http2/http2.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/network/negotiating_http_adapter.dart';
import 'package:tsumugi/core/network/network_exception.dart';
import 'package:tsumugi/core/network/source_connector.dart';
import 'package:tsumugi/core/network/source_http_client.dart';

import 'mock_source_connector.dart';
import 'mock_support.dart';

const _deadline = Duration(seconds: 3);
const _idle = Duration(milliseconds: 350);

void main() {
  test('生产连接器使用测试 CA 协商 h2 并支持 HTTP/1.1 回退', () async {
    final mock = await MockServer.start(tlsPort: 0, tlsH1Port: 0);
    addTearDown(mock.close);
    final adapter = _adapter();
    final client = _client(adapter, mock.tlsPort!);
    final payload = 'test data ' * 20000;
    final response = await client.request(
      NetRequest('/echo', method: 'POST', body: NetBody.text(payload)),
    );
    expect(response.status, 200);
    expect(mock.requests.single.protocol, 'h2');
    expect(mock.requests.single.body, payload);
    final h1 = await client.request(
      NetRequest('https://127.0.0.1:${mock.tlsH1Port}/h2/info'),
    );
    expect(h1.status, 200);
    expect(mock.requests.last.protocol, 'http/1.1');
  });

  test('生产连接器在 TCP 建连阶段取消会结束建连 Future', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((peer) => peer.destroy());
    final task = await const DefaultSourceConnector().startConnect(
      '127.0.0.1',
      server.port,
      tls: false,
    );
    addTearDown(task.cancel);
    final failed = expectLater(task.socket, throwsA(isA<SocketException>()));
    task.cancel();
    await failed.timeout(_deadline);
  });

  test('fetch 前已取消的请求不创建复用连接上的流', () async {
    final mock = await MockServer.start(tlsPort: 0);
    addTearDown(mock.close);
    final adapter = _adapter(idleTimeout: _idle);
    RequestOptions options(String path) => RequestOptions(
      path: 'https://127.0.0.1:${mock.tlsPort}$path',
      followRedirects: false,
    );
    final warmup = await adapter.fetch(options('/h2/info'), null, null);
    await warmup.stream.drain<void>();
    expect(mock.activeH2Connections, 1);

    final cancel = Completer<void>()..complete();
    await expectLater(
      adapter.fetch(options('/echo'), null, cancel.future),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
    expect(adapter.debugActiveStreams, 0);
    await _until(() => mock.activeH2Connections == 0);
    expect(mock.hits('/echo'), 0);
  });

  test('空闲时限到达后关闭连接，下一次请求新建连接', () async {
    final mock = await MockServer.start(tlsPort: 0);
    addTearDown(mock.close);
    final client = _client(_adapter(idleTimeout: _idle), mock.tlsPort!);
    await client.request(const NetRequest('/h2/info'));
    expect(mock.activeH2Connections, 1);
    await _until(() => mock.activeH2Connections == 0);
    expect((await client.request(const NetRequest('/h2/info'))).status, 200);
    expect(mock.h2Connections, 2);
  });

  test('对端在协商 h2 后立即断开时报告连接错误并允许重试', () async {
    final peer = await _SettingsPeer.start(disconnect: true);
    final adapter = _adapter();
    expect(adapter.settingsTimeout, const Duration(seconds: 10));
    final client = _client(adapter, peer.port, maxRetries: 1);
    await expectLater(
      client.request(const NetRequest('/h2/info')).timeout(_deadline),
      throwsA(_error(NetworkErrorKind.connection)),
    );
    expect(peer.accepted, 2);
    expect(adapter.debugPendingProbes, 0);
  });

  test('对端不发送初始 SETTINGS 时报告连接错误并清理探测', () async {
    final peer = await _SettingsPeer.start();
    final adapter = _adapter(
      settingsTimeout: const Duration(milliseconds: 100),
    );
    final client = _client(adapter, peer.port, maxRetries: 1);
    await expectLater(
      client.request(const NetRequest('/h2/info')),
      throwsA(_error(NetworkErrorKind.connection)),
    );
    await _until(() => peer.accepted == 2 && peer.active.isEmpty);
    expect(adapter.debugPendingProbes, 0);
  });

  test('对端并发上限为零时关闭连接并停止建连', () async {
    final mock = await MockServer.start(
      tlsPort: 0,
      h2Settings: const ServerSettings(concurrentStreamLimit: 0),
    );
    addTearDown(mock.close);
    final connector = MockSourceConnector(
      InternetAddress.loopbackIPv4,
      mock.port,
      tlsPort: mock.tlsPort!,
      caPem: File('test/fixtures/tls/ca.pem').readAsStringSync(),
    );
    final adapter = _adapter(connector: connector);
    final client = _client(adapter, mock.tlsPort!);
    await expectLater(
      client.request(const NetRequest('/h2/info', method: 'POST')),
      throwsA(_error(NetworkErrorKind.connection)),
    );
    expect(connector.connections, hasLength(1));
    await _until(() => connector.closedConnections == 1);
    expect(mock.requests, isEmpty);
    expect(adapter.debugPendingProbes, 0);
  });

  test('达到对端并发上限时另开连接', () async {
    final mock = await MockServer.start(
      tlsPort: 0,
      h2Settings: const ServerSettings(concurrentStreamLimit: 1),
    );
    addTearDown(mock.close);
    final client = _client(_adapter(), mock.tlsPort!);
    final held = await client.openStream(
      const NetRequest('/slow-body?ms=5000'),
    );
    final sub = held.body.listen((_) {});
    sub.pause();
    addTearDown(sub.cancel);
    expect((await client.request(const NetRequest('/h2/info'))).status, 200);
    expect(mock.activeH2Connections, 2);
  });

  for (final close in [false, true]) {
    test(
      close ? '探测 SETTINGS 期间 close 清理连接' : '探测 SETTINGS 期间取消清理连接',
      () async {
        final peer = await _SettingsPeer.start();
        final adapter = _adapter();
        final client = _client(adapter, peer.port);
        final cancellation = NetCancellation();
        final failed = expectLater(
          client.request(NetRequest('/h2/info', cancellation: cancellation)),
          throwsA(
            _error(
              close ? NetworkErrorKind.connection : NetworkErrorKind.cancelled,
            ),
          ),
        );
        await _until(() => peer.sawPreface);
        expect(adapter.debugPendingProbes, 1);
        if (close) {
          adapter.close(force: true);
        } else {
          cancellation.cancel();
        }
        await failed.timeout(_deadline);
        await _until(
          () => peer.active.isEmpty && adapter.debugPendingProbes == 0,
        );
      },
    );
  }
}

DefaultSourceConnector _connector() => DefaultSourceConnector(
  context: SecurityContext()
    ..setTrustedCertificates('test/fixtures/tls/ca.pem'),
);

NegotiatingHttpAdapter _adapter({
  SourceConnector? connector,
  Duration idleTimeout = const Duration(seconds: 15),
  Duration settingsTimeout = const Duration(seconds: 10),
}) {
  final adapter = NegotiatingHttpAdapter(
    connector: connector ?? _connector(),
    proxyEnvironment: const {},
    idleTimeout: idleTimeout,
    settingsTimeout: settingsTimeout,
  );
  addTearDown(() => adapter.close(force: true));
  return adapter;
}

DioSourceHttpClient _client(
  NegotiatingHttpAdapter adapter,
  int port, {
  int maxRetries = 0,
}) {
  final client = DioSourceHttpClient(
    SourceNetworkConfig(
      sourceId: 'com.example.h2',
      baseUrl: Uri.parse('https://127.0.0.1:$port'),
      maxRetries: maxRetries,
      timeout: const Duration(seconds: 5),
      retryBaseDelay: const Duration(milliseconds: 1),
    ),
    adapter: adapter,
  );
  addTearDown(client.close);
  return client;
}

Matcher _error(NetworkErrorKind kind) =>
    isA<NetworkException>().having((e) => e.kind, 'kind', kind);

Future<void> _until(bool Function() ready) async {
  final timer = Stopwatch()..start();
  while (!ready() && timer.elapsed < _deadline) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ready(), isTrue);
}

class _SettingsPeer {
  _SettingsPeer(this.port);

  final int port;
  final active = <SecureSocket>{};
  int accepted = 0;
  bool sawPreface = false;

  static Future<_SettingsPeer> start({bool disconnect = false}) async {
    final context = MockServer.testTlsContext()..setAlpnProtocols(['h2'], true);
    final server = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    final peer = _SettingsPeer(server.port);
    addTearDown(() async {
      for (final socket in peer.active.toList()) {
        socket.destroy();
      }
      await server.close();
    });
    server.listen((socket) {
      expect(socket.selectedProtocol, 'h2');
      peer.accepted++;
      if (disconnect) {
        socket.destroy();
        return;
      }
      peer.active.add(socket);
      socket.listen(
        (_) => peer.sawPreface = true,
        onDone: () {
          peer.active.remove(socket);
          socket.destroy();
        },
      );
    });
    return peer;
  }
}
