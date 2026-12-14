import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart' show Color, TargetPlatform;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/accent_contrast.dart';

bool supportsSystemAccent(TargetPlatform platform) =>
    !kIsWeb &&
    switch (platform) {
      TargetPlatform.android ||
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux => true,
      TargetPlatform.iOS || TargetPlatform.fuchsia => false,
    };

/// 首次查询时读取系统颜色，当前会话内复用。
final systemAccentProvider = FutureProvider<AccentColorPair?>((ref) async {
  final platform = defaultTargetPlatform;
  if (!supportsSystemAccent(platform)) return null;

  try {
    if (platform == TargetPlatform.android) {
      final palette = await DynamicColorPlugin.getCorePalette();
      if (palette == null) return null;
      return (
        light: Color(palette.primary.get(40)),
        dark: Color(palette.primary.get(80)),
      );
    }
    final accent = await DynamicColorPlugin.getAccentColor();
    return accent == null ? null : (light: accent, dark: accent);
  } on PlatformException {
    return null;
  }
});
