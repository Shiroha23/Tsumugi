import 'dart:async';
import 'dart:io';

/// 只检查当前代理的监听端口，根路径不需要播放令牌。
Future<bool> isMediaProxyHealthy(Uri origin) async {
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  try {
    return await (() async {
      final request = await client.headUrl(origin.resolve('/'));
      request.followRedirects = false;
      final response = await request.close();
      return response.statusCode == HttpStatus.notFound;
    })().timeout(const Duration(seconds: 2));
  } on IOException {
    return false;
  } on TimeoutException {
    return false;
  } finally {
    client.close(force: true);
  }
}
