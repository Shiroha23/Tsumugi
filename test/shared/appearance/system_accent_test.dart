import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/appearance/system_accent.dart';

void main() {
  test('AccentPalette 依次为 Light3 到 Dark3，忽略第 8 个补色', () {
    final bytes = Uint8List.fromList([
      for (var i = 1; i <= 8; i++) ...[i * 10, i * 10 + 1, i * 10 + 2, 0],
    ]);
    final shades = accentShadesFromPalette(bytes)!;
    expect(shades, hasLength(7));
    expect(shades['lightest'], const Color.fromARGB(255, 10, 11, 12));
    expect(shades['normal'], const Color.fromARGB(255, 40, 41, 42));
    expect(shades['darkest'], const Color.fromARGB(255, 70, 71, 72));
  });

  test('没有数据或长度不够时返回 null', () {
    expect(accentShadesFromPalette(null), isNull);
    expect(accentShadesFromPalette(Uint8List(27)), isNull);
  });
}
