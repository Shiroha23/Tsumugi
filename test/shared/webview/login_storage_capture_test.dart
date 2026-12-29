import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/network/source_http_client.dart';
import 'package:tsumugi/shared/webview/login_storage_capture.dart';
import 'package:tsumugi/shared/webview/webview_models.dart';

import 'webview_fakes.dart';
import '../../support/l10n.dart';

void main() {
  test('网页存储结果拒绝非对象、未知键、非字符串输入与无效 JSON', () {
    for (final response in ['[]', 'null', '{"extra":null}', {}, '{broken']) {
      expect(
        () => parseLocalStorage(response, ['first']),
        throwsFormatException,
      );
    }
  });
  test('网页存储结果只接受字符串或 null，并报告值类型无效的键', () {
    final result = parseLocalStorage(
      '{"first":"ok","missing":null,"number":1,"object":{},"marked":[null]}',
      ['first', 'missing', 'number', 'object', 'marked'],
    );
    expect(result.values, {'first': 'ok', 'missing': null});
    expect(result.invalidKeys, {'number', 'object', 'marked'});
  });

  final longKey = 'k' * 64;
  final atLimit = '{"$longKey":"${r'\u0000' * 8192}"} ';
  test('JSON 长度恰好达到上限时正常解码', () {
    expect(atLimit.length, 8192 * 6 + 64 + 6 + 2);
    expect(
      parseLocalStorage(atLimit, [longKey]).values[longKey],
      '\x00' * 8192,
    );
  });

  test('超长的无效 JSON 在解码前被拒绝', () {
    final oversized = '$atLimit!';
    expect(
      () => parseLocalStorage(oversized, [longKey]),
      throwsA(
        isA<FormatException>().having((e) => e.message, '原因', contains('超限')),
      ),
    );
  });

  final url = Uri.parse('https://example.com/login');
  final request = VerificationRequest.fromConfig(
    SourceNetworkConfig(
      sourceId: 'test',
      baseUrl: url,
      loginStorageKeys: ['key'],
    ),
    url: url,
  );

  test('超长读取结果提示读取失败并保留之前的令牌', () async {
    final capture = LoginStorageCapture(request);
    final store = FakeWebCookieStore()
      ..currentUrl = url
      ..onReadStorage = (keys) => parseLocalStorage('{"key":"saved"}', keys);
    expect(await capture.capture(store), isNull);
    store.onReadStorage = (keys) => parseLocalStorage('$atLimit!', keys);
    expect(await capture.capture(store), saysZh(contains('读取网页存储失败')));
    expect(capture.values, {'key': 'saved'});
  });

  test('十次加载请求合并为进行中一次与待执行一次', () async {
    final capture = LoginStorageCapture(request);
    final started = Completer<void>();
    final release = Completer<void>();
    final store = FakeWebCookieStore()
      ..currentUrl = url
      ..onReadStorage = (_) async {
        if (!started.isCompleted) {
          started.complete();
          await release.future;
        }
        return parseLocalStorage('{"key":"ok"}', ['key']);
      };
    final first = capture.capture(store, expectedUrl: url);
    await started.future;
    final reads = [
      first,
      for (var i = 1; i < 10; i++) capture.capture(store, expectedUrl: url),
    ];
    release.complete();
    await Future.wait(reads);
    expect(store.storageReads, 2);
    expect(capture.values, {'key': 'ok'});
  });

  test('完成替换待执行项，进行中的读取卡住时最后一次仍限时返回', () async {
    final capture = LoginStorageCapture(request);
    final blocked = Completer<LocalStorageRead>();
    final started = Completer<void>();
    final store = FakeWebCookieStore()
      ..currentUrl = url
      ..onReadStorage = (_) {
        started.complete();
        return blocked.future;
      };
    final first = capture.capture(store, expectedUrl: url);
    await started.future;
    final superseded = capture.capture(
      store,
      expectedUrl: Uri.parse('https://other.example.com'),
    );
    final lastRead = Completer<void>();
    store.onReadStorage = (_) {
      lastRead.complete();
      return parseLocalStorage('{"key":"final"}', ['key']);
    };
    final finish = capture.capture(store);
    expect(await finish.timeout(const Duration(seconds: 8)), isNull);
    expect(lastRead.isCompleted, isTrue);
    expect(await superseded, isNull);
    expect(await first, saysZh(contains('读取网页存储失败')));
    expect(store.storageReads, 2);
    expect(capture.values, {'key': 'final'});
    blocked.complete(parseLocalStorage('{"key":"late"}', ['key']));
    await pumpEventQueue();
    expect(capture.values, {'key': 'final'});
  });
}
