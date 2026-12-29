import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/generated/app_localizations.dart';
import '../../l10n/l10n.dart';
import 'appearance_preferences.dart';

/// 按选择与系统的首选语言列表确定界面语言（architecture §4.9）。
Locale resolveAppLocale(AppLanguage language, List<Locale> system) {
  if (language.locale case final chosen?) return chosen;
  for (final locale in system) {
    switch (locale.languageCode) {
      case 'zh':
        final traditional =
            locale.scriptCode == 'Hant' ||
            (locale.scriptCode == null &&
                const {'TW', 'HK', 'MO'}.contains(locale.countryCode));
        return traditional ? localeZhHant : localeZhHans;
      case 'en':
        return localeEn;
    }
  }
  return localeEn;
}

/// 系统的首选语言；系统设置改变时更新。
class SystemLocales extends Notifier<List<Locale>> with WidgetsBindingObserver {
  @override
  List<Locale> build() {
    final binding = WidgetsBinding.instance..addObserver(this);
    ref.onDispose(() => binding.removeObserver(this));
    return binding.platformDispatcher.locales;
  }

  @override
  void didChangeLocales(List<Locale>? locales) =>
      state = locales ?? PlatformDispatcher.instance.locales;
}

final systemLocalesProvider = NotifierProvider<SystemLocales, List<Locale>>(
  SystemLocales.new,
);

/// 界面当前的语言。
final appLocaleProvider = Provider<Locale>(
  (ref) => resolveAppLocale(
    ref.watch(appearanceSettingsProvider.select((p) => p.language)),
    ref.watch(systemLocalesProvider),
  ),
);

/// 没有 `BuildContext` 的代码（通知、锁屏控件、导出）用的文字。
final l10nProvider = Provider<AppLocalizations>(
  (ref) => lookupAppLocalizations(ref.watch(appLocaleProvider)),
);
