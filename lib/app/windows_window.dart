import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final windowsWindowProvider = Provider<WindowsWindow?>((ref) => null);

abstract class WindowsWindow {
  bool get usesMica;
  ValueListenable<bool> get maximized;
  void minimize();
  void toggleMaximized();
  void close();
  Future<void> setBrightness(Brightness brightness);
  Widget dragArea(Widget child);
  Widget snapArea(Widget child);
}
