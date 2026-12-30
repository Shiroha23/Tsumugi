import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/network/source_http_client.dart';

import '../test/core/network/mock_source_connector.dart';
import 'test_mock.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('源的 TLS 请求协商 HTTP/2 并回退到 HTTP/1.1', (_) async {
    final mock = await TestMock.start(tls: true);
    addTearDown(mock.close);
    final port = mock.tlsH1Port;
    if (port == null) {
      fail('缺少 HTTP/1.1 专用 TLS 端口（TSUMUGI_MOCK_TLS_H1_PORT）');
    }
    final connector = MockSourceConnector(
      InternetAddress(mock.origin.host),
      mock.origin.port,
      tlsPort: mock.tlsPort!,
      tlsH1Port: port,
      caPem: await mock.fixture('tls/ca.pem'),
    );
    final client = DioSourceHttpClient(
      SourceNetworkConfig(
        sourceId: 'com.example.h2',
        baseUrl: Uri.parse('https://h2.example.com'),
      ),
      connector: connector,
    );
    addTearDown(client.close);

    // 这里检查协商结果，不检查快慢：iOS 模拟器上应用的首次 TLS 握手量到过 3 秒以上，
    // 默认的 15 秒超时在繁忙的 CI 机器上出现过一次。
    final h2 = await client.request(
      const NetRequest('/h2/info', timeout: Duration(seconds: 30)),
    );
    expect(h2.status, 200);
    expect((await mock.requests()).last.protocol, 'h2');

    final h1 = await client.request(
      NetRequest('https://h2.example.com:$port/h2/info'),
    );
    expect(h1.status, 200);
    expect((await mock.requests()).last.protocol, 'http/1.1');
  });
}
