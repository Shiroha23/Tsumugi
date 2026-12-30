import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../shared/appearance/appearance_preferences.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/cupertino_grouped_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/platform_style.dart';
import 'material_settings_page.dart';

const _settingKey = ValueKey('language-setting');

/// 「语言」设置（Android / iOS，architecture §4.9）。Windows 直接放在设置根页，见 [FluentLanguageRow]。
class LanguagePage extends ConsumerWidget {
  const LanguagePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(
      appearanceSettingsProvider.select((prefs) => prefs.language),
    );
    final settings = ref.read(appearanceSettingsProvider.notifier);
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return MaterialSettingsPage(
        title: context.l10n.language,
        children: [
          AppSettingsGroup(
            key: _settingKey,
            children: [
              for (final language in AppLanguage.values)
                Semantics(
                  selected: current == language,
                  child: AppListTile(
                    title: Text(language.label(context.l10n)),
                    trailing: current == language
                        ? Icon(
                            Icons.check,
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : null,
                    onTap: () => settings.setLanguage(language),
                  ),
                ),
            ],
          ),
        ],
      );
    }
    return CupertinoGroupedPage(
      title: context.l10n.language,
      children: [
        CupertinoGroup(
          key: _settingKey,
          children: [
            for (final language in AppLanguage.values)
              CupertinoGroupRow(
                title: Text(language.label(context.l10n)),
                checked: current == language,
                onTap: () => settings.setLanguage(language),
              ),
          ],
        ),
      ],
    );
  }
}

/// Windows 设置根页的「语言」卡片行（docs/design/windows.md §5.7）。
class FluentLanguageRow extends ConsumerWidget {
  const FluentLanguageRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(
      appearanceSettingsProvider.select((prefs) => prefs.language),
    );
    return FluentCardRow(
      key: _settingKey,
      leading: const SizedBox(
        width: 20,
        child: Icon(f.WindowsIcons.locale_language, size: 16),
      ),
      title: Text(context.l10n.language),
      subtitle: Text(context.l10n.languageHint),
      trailing: SizedBox(
        width: 160,
        child: f.ComboBox<AppLanguage>(
          isExpanded: true,
          value: current,
          items: [
            for (final language in AppLanguage.values)
              f.ComboBoxItem(
                value: language,
                child: Text(language.label(context.l10n)),
              ),
          ],
          onChanged: (language) {
            if (language != null) {
              ref
                  .read(appearanceSettingsProvider.notifier)
                  .setLanguage(language);
            }
          },
        ),
      ),
    );
  }
}
