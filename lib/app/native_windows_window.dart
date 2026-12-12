import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart' as acrylic;
import 'package:window_manager/window_manager.dart' as wm;

import 'windows_window.dart';

const _backdrop = acrylic.WindowEffect.mica;

/// window_manager 0.5.x：普通的 Windows 插件，Android / iOS 没有原生部分。
/// 0.6.x 改为经 cnativeapi 为所有平台编译 C++ 库（Linux 上还需 GTK），未采用；
/// 代价是自绘的最大化按钮上不弹出 Windows 11 的贴靠布局，Win+Z 与拖到屏幕边缘仍可贴靠。
class NativeWindowsWindow with wm.WindowListener implements WindowsWindow {
  NativeWindowsWindow._(this.usesMica, bool isMaximized)
    : maximized = ValueNotifier(isMaximized) {
    wm.windowManager.addListener(this);
  }

  static Future<NativeWindowsWindow?> initialize() async {
    if (!Platform.isWindows ||
        defaultTargetPlatform != TargetPlatform.windows) {
      return null;
    }
    await wm.windowManager.ensureInitialized();
    final match = RegExp(r'\bBuild (\d+)\b')
        .firstMatch(Platform.operatingSystemVersion);
    final supportsMica = (int.tryParse(match?.group(1) ?? '') ?? 0) >= 22000;
    if (supportsMica) await acrylic.Window.initialize();
    await wm.windowManager.setTitleBarStyle(
      wm.TitleBarStyle.hidden,
      windowButtonVisibility: false,
    );
    return NativeWindowsWindow._(
      supportsMica,
      await wm.windowManager.isMaximized(),
    );
  }

  @override
  final bool usesMica;

  @override
  final ValueNotifier<bool> maximized;

  @override
  void onWindowMaximize() => maximized.value = true;

  @override
  void onWindowUnmaximize() => maximized.value = false;

  @override
  void minimize() => wm.windowManager.minimize();

  @override
  Future<void> toggleMaximized() async {
    if (await wm.windowManager.isMaximized()) {
      await wm.windowManager.unmaximize();
    } else {
      await wm.windowManager.maximize();
    }
  }

  @override
  void close() => wm.windowManager.close();

  @override
  Future<void> setBrightness(Brightness brightness) async {
    if (usesMica) {
      await acrylic.Window.setEffect(
        effect: _backdrop,
        dark: brightness == Brightness.dark,
      );
    }
  }

  @override
  Widget dragArea(Widget child) => wm.DragToMoveArea(child: child);

  @override
  Widget snapArea(Widget child) => child;
}
