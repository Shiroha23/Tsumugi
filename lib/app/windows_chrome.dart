import 'package:flutter/material.dart';

import '../shared/theme/app_tokens.dart';
import '../shared/widgets/window_class.dart';
import 'windows_window.dart';

class WindowsChrome extends StatelessWidget {
  const WindowsChrome({super.key, required this.window, required this.child});

  static const captionHeight = 32.0;
  static const captionKey = ValueKey('windows-title-bar');
  static const dragKey = ValueKey('windows-title-bar-drag');

  final WindowsWindow window;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      children: [
        ColoredBox(
          key: captionKey,
          color: WindowClass.of(context) == WindowClass.expanded
              ? colors.sidebar
              : colors.background,
          child: SizedBox(
            height: captionHeight,
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    key: dragKey,
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onPanStart: (_) => window.startDragging(),
                    onDoubleTap: window.toggleMaximized,
                    child: const SizedBox.expand(),
                  ),
                ),
                _CaptionButton(
                  label: '最小化',
                  icon: Icons.remove,
                  onPressed: window.minimize,
                ),
                ValueListenableBuilder(
                  valueListenable: window.maximized,
                  builder: (context, maximized, _) => _CaptionButton(
                    label: maximized ? '还原' : '最大化',
                    icon: maximized ? Icons.filter_none : Icons.crop_square,
                    onPressed: window.toggleMaximized,
                  ),
                ),
                _CaptionButton(
                  label: '关闭窗口',
                  icon: Icons.close,
                  destructive: true,
                  onPressed: window.close,
                ),
              ],
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _CaptionButton extends StatelessWidget {
  const _CaptionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.destructive = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      label: label,
      child: SizedBox(
        width: 46,
        height: WindowsChrome.captionHeight,
        child: TextButton(
          onPressed: onPressed,
          style: ButtonStyle(
            animationDuration: Duration.zero,
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (!states.contains(WidgetState.hovered) &&
                  !states.contains(WidgetState.pressed)) {
                return Colors.transparent;
              }
              return destructive ? const Color(0xFFC42B1C) : colors.selected;
            }),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) =>
                  destructive &&
                      (states.contains(WidgetState.hovered) ||
                          states.contains(WidgetState.pressed))
                  ? Colors.white
                  : colors.text,
            ),
          ),
          child: Icon(icon, size: 16),
        ),
      ),
    );
  }
}
