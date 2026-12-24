import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart'
    show Brightness, Color, ColorScheme, TargetPlatform;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

bool supportsSystemAccent(TargetPlatform platform) =>
    !kIsWeb &&
    switch (platform) {
      TargetPlatform.android ||
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux => true,
      TargetPlatform.iOS || TargetPlatform.fuchsia => false,
    };

typedef WallpaperSchemes = ({ColorScheme light, ColorScheme dark});

final wallpaperSchemesProvider = FutureProvider<WallpaperSchemes?>((ref) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  try {
    final palette = await DynamicColorPlugin.getCorePalette();
    if (palette == null) return null;
    return (
      light: palette.toColorScheme().harmonized(),
      dark: palette.toColorScheme(brightness: Brightness.dark).harmonized(),
    );
  } on PlatformException {
    return null;
  }
});

typedef AccentColorPair = ({Color light, Color dark});

/// 首次查询时读取系统颜色，当前会话内复用。
final systemAccentProvider = FutureProvider<AccentColorPair?>((ref) async {
  final platform = defaultTargetPlatform;
  if (!supportsSystemAccent(platform)) return null;

  try {
    if (platform == TargetPlatform.android) {
      final schemes = await ref.watch(wallpaperSchemesProvider.future);
      return schemes == null
          ? null
          : (light: schemes.light.primary, dark: schemes.dark.primary);
    }
    final accent = await DynamicColorPlugin.getAccentColor();
    return accent == null ? null : (light: accent, dark: accent);
  } on PlatformException {
    return null;
  }
});
