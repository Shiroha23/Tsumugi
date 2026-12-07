import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/webview/login_storage_capture.dart';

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
      '{"first":"ok","missing":null,"number":1,"object":{}}',
      ['first', 'missing', 'number', 'object'],
    );
    expect(result.values, {'first': 'ok', 'missing': null});
    expect(result.invalidKeys, {'number', 'object'});
  });
}
