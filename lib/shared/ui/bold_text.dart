import 'package:material_ui/material_ui.dart';

import '../theme/cupertino_tokens.dart';

/// 系统「粗体文字」在 iOS 上的处理（docs/design/ios.md §1.3）。
///
/// 字体名为 [appleSystemFont] 时，iOS 会按原来的字重自己加粗。[Text] 见到
/// [MediaQueryData.boldText] 还会再强制成 700：英文与数字粗两遍，标题与正文也分不开。
/// 所以在应用根部把它关掉，只留下 [of] 供图标与指定了字体的文字判断。
class SystemBoldText extends StatelessWidget {
  const SystemBoldText({super.key, required this.child});

  final Widget child;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SystemBoldScope>()?.enabled ??
      false;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return _SystemBoldScope(
      enabled: media.boldText,
      child: MediaQuery(data: media.copyWith(boldText: false), child: child),
    );
  }
}

class _SystemBoldScope extends InheritedWidget {
  const _SystemBoldScope({required this.enabled, required super.child});

  final bool enabled;

  @override
  bool updateShouldNotify(_SystemBoldScope oldWidget) =>
      enabled != oldWidget.enabled;
}

/// 控件库写死了别的字体名、iOS 不会加粗中文的地方，仍由 [Text] 加粗。
class ForcedBoldText extends StatelessWidget {
  const ForcedBoldText({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SystemBoldText.of(context)
      ? MediaQuery(
          data: MediaQuery.of(context).copyWith(boldText: true),
          child: child,
        )
      : child;
}

/// [style] 在当前「粗体文字」设置下由 [Text] 画出的样式，供量字使用。
TextStyle boldAwareStyle(BuildContext context, TextStyle style) =>
    MediaQuery.boldTextOf(context)
    ? style.copyWith(fontWeight: FontWeight.bold)
    : style;
