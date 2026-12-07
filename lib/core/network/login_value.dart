const maxLoginValueLength = 8192;

/// 校验网页存储值（source-spec §5.1），长度按 UTF-16 码元计算。
bool isValidLoginValue(Object? value) =>
    value is String &&
    value.length <= maxLoginValueLength &&
    !value.codeUnits.any((unit) => unit < 0x20 || unit > 0x7e);
