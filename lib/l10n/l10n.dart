import 'package:cupertino_ui/cupertino_ui.dart'
    show
        CupertinoLocalizations,
        CupertinoLocalizationZh,
        GlobalCupertinoLocalizations;
import 'package:fluent_ui/fluent_ui.dart' show FluentLocalizations;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations, WidgetsLocalizationZh;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart'
    show
        GlobalMaterialLocalizations,
        MaterialLocalizations,
        MaterialLocalizationZh;

import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart' show AppLocalizations;

const localeZhHans = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
const localeZhHant = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant');
const localeEn = Locale('en');

/// 应用支持的语言。iOS 按文字的 locale 挑选中文字体，所以中文必须写明简繁
/// （docs/design/ios.md §1.3）。
const appLocales = [localeZhHans, localeZhHant, localeEn];

final AppLocalizations _zhHans = lookupAppLocalizations(localeZhHans);

extension L10nContext on BuildContext {
  /// 当前语言的文字；没有挂代理时（单独渲染一个控件）为简体中文。
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ?? _zhHans;
}

/// 应用与各控件库的文字（architecture §4.9）。
const appLocalizations = <LocalizationsDelegate<Object>>[
  AppLocalizations.delegate,
  _LibraryLabels<MaterialLocalizations>(
    GlobalMaterialLocalizations.delegate,
    _materialZh,
  ),
  _LibraryLabels<CupertinoLocalizations>(
    GlobalCupertinoLocalizations.delegate,
    _cupertinoZh,
  ),
  _LibraryLabels<WidgetsLocalizations>(
    GlobalWidgetsLocalizations.delegate,
    _WidgetsZh.new,
  ),
  FluentLocalizations.delegate,
];

/// 控件库自带的文字：简体改几处用词；繁体用 `zh_Hant_TW`，不带地区的 `zh_Hant` 里夹有粤语。
class _LibraryLabels<T extends Object> extends LocalizationsDelegate<T> {
  const _LibraryLabels(this.base, this.simplified);

  final LocalizationsDelegate<T> base;
  final T Function() simplified;

  @override
  bool isSupported(Locale locale) => base.isSupported(locale);

  @override
  Future<T> load(Locale locale) {
    if (locale.languageCode != 'zh') return base.load(locale);
    if (locale.scriptCode == 'Hant') {
      return base.load(
        const Locale.fromSubtags(
          languageCode: 'zh',
          scriptCode: 'Hant',
          countryCode: 'TW',
        ),
      );
    }
    // 先由原代理载入日期格式数据。
    return base
        .load(const Locale('zh'))
        .then((_) => SynchronousFuture(simplified()));
  }

  @override
  bool shouldReload(_LibraryLabels<T> old) => false;
}

const _zh = 'zh';

MaterialLocalizations _materialZh() => _MaterialZh(
  fullYearFormat: DateFormat.y(_zh),
  compactDateFormat: DateFormat.yMd(_zh),
  shortDateFormat: DateFormat.yMMMd(_zh),
  mediumDateFormat: DateFormat.MMMEd(_zh),
  longDateFormat: DateFormat.yMMMMEEEEd(_zh),
  yearMonthFormat: DateFormat.yMMMM(_zh),
  shortMonthDayFormat: DateFormat.MMMd(_zh),
  decimalFormat: NumberFormat.decimalPattern(_zh),
  twoDigitZeroPaddedFormat: NumberFormat('00', _zh),
);

CupertinoLocalizations _cupertinoZh() => _CupertinoZh(
  fullYearFormat: DateFormat.y(_zh),
  dayFormat: DateFormat.d(_zh),
  weekdayFormat: DateFormat.E(_zh),
  mediumDateFormat: DateFormat.MMMEd(_zh),
  singleDigitHourFormat: DateFormat('HH', _zh),
  singleDigitMinuteFormat: DateFormat.m(_zh),
  doubleDigitMinuteFormat: DateFormat('mm', _zh),
  singleDigitSecondFormat: DateFormat.s(_zh),
  decimalFormat: NumberFormat.decimalPattern(_zh),
);

class _MaterialZh extends MaterialLocalizationZh {
  const _MaterialZh({
    required super.fullYearFormat,
    required super.compactDateFormat,
    required super.shortDateFormat,
    required super.mediumDateFormat,
    required super.longDateFormat,
    required super.yearMonthFormat,
    required super.shortMonthDayFormat,
    required super.decimalFormat,
    required super.twoDigitZeroPaddedFormat,
  });

  @override
  String get modalBarrierDismissLabel => _zhHans.dismissLayer;

  @override
  String get popupMenuLabel => _zhHans.actionMenu;
}

class _CupertinoZh extends CupertinoLocalizationZh {
  const _CupertinoZh({
    required super.fullYearFormat,
    required super.dayFormat,
    required super.weekdayFormat,
    required super.mediumDateFormat,
    required super.singleDigitHourFormat,
    required super.singleDigitMinuteFormat,
    required super.doubleDigitMinuteFormat,
    required super.singleDigitSecondFormat,
    required super.decimalFormat,
  });

  @override
  String get modalBarrierDismissLabel => _zhHans.dismissLayer;

  /// 苹果的简体中文用「拷贝」。
  @override
  String get copyButtonLabel => _zhHans.copy;

  @override
  String get searchWebButtonLabel => _zhHans.searchWeb;
}

class _WidgetsZh extends WidgetsLocalizationZh {
  const _WidgetsZh();

  @override
  String get reorderItemToStart => _zhHans.reorderToStart;

  @override
  String get reorderItemToEnd => _zhHans.reorderToEnd;
}
