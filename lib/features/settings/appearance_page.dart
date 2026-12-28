import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/appearance/appearance_preferences.dart';
import '../../shared/appearance/system_accent.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/cupertino_grouped_page.dart';
import 'fluent_settings_page.dart';
import 'material_settings_page.dart';
import '../../l10n/l10n.dart';

/// 「外观」设置：主题模式与强调色（architecture §4.8）。
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appearanceSettingsProvider);
    final settings = ref.read(appearanceSettingsProvider.notifier);
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return FluentSettingsPage(
        section: context.l10n.appearance,
        children: [
          FluentCardRow(
            key: const ValueKey('appearance-theme-mode'),
            leading: const SizedBox(
              width: 20,
              child: Icon(f.WindowsIcons.color, size: 16),
            ),
            title: Text(context.l10n.theme),
            subtitle: Text(context.l10n.themeHint),
            trailing: SizedBox(
              width: 160,
              child: f.ComboBox<ThemeMode>(
                isExpanded: true,
                value: prefs.themeMode,
                items: [
                  f.ComboBoxItem(
                    value: ThemeMode.system,
                    child: Text(context.l10n.useSystemSetting),
                  ),
                  f.ComboBoxItem(
                    value: ThemeMode.light,
                    child: Text(context.l10n.lightTheme),
                  ),
                  f.ComboBoxItem(
                    value: ThemeMode.dark,
                    child: Text(context.l10n.darkTheme),
                  ),
                ],
                onChanged: (mode) {
                  if (mode != null) settings.setThemeMode(mode);
                },
              ),
            ),
          ),
          FluentCardRow(
            key: const ValueKey('appearance-language'),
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
                value: prefs.language,
                items: [
                  for (final language in AppLanguage.values)
                    f.ComboBoxItem(
                      value: language,
                      child: Text(language.label(context.l10n)),
                    ),
                ],
                onChanged: (language) {
                  if (language != null) settings.setLanguage(language);
                },
              ),
            ),
          ),
        ],
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      final systemAccent = supportsSystemAccent(Theme.of(context).platform)
          ? ref.watch(systemAccentProvider).asData?.value
          : null;
      return _MaterialAppearance(
        prefs: prefs,
        settings: settings,
        wallpaperAvailable: systemAccent != null,
      );
    }
    // iOS 固定用系统蓝，没有强调色选项（ios.md §5.12）。
    return CupertinoGroupedPage(
      title: context.l10n.appearance,
      children: [
        CupertinoGroup(
          key: const ValueKey('appearance-theme-mode'),
          title: context.l10n.theme,
          footer: context.l10n.themeAutomaticNote,
          children: [
            for (final (mode, label) in [
              (ThemeMode.system, context.l10n.automatic),
              (ThemeMode.light, context.l10n.lightTheme),
              (ThemeMode.dark, context.l10n.darkTheme),
            ])
              CupertinoGroupRow(
                title: Text(label),
                checked: prefs.themeMode == mode,
                onTap: () => settings.setThemeMode(mode),
              ),
          ],
        ),
        CupertinoGroup(
          key: const ValueKey('appearance-language'),
          title: context.l10n.language,
          children: [
            for (final language in AppLanguage.values)
              CupertinoGroupRow(
                title: Text(language.label(context.l10n)),
                checked: prefs.language == language,
                onTap: () => settings.setLanguage(language),
              ),
          ],
        ),
      ],
    );
  }
}

/// 安卓外观页（android.md §5.8、画板 A1-15）：主题按钮组，下面是壁纸颜色开关与预设色块。
class _MaterialAppearance extends StatelessWidget {
  const _MaterialAppearance({
    required this.prefs,
    required this.settings,
    required this.wallpaperAvailable,
  });

  final AppearancePreferences prefs;
  final AppearanceSettings settings;

  /// 系统是否提供了壁纸颜色。
  final bool wallpaperAvailable;

  @override
  Widget build(BuildContext context) {
    final usingWallpaper = prefs.followSystemAccent && wallpaperAvailable;
    return MaterialSettingsPage(
      title: context.l10n.appearance,
      children: [
        // 按钮组外观 40、占位 48，上下间距各减 4。
        AppGroupTitle(
          context.l10n.theme,
          padding: EdgeInsets.fromLTRB(4, 0, 4, 4),
        ),
        AppSegmented<ThemeMode>(
          key: const ValueKey('appearance-theme-mode'),
          expand: true,
          segments: [
            AppSegment(
              value: ThemeMode.light,
              label: Text(context.l10n.lightTheme),
            ),
            AppSegment(
              value: ThemeMode.dark,
              label: Text(context.l10n.darkTheme),
            ),
            AppSegment(
              value: ThemeMode.system,
              label: Text(context.l10n.followSystem),
            ),
          ],
          selected: prefs.themeMode,
          onChanged: settings.setThemeMode,
        ),
        AppGroupTitle(
          context.l10n.colors,
          padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
        ),
        AppSettingsGroup(
          children: [
            AppSwitchTile(
              key: const ValueKey('appearance-follow-system-accent'),
              title: Text(context.l10n.useWallpaperColors),
              subtitle: Text(
                wallpaperAvailable
                    ? context.l10n.wallpaperColorsHint
                    : context.l10n.wallpaperColorsUnavailable,
              ),
              value: prefs.followSystemAccent,
              onChanged: settings.setFollowSystemAccent,
            ),
            AppListTile(
              key: const ValueKey('appearance-accent-card'),
              enabled: !usingWallpaper,
              padding: const EdgeInsets.all(16),
              title: Text(context.l10n.presetColors),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Opacity(
                  opacity: usingWallpaper ? 0.38 : 1,
                  child: Wrap(
                    // 色块 44，触控区 48，间距相应减 4。
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final accent in AccentColor.values)
                        _MaterialSwatch(
                          accent: accent,
                          selected: !usingWallpaper && prefs.accent == accent,
                          onTap: usingWallpaper
                              ? null
                              : () => settings.setAccent(accent),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        AppGroupTitle(
          context.l10n.language,
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        ),
        AppSettingsGroup(
          key: const ValueKey('appearance-language'),
          children: [
            for (final language in AppLanguage.values)
              Semantics(
                selected: prefs.language == language,
                child: AppListTile(
                  title: Text(language.label(context.l10n)),
                  trailing: prefs.language == language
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
}

/// 44×44、圆角 14 的色块，颜色为该预设生成的 primary；选中时加对勾。
class _MaterialSwatch extends StatelessWidget {
  const _MaterialSwatch({
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final AccentColor accent;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final swatch = ColorScheme.fromSeed(
      seedColor: accent.light,
      brightness: Theme.of(context).brightness,
    );
    return AppTooltip(
      message: accent.label(context.l10n),
      child: AppSwatchButton(
        key: ValueKey('appearance-accent-${accent.name}'),
        label: accent.label(context.l10n),
        color: swatch.primary,
        foreground: swatch.onPrimary,
        selected: selected,
        onTap: onTap,
      ),
    );
  }
}
