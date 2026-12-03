import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/video/media_proxy_health.dart';

void main() {
  // 这里仅用普通 test，避免 widget 测试绑定拦截回环 HTTP 请求。
  late HttpServer server;
  late Uri origin;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    origin = Uri.parse('http://127.0.0.1:${server.port}');
  });

  test('代理自检仅向回环根路径发 HEAD，以 404 为可用', () async {
    final requests = <(String, String)>[];
    var status = HttpStatus.notFound;
    server.listen((request) async {
      requests.add((request.method, request.uri.toString()));
      request.response.statusCode = status;
      await request.response.close();
    });

    expect(await isMediaProxyHealthy(origin), isTrue);
    status = HttpStatus.ok;
    expect(await isMediaProxyHealthy(origin), isFalse);
    expect(requests, [('HEAD', '/'), ('HEAD', '/')]);
  });

  test('服务器收到请求但不回复时，代理自检在 2 秒超时后返回 false', () async {
    final requests = <String>[];
    server.listen((request) => requests.add(request.method));

    final elapsed = Stopwatch()..start();
    final healthy = await isMediaProxyHealthy(origin);
    elapsed.stop();

    expect(healthy, isFalse);
    expect(requests, ['HEAD']);
    // 为计时器调度和 CI 负载保留少量余量。
    expect(elapsed.elapsedMilliseconds, inInclusiveRange(1900, 2500));
  });
}
