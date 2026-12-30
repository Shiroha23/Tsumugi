import 'package:flutter/services.dart';

/// 全屏时上下滑动调节的两项（architecture §5.2「控件」）。
enum VideoLevel { brightness, volume }

/// 屏幕亮度与系统媒体音量，都是 0–1；widget 测试中替换为假实现。
abstract interface class VideoLevels {
  /// 当前值；这台设备不能调时为 null。
  Future<double?> read(VideoLevel level);

  Future<void> write(VideoLevel level, double value);

  /// 离开播放页：亮度恢复成原来的，音量保留。
  Future<void> reset();
}

/// 没有原生实现时 [read] 返回 null，手势不起作用。
class PlatformVideoLevels implements VideoLevels {
  const PlatformVideoLevels();

  static const _channel = OptionalMethodChannel(
    'io.github.tsumugi/video_levels',
  );

  @override
  Future<double?> read(VideoLevel level) async {
    try {
      return await _channel.invokeMethod<double>('read', level.name);
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> write(VideoLevel level, double value) =>
      _invoke('write', {'level': level.name, 'value': value});

  @override
  Future<void> reset() => _invoke('reset');

  Future<void> _invoke(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on PlatformException {
      // 系统不允许时保持原样。
    }
  }
}
