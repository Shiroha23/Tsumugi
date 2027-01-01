import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/widgets.dart';

import '../l10n/l10n.dart';

/// 窗口按钮；[hit] 是 Windows 的命中测试值（`HTMINBUTTON` 等），与原生侧共用。
enum WindowButton {
  minimize(8),
  maximize(9),
  close(20);

  const WindowButton(this.hit);
  final int hit;

  static WindowButton? fromHit(Object? hit) =>
      values.where((button) => button.hit == hit).firstOrNull;
}

/// 原生侧发来的按钮状态：鼠标在标题栏里归系统处理，Flutter 收不到悬停与按下。
typedef WindowButtonsState = ({
  WindowButton? hover,
  WindowButton? pressed,
  bool maximized,
});

/// 标题栏右侧的最小化、最大化（还原）与关闭按钮，与标题栏同高
/// （docs/design/windows.md §3「窗口按钮」）。
class WindowButtons extends StatelessWidget {
  const WindowButtons({
    super.key,
    required this.state,
    required this.active,
    required this.resources,
    required this.onPressed,
  });

  static const buttonWidth = 46.0;
  static const width = buttonWidth * 3;
  static const _closeFill = Color(0xffc42b1c);
  static const _maximizeIcon = IconData(
    0xe922,
    fontFamily: 'SegoeIcons',
    fontPackage: 'fluent_ui',
  );

  final WindowButtonsState state;

  /// 窗口是否有焦点。
  final bool active;
  final f.ResourceDictionary resources;

  /// 只供读屏触发；鼠标点击由原生侧处理。
  final ValueChanged<WindowButton> onPressed;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final button in WindowButton.values) _build(context, button),
    ],
  );

  Widget _build(BuildContext context, WindowButton button) {
    final pressed = state.pressed == button;
    final hovered = state.hover == button;
    final close = button == WindowButton.close;
    final (fill, foreground) = switch ((pressed, hovered)) {
      (true, _) when close => (
        _closeFill.withValues(alpha: .9),
        const Color(0xb3ffffff),
      ),
      (_, true) when close => (_closeFill, const Color(0xffffffff)),
      (true, _) => (
        resources.subtleFillColorTertiary,
        resources.textFillColorSecondary,
      ),
      (_, true) => (
        resources.subtleFillColorSecondary,
        resources.textFillColorPrimary,
      ),
      _ => (
        const Color(0x00000000),
        active
            ? resources.textFillColorPrimary
            : resources.textFillColorDisabled,
      ),
    };
    final l10n = context.l10n;
    final (icon, label) = switch (button) {
      WindowButton.minimize => (
        f.WindowsIcons.chrome_minimize,
        l10n.windowMinimize,
      ),
      WindowButton.maximize when state.maximized => (
        f.WindowsIcons.chrome_restore,
        l10n.windowRestore,
      ),
      WindowButton.maximize => (_maximizeIcon, l10n.windowMaximize),
      WindowButton.close => (f.WindowsIcons.chrome_close, l10n.close),
    };
    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: () => onPressed(button),
      child: ExcludeSemantics(
        child: ColoredBox(
          color: fill,
          child: SizedBox(
            width: buttonWidth,
            child: Center(child: Icon(icon, size: 10, color: foreground)),
          ),
        ),
      ),
    );
  }
}
