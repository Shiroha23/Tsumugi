import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 把应用里选的深浅色告诉 iOS：系统控件（SwiftUI 页面、菜单、键盘、状态栏）按窗口的外观
/// 显示，不跟着设就仍是系统的深浅色（docs/design/ios.md §13）。
class SystemAppearance extends StatefulWidget {
  const SystemAppearance({super.key, required this.mode, required this.child});

  final ThemeMode mode;
  final Widget child;

  @override
  State<SystemAppearance> createState() => _SystemAppearanceState();
}

class _SystemAppearanceState extends State<SystemAppearance> {
  static const _display = OptionalMethodChannel('io.github.tsumugi/display');

  @override
  void initState() {
    super.initState();
    _apply();
  }

  @override
  void didUpdateWidget(SystemAppearance old) {
    super.didUpdateWidget(old);
    if (old.mode != widget.mode) _apply();
  }

  void _apply() =>
      _display.invokeMethod<void>('interfaceStyle', widget.mode.name).ignore();

  @override
  Widget build(BuildContext context) => widget.child;
}
