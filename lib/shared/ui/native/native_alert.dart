import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import 'native_ui.dart';

/// 警告框里的一个按钮。
typedef NativeAlertAction = ({String label, bool cancel, bool enabled});

/// 系统警告框（docs/design/ios.md §4.7、§13），返回点的是第几个按钮；没有点就关闭时为 null。
Future<int?> showNativeAlert(
  BuildContext context, {
  required String title,
  String? message,
  required List<NativeAlertAction> actions,
}) => _show<int>(
  context,
  (complete) => _NativeAlert(
    title: title,
    message: message,
    onResult: complete,
    children: (press) => [
      for (final (i, action) in actions.indexed)
        _button(
          action.label,
          key: '$i',
          cancel: action.cancel,
          onPressed: action.enabled ? () => press(i) : null,
        ),
    ],
  ),
);

/// 只填一行文字的系统警告框；没填时确认按钮不可点，取消时返回 null。
Future<String?> showNativePrompt(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  String? placeholder,
  String initialText = '',
}) => _show<String>(context, (complete) {
  var text = initialText;
  return _NativeAlert(
    title: title,
    message: message,
    // 0 为取消，1 为确认。
    onResult: (index) => complete(index == 1 ? text.trim() : null),
    children: (press) => [
      BloomNativeTextField(
        key: 'text',
        placeholder: placeholder ?? '',
        value: text,
        autocorrect: false,
        capitalization: BloomNativeTextCapitalization.none,
        onChanged: (value) {
          text = value;
          press(null);
        },
      ),
      _button(
        context.l10n.cancel,
        key: 'cancel',
        cancel: true,
        onPressed: () => press(0),
      ),
      _button(
        confirm,
        key: 'confirm',
        onPressed: text.trim().isEmpty ? null : () => press(1),
      ),
    ],
  );
});

BloomNativeNode _button(
  String label, {
  required String key,
  bool cancel = false,
  required VoidCallback? onPressed,
}) => BloomNativeButton(
  key: key,
  label: label,
  style: BloomNativeButtonStyle.automatic,
  role: cancel ? BloomNativeButtonRole.cancel : BloomNativeButtonRole.normal,
  onPressed: onPressed,
);

Future<T?> _show<T>(
  BuildContext context,
  Widget Function(ValueChanged<T?> complete) builder,
) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final result = Completer<T?>();
  void complete(T? value) {
    if (!result.isCompleted) result.complete(value);
  }

  late final OverlayEntry entry;
  final alert = builder(complete);
  entry = OverlayEntry(
    // 只是系统警告框的宿主，自己什么都不画。
    builder: (_) => _Host(
      onGone: () => complete(null),
      onClosed: () => entry.remove(),
      closed: result.future,
      child: alert,
    ),
  );
  overlay.insert(entry);
  return result.future;
}

/// 结果出来后多留一会儿，等系统收回警告框再移除。
class _Host extends StatefulWidget {
  const _Host({
    required this.closed,
    required this.onClosed,
    required this.onGone,
    required this.child,
  });

  final Future<Object?> closed;
  final VoidCallback onClosed;
  final VoidCallback onGone;
  final Widget child;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.closed.whenComplete(() {
      if (!mounted) return;
      _timer = Timer(const Duration(milliseconds: 600), widget.onClosed);
    }).ignore();
  }

  @override
  void dispose() {
    _timer?.cancel();
    // 整个界面先被移除时也要有结果。
    widget.onGone();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Positioned.fill(child: IgnorePointer(child: widget.child));
}

class _NativeAlert extends StatefulWidget {
  const _NativeAlert({
    required this.title,
    required this.message,
    required this.onResult,
    required this.children,
  });

  final String title;
  final String? message;
  final ValueChanged<int?> onResult;

  /// 传 null 只表示内容变了，要重新描述。
  final List<BloomNativeNode> Function(ValueChanged<int?> press) children;

  @override
  State<_NativeAlert> createState() => _NativeAlertState();
}

class _NativeAlertState extends State<_NativeAlert> {
  bool _shown = true;
  Timer? _dismissed;

  @override
  void dispose() {
    _dismissed?.cancel();
    super.dispose();
  }

  void _press(int? index) {
    if (index == null) {
      setState(() {});
      return;
    }
    _dismissed?.cancel();
    widget.onResult(index);
    setState(() => _shown = false);
  }

  /// 点按钮时系统也会报告关闭，两者先后不定：稍等按钮的事件。
  void _onDismiss() {
    if (!_shown) return;
    _dismissed ??= Timer(const Duration(milliseconds: 300), () {
      if (!_shown) return;
      widget.onResult(null);
      setState(() => _shown = false);
    });
  }

  @override
  Widget build(BuildContext context) => BloomNativeView(
    child: BloomNativeAlert(
      title: widget.title,
      message: widget.message,
      isPresented: _shown,
      onDismiss: _onDismiss,
      actions: widget.children(_press),
      child: BloomNativeSpacer().colorScheme(
        Theme.of(context).brightness == Brightness.dark
            ? BloomNativeColorScheme.dark
            : BloomNativeColorScheme.light,
      ),
    ),
  );
}
