import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/network/login_value.dart';

void main() {
  test('登录值长度按 UTF-16 码元计算', () {
    expect(isValidLoginValue('😀' * 4096), isTrue);
    expect(isValidLoginValue('${'😀' * 4096}a'), isFalse);
    expect(isValidLoginValue('a' * 8192), isTrue);
    expect(isValidLoginValue('a' * 8193), isFalse);
  });

  test('拒绝非字符串与所有规定的控制字符', () {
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
    expect(isValidLoginValue(' a\u00a0中文 '), isTrue);
  });
}
