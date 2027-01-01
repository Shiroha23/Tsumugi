import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/cupertino_tokens.dart';

final int? _iosVersion = Platform.isIOS
    ? int.tryParse(
        RegExp(r'\d+').firstMatch(Platform.operatingSystemVersion)?[0] ?? '',
      )
    : null;

/// 测试用：改写 [systemBoldsFonts]。
@visibleForTesting
bool? debugSystemBoldsFonts;

/// 「粗体文字」开启时，系统是否给 Flutter 绘制的文字加粗。
bool get systemBoldsFonts => debugSystemBoldsFonts ?? (_iosVersion ?? 0) < 27;

/// 开启「粗体文字」后代替 [weight] 的字重：加 200，与系统应用一致（docs/design/ios.md §1.3）。
FontWeight boldTextWeight(FontWeight weight) =>
    FontWeight(math.min(weight.value + 200, 900));

/// 在 iOS 上直接写字重的地方用它，才会跟随「粗体文字」；其他情况原样返回。
/// 主题与 `AppTypography` 的样式已经处理过，不要再套一次。
FontWeight? systemWeight(BuildContext context, FontWeight? weight) =>
    SystemBoldText.explicitOf(context)
    ? boldTextWeight(weight ?? FontWeight.w400)
    : weight;

/// 「我的」页的行标题：iOS 27 起开启「粗体文字」时，中文用 800，与系统「设置」
/// 首页一致；英文与数字不变（docs/design/ios.md §1.3）。
class SettingsRowTitle extends StatelessWidget {
  const SettingsRowTitle(this.text, {super.key});

  final String text;

  static final _chinese = RegExp(r'[\u3000-\u303f\u3400-\u9fff\uff00-\uffef]+');

  @override
  Widget build(BuildContext context) {
    if (!SystemBoldText.explicitOf(context)) return Text(text);
    final spans = <TextSpan>[];
    text.splitMapJoin(
      _chinese,
      onMatch: (match) {
        spans.add(
          TextSpan(
            text: match[0],
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        );
        return '';
      },
      onNonMatch: (other) {
        if (other.isNotEmpty) spans.add(TextSpan(text: other));
        return '';
      },
    );
    return Text.rich(TextSpan(children: spans));
  }
}

/// 系统「粗体文字」在 iOS 上的处理（docs/design/ios.md §1.3）。
///
/// [Text] 见到 [MediaQueryData.boldText] 会把所有文字强制成 700，标题与正文分不开，
/// 所以在应用根部把它关掉，另按系统版本处理：
/// - iOS 27 起系统不给 Flutter 绘制的文字加粗，由 [systemWeight] 换成更粗的字重；
/// - iOS 26 及更早，字体名为 [appleSystemFont] 时系统会自己加粗，字重保持原样。
class SystemBoldText extends StatelessWidget {
  const SystemBoldText({super.key, required this.child});

  final Widget child;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SystemBoldScope>()?.enabled ??
      false;

  /// 「粗体文字」开启，且系统不会给 Flutter 绘制的文字加粗。
  static bool explicitOf(BuildContext context) =>
      !systemBoldsFonts && of(context);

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
