import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show decodeImageFromList;
import 'package:flutter/services.dart';

import 'app_icons.dart';

/// 由 iOS 画好的 SF Symbols，给 Flutter 绘制的界面用（docs/design/ios.md §1.5）。
///
/// 图形只在设备上由系统生成，应用里不带 SF Symbols 的文件。
abstract final class SystemSymbols {
  static const channelName = 'io.github.tsumugi/symbols';
  static const _channel = OptionalMethodChannel(channelName);

  /// 图片里 1 em（字号）的像素数：字号 36、3 倍屏，够最大的图标用。
  static const pixelsPerEm = 108.0;

  static final Map<bool, Map<String, ui.Image>> _images = {};
  static final _requested = <bool>{};
  static final _changes = ValueNotifier(0);

  /// 图片到齐时通知。
  static Listenable get changes => _changes;

  @visibleForTesting
  static bool? debugAvailable;

  static bool get available => debugAvailable ?? Platform.isIOS;

  static ui.Image? of(String name, {required bool bold}) =>
      _images[bold]?[name];

  /// 一次取齐 [appleIcons] 的图形，每种粗细只取一次。没取到的画 [appleIcons] 的原图标。
  static Future<void> load({bool bold = false}) async {
    if (!available || !_requested.add(bold)) return;
    try {
      final data = await _channel.invokeMapMethod<String, Uint8List>('render', {
        'names': appleIcons.values.toSet().toList(),
        'bold': bold,
      });
      if (data == null) return;
      final images = await Future.wait([
        for (final bytes in data.values) decodeImageFromList(bytes),
      ]);
      _images[bold] = Map.fromIterables(data.keys, images);
      _changes.value++;
    } on Exception catch (error) {
      debugPrint('[symbols] $error');
    }
  }

  @visibleForTesting
  static void debugReset() {
    debugAvailable = null;
    _images.clear();
    _requested.clear();
  }
}
