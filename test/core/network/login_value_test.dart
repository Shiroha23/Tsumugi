import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/network/login_value.dart';

void main() {
  test('登录值最多 8192 个 ASCII 字符', () {
    expect(isValidLoginValue('a' * 8192), isTrue);
    expect(isValidLoginValue('a' * 8193), isFalse);
  });

  test('只接受可见 ASCII 与空格，拒绝中文、emoji 与 DEL', () {
    for (final value in [null, 1, {}, []]) {
      expect(isValidLoginValue(value), isFalse);
    }
    for (final point in [
      ...List.generate(32, (i) => i),
      ...List.generate(33, (i) => 0x7f + i),
      0x2028,
      0x2029,
    ]) {
      expect(isValidLoginValue('a${String.fromCharCode(point)}b'), isFalse);
    }
    for (final value in ['中文', '😀', '\u00a0', '\x7f']) {
      expect(isValidLoginValue(value), isFalse);
    }
    expect(isValidLoginValue(' !~ '), isTrue);
  });
}
