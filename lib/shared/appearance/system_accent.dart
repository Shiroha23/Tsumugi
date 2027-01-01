import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart'
    show Brightness, Color, ColorScheme, TargetPlatform;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException, Uint8List;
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

/// [shades] 是 Windows 为强调色生成的各档（`AccentPalette`），键名同 fluent_ui 的
/// `AccentColor.swatch`；其他平台为 null。
typedef AccentColorPair = ({
  Color light,
  Color dark,
  Map<String, Color>? shades,
});

const _window = MethodChannel('tsumugi/window');

/// Windows 的 `AccentPalette`：8 个 RGBA，依次为 Light3、Light2、Light1、强调色、
/// Dark1、Dark2、Dark3 和一个不用的补色。
Map<String, Color>? accentShadesFromPalette(Uint8List? bytes) {
  if (bytes == null || bytes.length < 28) return null;
  const names = [
    'lightest',
    'lighter',
    'light',
    'normal',
    'dark',
    'darker',
    'darkest',
  ];
  return {
    for (final (i, name) in names.indexed)
      name: Color.fromARGB(
        255,
        bytes[i * 4],
        bytes[i * 4 + 1],
        bytes[i * 4 + 2],
      ),
  };
}

Future<Map<String, Color>?> _windowsAccentShades() async {
  try {
    return accentShadesFromPalette(
      await _window.invokeMethod<Uint8List>('accentPalette'),
    );
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

/// 首次查询时读取系统颜色，当前会话内复用。
final systemAccentProvider = FutureProvider<AccentColorPair?>((ref) async {
  final platform = defaultTargetPlatform;
  if (!supportsSystemAccent(platform)) return null;

  try {
    if (platform == TargetPlatform.android) {
      final schemes = await ref.watch(wallpaperSchemesProvider.future);
      return schemes == null
          ? null
          : (
              light: schemes.light.primary,
              dark: schemes.dark.primary,
              shades: null,
            );
    }
    final accent = await DynamicColorPlugin.getAccentColor();
    if (accent == null) return null;
    final shades = platform == TargetPlatform.windows
        ? await _windowsAccentShades()
        : null;
    return (light: accent, dark: accent, shades: shades);
  } on PlatformException {
    return null;
  }
});
