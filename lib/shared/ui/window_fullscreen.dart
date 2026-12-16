import 'package:flutter/foundation.dart';

/// 窗口是否处于全屏（目前只有视频播放页的全屏会打开）。
///
/// Windows 的自绘标题栏据此隐藏，全屏时整个窗口都给内容，
/// 照 WinUI 全屏（`AppWindow` 的 `FullScreen` 呈现方式）不显示标题栏。
final windowFullscreen = ValueNotifier<bool>(false);
