import 'dart:async';

import 'package:flutter/material.dart';

import '../shared/theme/app_tokens.dart';
import 'windows_window.dart';

class WindowsChrome extends StatefulWidget {
  const WindowsChrome({super.key, required this.window, required this.child});

  static const captionHeight = 32.0;

  final WindowsWindow window;
  final Widget child;

  @override
  State<WindowsChrome> createState() => _WindowsChromeState();
}

class _WindowsChromeState extends State<WindowsChrome> {
  Brightness? _brightness;

  @override
  Widget build(BuildContext context) {
    final window = widget.window;
    final brightness = Theme.of(context).brightness;
    if (_brightness != brightness) {
      _brightness = brightness;
      unawaited(window.setBrightness(brightness));
    }
    // 标题栏融合（architecture §4.8）：不单独占一行。页面与侧栏从窗口顶边开始绘制，
    // 侧栏的 Mica 一直透到顶边；顶部 32px 用 MediaQuery 的上边距让出，顶栏与侧栏内容随之下移，
    // 窗口按钮画在内容区右上角，其余部分可拖动窗口。
    final media = MediaQuery.of(context);
    return Stack(
      children: [
        MediaQuery(
          data: media.copyWith(
            padding: media.padding.copyWith(
              top: media.padding.top + WindowsChrome.captionHeight,
            ),
            viewPadding: media.viewPadding.copyWith(
              top: media.viewPadding.top + WindowsChrome.captionHeight,
            ),
          ),
          child: widget.child,
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: WindowsChrome.captionHeight,
          child: Row(
            children: [
              Expanded(child: window.dragArea(const SizedBox.expand())),
              _CaptionButton(
                label: '最小化',
                glyph: _CaptionGlyph.minimize,
                onPressed: window.minimize,
              ),
              ValueListenableBuilder<bool>(
                valueListenable: window.maximized,
                builder: (context, maximized, _) => window.snapArea(
                  _CaptionButton(
                    label: maximized ? '还原' : '最大化',
                    glyph: maximized
                        ? _CaptionGlyph.restore
                        : _CaptionGlyph.maximize,
                    onPressed: window.toggleMaximized,
                  ),
                ),
              ),
              _CaptionButton(
                label: '关闭窗口',
                glyph: _CaptionGlyph.close,
                onPressed: window.close,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _CaptionGlyph { minimize, maximize, restore, close }

class _CaptionButton extends StatelessWidget {
  const _CaptionButton({
    required this.label,
    required this.glyph,
    required this.onPressed,
  });

  final String label;
  final _CaptionGlyph glyph;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final close = glyph == _CaptionGlyph.close;
    return Semantics(
      label: label,
      child: SizedBox(
        width: 46,
        height: 32,
        child: TextButton(
          onPressed: onPressed,
          style: ButtonStyle(
            animationDuration: Duration.zero,
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            overlayColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.hovered)) {
                return close ? const Color(0xFFC42B1C) : colors.selected;
              }
              return Colors.transparent;
            }),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => close && states.contains(WidgetState.hovered)
                  ? Colors.white
                  : colors.text,
            ),
            side: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? BorderSide(width: 2, color: colors.accent)
                  : BorderSide.none,
            ),
          ),
          child: Builder(
            builder: (context) => CustomPaint(
              size: const Size.square(12),
              painter: _CaptionPainter(
                glyph,
                DefaultTextStyle.of(context).style.color!,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptionPainter extends CustomPainter {
  const _CaptionPainter(this.glyph, this.color);

  final _CaptionGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    switch (glyph) {
      case _CaptionGlyph.minimize:
        canvas.drawLine(const Offset(1, 6), const Offset(11, 6), stroke);
      case _CaptionGlyph.maximize:
        canvas.drawRect(const Rect.fromLTWH(1.5, 1.5, 9, 9), stroke);
      case _CaptionGlyph.restore:
        canvas.drawPath(
          Path()
            ..moveTo(4.5, 4.5)
            ..lineTo(4.5, 1.5)
            ..lineTo(10.5, 1.5)
            ..lineTo(10.5, 7.5)
            ..lineTo(7.5, 7.5),
          stroke,
        );
        canvas.drawRect(const Rect.fromLTWH(1.5, 4.5, 6, 6), stroke);
      case _CaptionGlyph.close:
        canvas.drawLine(
          const Offset(1.5, 1.5),
          const Offset(10.5, 10.5),
          stroke,
        );
        canvas.drawLine(
          const Offset(10.5, 1.5),
          const Offset(1.5, 10.5),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(_CaptionPainter oldDelegate) =>
      oldDelegate.glyph != glyph || oldDelegate.color != color;
}
