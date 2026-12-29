import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 窗口是否已缩成画中画小窗（docs/design/windows.md §5.9「画中画小窗」）。
///
/// 自绘标题栏据此隐藏；快捷键与拖入的文件也不再打开别的页面。
final windowPip = ValueNotifier<bool>(false);

/// Windows 原生窗口的画中画（`windows/runner/window_pip.cpp`）。
abstract final class WindowPip {
  static const _channel = OptionalMethodChannel('tsumugi/window');

  /// 缩成比例为 [aspectRatio]（宽 / 高）的置顶小窗；窗口不支持时返回 false。
  static Future<bool> enter(double aspectRatio) async =>
      await _channel.invokeMethod<bool>('enterPip', aspectRatio) ?? false;

  /// 恢复原来的位置、大小与最大化状态。
  static Future<void> exit() => _channel.invokeMethod<void>('exitPip');

  /// 换了比例不同的视频：面积不变。
  static Future<void> setAspectRatio(double aspectRatio) =>
      _channel.invokeMethod<void>('setPipAspect', aspectRatio);

  /// 鼠标正按着：接下来由系统移动窗口。
  static Future<void> drag() => _channel.invokeMethod<void>('dragPip');
}
