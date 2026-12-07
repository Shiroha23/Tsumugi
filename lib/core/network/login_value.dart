/// 校验网页存储值（source-spec §5.1），长度按 UTF-16 码元计算。
bool isValidLoginValue(Object? value) =>
    value is String &&
    value.length <= 8192 &&
    !value.codeUnits.any(
      (unit) =>
          unit <= 0x1f ||
          (unit >= 0x7f && unit <= 0x9f) ||
          unit == 0x2028 ||
          unit == 0x2029,
    );
