import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart' as acrylic;
import 'package:window_manager/window_manager.dart' as native;

import 'windows_window.dart';

const _backdrop = acrylic.WindowEffect.mica;

class NativeWindowsWindow implements WindowsWindow {
  NativeWindowsWindow._(this._window, this.usesMica)
    : maximized = ValueNotifier(_window.isMaximized) {
    _window.addListener((event) {
      if (event is native.WindowMaximizedEvent ||
          event is native.WindowRestoredEvent) {
        maximized.value = _window.isMaximized;
      }
    });
  }

  static Future<NativeWindowsWindow?> initialize() async {
    if (!Platform.isWindows ||
        defaultTargetPlatform != TargetPlatform.windows) {
      return null;
    }
    final window = native.WindowManager.instance.getCurrent();
    if (window == null) return null;
    final match = RegExp(r'\bBuild (\d+)\b')
        .firstMatch(Platform.operatingSystemVersion);
    final supportsMica = (int.tryParse(match?.group(1) ?? '') ?? 0) >= 22000;
    if (supportsMica) await acrylic.Window.initialize();
    window.titleBarStyle = native.TitleBarStyle.hidden;
    window.isWindowControlButtonsVisible = false;
    return NativeWindowsWindow._(window, supportsMica);
  }

  final native.Window _window;

  @override
  final bool usesMica;

  @override
  final ValueNotifier<bool> maximized;

  @override
  void minimize() => _window.minimize();

  @override
  void toggleMaximized() {
    if (_window.isMaximized) {
      _window.unmaximize();
    } else {
      _window.maximize();
    }
  }

  @override
  void close() => _window.close();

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
  Widget dragArea(Widget child) => native.DragToMoveArea(child: child);

  @override
  Widget snapArea(Widget child) => native.MaximizeButtonArea(child: child);
}
