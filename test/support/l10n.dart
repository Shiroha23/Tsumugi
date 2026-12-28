import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/l10n/app_text_l10n.dart';
import 'package:tsumugi/l10n/generated/app_localizations.dart';
import 'package:tsumugi/l10n/l10n.dart';

/// 简体中文的文字；大多数测试用它核对界面与错误说明。
final zh = lookupAppLocalizations(localeZhHans);

AppLocalizations zhL10n() => zh;

/// `AppText` 或外部文字在简体中文里的样子。
String zhText(Object value) => zh.message(value);

/// `AppText`（或外部给出的文字）在简体中文里满足 [matcher]。
Matcher saysZh(Object? matcher) => _SaysZh(wrapMatcher(matcher));

class _SaysZh extends CustomMatcher {
  _SaysZh(Matcher matcher) : super('简体中文的文字', '文字', matcher);

  @override
  Object? featureValueOf(dynamic actual) =>
      actual == null ? null : zh.message(actual as Object);
}
