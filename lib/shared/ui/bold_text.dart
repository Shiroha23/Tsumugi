import 'package:material_ui/material_ui.dart';

import 'platform_style.dart';

/// 系统「粗体文字」下 iOS 标题的字重（docs/design/ios.md §1.3）。
///
/// [Text] 会把所有文字统一改成 700，原本就是半粗、粗体的标题看不出变化，也与正文分不开，
/// 所以 600 及以上改用 800。其他平台仍为 Flutter 的默认处理。
const _heavy = FontWeight.w800;

bool _cupertinoBold(BuildContext context) =>
    MediaQuery.boldTextOf(context) &&
    AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;

/// [style] 在当前「粗体文字」设置下实际画出的样式，供量字与 [TextSpan] 使用。
TextStyle boldAwareStyle(BuildContext context, TextStyle style) {
  if (!MediaQuery.boldTextOf(context)) return style;
  final strong = (style.fontWeight?.value ?? 400) >= FontWeight.w600.value;
  return style.copyWith(
    fontWeight: strong && _cupertinoBold(context) ? _heavy : FontWeight.bold,
  );
}

/// 标题文字，跟随系统的「粗体文字」；其余用法同 [Text]。
class HeadingText extends StatelessWidget {
  const HeadingText(
    this.data, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.textScaler,
    this.semanticsLabel,
  });

  final String data;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final TextScaler? textScaler;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => HeadingTextStyle(
    style: style,
    child: Text(
      data,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
      textScaler: textScaler,
      semanticsLabel: semanticsLabel,
    ),
  );
}

/// 给 [child] 里没有自带字重的文字设标题样式，跟随系统的「粗体文字」。
class HeadingTextStyle extends StatelessWidget {
  const HeadingTextStyle({
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    required this.child,
  });

  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bold = _cupertinoBold(context);
    final merged = DefaultTextStyle.of(context).style.merge(style);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(boldText: bold ? false : null),
      child: DefaultTextStyle.merge(
        style: bold ? boldAwareStyle(context, merged) : style,
        maxLines: maxLines,
        overflow: overflow,
        child: child,
      ),
    );
  }
}

/// 自绘图标在「粗体文字」下的字重：图标粗细与相邻文字一致（HIG「SF Symbols」）。
FontWeight? boldIconWeight(BuildContext context) =>
    _cupertinoBold(context) ? FontWeight.bold : null;
