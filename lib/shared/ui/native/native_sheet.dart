import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/cupertino_tokens.dart';
import '../adaptive/adaptive.dart';
import 'native_ui.dart';

/// 需要填写或核对的弹窗。iPhone 上是系统的表单（docs/design/ios.md §13），[builder] 的
/// 内容应为 [NativeSheet]；其他平台同 [showAppDialog]。
///
/// 系统表单完全收回后才返回，所以可以接着打开下一个。
Future<T?> showAppForm<T>({
  required BuildContext context,
  bool barrierDismissible = true,
  bool sheet = false,
  required WidgetBuilder builder,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (!container.read(nativeShellProvider)) {
    return showAppDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      sheet: sheet,
      form: true,
      builder: builder,
    );
  }
  final route = _NativeSheetRoute<T>(builder);
  final result = await Navigator.of(context, rootNavigator: true).push(route);
  await route.completed;
  return result;
}

/// 有系统表单打开着。从表单里弹出的警告框不能再用 SwiftUI 的：宿主在表单下面，弹不出来。
bool get nativeSheetOpen => _openSheets > 0;
int _openSheets = 0;

/// 只是系统表单的宿主，自己什么都不画。关闭后多留一会儿，等系统收回表单。
class _NativeSheetRoute<T> extends PopupRoute<T> {
  _NativeSheetRoute(this.builder);

  final WidgetBuilder builder;

  @override
  void install() {
    super.install();
    _openSheets++;
  }

  @override
  void dispose() {
    _openSheets--;
    super.dispose();
  }

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => Duration.zero;

  /// 比系统收回表单的动画略长。
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 600);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> _,
    Animation<double> _,
  ) => builder(context);
}

/// 系统表单：标题、左侧「取消」、右侧主操作，内容为分组列表。放在 [showAppForm] 里用。
///
/// 上面打开了应用的其他页面（如验证页）时先收起，回来后再打开。
class NativeSheet extends StatefulWidget {
  const NativeSheet({
    super.key,
    required this.title,
    this.cancelLabel,
    this.cancelEnabled = true,
    this.onCancel,
    this.dismissible = true,
    this.action,
    this.busy = false,
    this.children = const [],
    this.body,
  });

  final String title;

  /// 默认为「取消」。
  final String? cancelLabel;
  final bool cancelEnabled;

  /// 点「取消」或下滑关闭时执行，默认关闭并返回 null。
  final VoidCallback? onCancel;

  /// 可以下滑关闭。
  final bool dismissible;
  final ({String label, VoidCallback? onPressed})? action;

  /// 主操作的位置显示进度圈。
  final bool busy;
  final List<BloomNativeNode> children;

  /// 代替 [children] 的分组列表。
  final BloomNativeNode? body;

  @override
  State<NativeSheet> createState() => _NativeSheetState();
}

class _NativeSheetState extends State<NativeSheet> {
  Animation<double>? _animation;
  bool _shown = true;

  /// 由我们收起，系统随后报告的「已关闭」不算用户操作。
  bool _hiding = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = ModalRoute.of(context)?.animation;
    if (animation != _animation) {
      _animation?.removeStatusListener(_onStatus);
      _animation = animation?..addStatusListener(_onStatus);
    }
    _update(ModalRoute.isCurrentOf(context) ?? true);
  }

  @override
  void dispose() {
    _animation?.removeStatusListener(_onStatus);
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse && mounted) {
      setState(() => _update(false));
    }
  }

  void _update(bool shown) {
    if (_shown && !shown) _hiding = true;
    _shown = shown;
  }

  void _cancel() {
    if (widget.onCancel case final cancel?) {
      cancel();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _onDismiss() {
    if (_hiding) {
      _hiding = false;
    } else if (_shown) {
      // 已经被用户滑下去了。
      _shown = false;
      _cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).brightness == Brightness.dark
        ? BloomNativeColorScheme.dark
        : BloomNativeColorScheme.light;
    final action = widget.action;
    return IgnorePointer(
      child: BloomNativeView(
        child: BloomNativePresentation(
          isPresented: _shown,
          dismissible: widget.dismissible && widget.cancelEnabled,
          onDismiss: _onDismiss,
          content: BloomNativeNavigation(
            title: widget.title,
            largeTitle: false,
            leading: BloomNativeButton(
              label: widget.cancelLabel ?? context.l10n.cancel,
              style: BloomNativeButtonStyle.automatic,
              onPressed: widget.cancelEnabled ? _cancel : null,
            ),
            trailing: widget.busy
                ? BloomNativeProgress()
                : action == null
                ? null
                : BloomNativeButton(
                    label: action.label,
                    style: BloomNativeButtonStyle.borderedProminent,
                    onPressed: action.onPressed,
                  ),
            child: widget.body ?? BloomNativeList(children: widget.children),
          ).colorScheme(scheme),
          child: BloomNativeSpacer(),
        ),
      ),
    );
  }
}

/// 一行说明文字，前面带图标：[error] 为红色，否则为橙色。
BloomNativeNode nativeNotice(
  BuildContext context,
  String text, {
  required bool error,
}) => BloomNativeRow(
  key: text,
  children: [
    BloomNativeSymbol(
      error ? 'exclamationmark.circle.fill' : 'exclamationmark.triangle.fill',
      size: 17,
      color: (error ? AppleColors.red : AppleColors.orange).resolveFrom(
        context,
      ),
    ),
    BloomNativeText(text),
  ],
);

/// 名称在左、值在右的一行。
BloomNativeNode nativeInfoRow(String label, String value) =>
    BloomNativeLabeledContent(
      key: label,
      title: label,
      child: BloomNativeText(value, secondary: true),
    );

/// 从 [options] 里选一项；选项很多时用滚轮，菜单放不下。
BloomNativeNode nativeOptionRow({
  required String label,
  required List<String> options,
  required int selected,
  required ValueChanged<int>? onSelected,
}) {
  final wheel = options.length > 12;
  final picker = BloomNativePicker(
    key: 'picker-$label',
    label: label,
    options: options,
    style: wheel ? BloomNativePickerStyle.wheel : BloomNativePickerStyle.menu,
    selectedIndex: selected.clamp(0, options.length - 1),
    onSelected: onSelected,
  );
  return wheel
      ? BloomNativeColumn(
          key: label,
          spacing: 0,
          children: [BloomNativeText(label), picker.frame(height: 120)],
        )
      : picker;
}
