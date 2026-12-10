import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

const _seed = Color(0xFF6750A4);

/// Windows 中文回退字体，避免逐字回退到不同字体造成同一词内字重不一。
const windowsCjkFontFallback = ['Microsoft YaHei UI', 'Microsoft YaHei'];

/// 当前平台的中文回退字体：Windows 为 [windowsCjkFontFallback]，其他平台为 null（用系统默认）。
/// 自建 `ThemeData` 的页面也要传入它，否则不继承全局主题的回退字体。
List<String>? get platformCjkFontFallback =>
    defaultTargetPlatform == TargetPlatform.windows
    ? windowsCjkFontFallback
    : null;

ThemeData buildTheme(Brightness brightness) {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: _seed, brightness: brightness),
    fontFamilyFallback: platformCjkFontFallback,
    useMaterial3: true,
  );
}
