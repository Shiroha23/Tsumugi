import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'native_ui.dart';

OverlayEntry? _current;

/// 屏幕底部的提示，系统玻璃上的文字（docs/design/ios.md §13）。
///
/// 只显示一条：新的一条替换上一条。不挡下面的触摸，由读屏自动读出。
void showNativeMessage(BuildContext context, String text, Duration duration) {
  // 传进来的可能就是最外层 Overlay 自己的 context。
  final state = context is StatefulElement ? context.state : null;
  final overlay = state is OverlayState
      ? state
      : Overlay.of(context, rootOverlay: true);
  _current?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _NativeMessage(
      key: ObjectKey(entry),
      text: text,
      duration: duration,
      onDismissed: () {
        if (_current != entry) return;
        _current = null;
        entry.remove();
      },
      onDisposed: () {
        if (_current == entry) _current = null;
      },
    ),
  );
  _current = entry;
  overlay.insert(entry);
}

class _NativeMessage extends StatefulWidget {
  const _NativeMessage({
    super.key,
    required this.text,
    required this.duration,
    required this.onDismissed,
    required this.onDisposed,
  });

  final String text;
  final Duration duration;
  final VoidCallback onDismissed;

  /// 整个 Overlay 可能先被移除。
  final VoidCallback onDisposed;

  @override
  State<_NativeMessage> createState() => _NativeMessageState();
}

class _NativeMessageState extends State<_NativeMessage> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, widget.onDismissed);
  }

  @override
  void dispose() {
    _timer.cancel();
    widget.onDisposed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    return Positioned(
      left: media.padding.left + nativePageInset,
      right: media.padding.right + nativePageInset,
      // 让出标签栏；弹出键盘时在键盘上方。
      bottom: keyboard > 0 ? keyboard + 8 : media.viewPadding.bottom + 60,
      // 文字高度由系统决定，这里只给出够四行的地方，靠下显示。
      height: media.textScaler.scale(80) + 24,
      child: Semantics(
        container: true,
        liveRegion: true,
        label: widget.text,
        child: ExcludeSemantics(
          child: IgnorePointer(
            child: BloomNativeView(
              child:
                  BloomNativeColumn(
                        alignment: BloomNativeAlignment.center,
                        spacing: 0,
                        children: [
                          BloomNativeSpacer(),
                          BloomNativeGlass(
                            cornerRadius: 22,
                            child: BloomNativeText(
                              widget.text,
                              style: BloomNativeTextStyle.subheadline,
                              maxLines: 4,
                            ).padding(12),
                          ),
                        ],
                      )
                      .frame(expandWidth: true)
                      .colorScheme(
                        Theme.of(context).brightness == Brightness.dark
                            ? BloomNativeColorScheme.dark
                            : BloomNativeColorScheme.light,
                      ),
            ),
          ),
        ),
      ),
    );
  }
}
