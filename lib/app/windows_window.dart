import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:window_manager/window_manager.dart';

abstract interface class WindowsWindow {
  ValueListenable<bool> get maximized;
  void minimize();
  void toggleMaximized();
  void close();
  void startDragging();
}

class NativeWindowsWindow with WindowListener implements WindowsWindow {
  NativeWindowsWindow._(bool isMaximized)
    : maximized = ValueNotifier(isMaximized) {
    windowManager.addListener(this);
  }

  static Future<WindowsWindow?> initialize() async {
    if (!Platform.isWindows) return null;
    await windowManager.ensureInitialized();
    await windowManager.setTitleBarStyle(
      TitleBarStyle.hidden,
      windowButtonVisibility: false,
    );
    // 隐藏系统标题栏会改变客户区大小，但 Flutter 的绘制表面不会随之重建，
    // 窗口会一直是白的，直到用户手动调整一次大小；这里主动调整一次。
    final size = await windowManager.getSize();
    await windowManager.setSize(Size(size.width + 1, size.height));
    await windowManager.setSize(size);
    return NativeWindowsWindow._(await windowManager.isMaximized());
  }

  @override
  final ValueNotifier<bool> maximized;

  @override
  void onWindowMaximize() => maximized.value = true;

  @override
  void onWindowUnmaximize() => maximized.value = false;

  @override
  void minimize() => unawaited(windowManager.minimize());

  @override
  void toggleMaximized() => unawaited(
    maximized.value ? windowManager.unmaximize() : windowManager.maximize(),
  );

  @override
  void close() => unawaited(windowManager.close());

  @override
  void startDragging() => unawaited(windowManager.startDragging());
}
