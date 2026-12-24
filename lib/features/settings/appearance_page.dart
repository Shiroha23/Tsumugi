import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/appearance/appearance_preferences.dart';
import '../../shared/appearance/system_accent.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/ui/fluent_layout.dart';
import 'fluent_settings_page.dart';
import 'material_settings_page.dart';

/// 「外观」设置：主题模式与强调色（architecture §4.8）。
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final prefs = ref.watch(appearanceSettingsProvider);
    final settings = ref.read(appearanceSettingsProvider.notifier);
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return FluentSettingsPage(
        section: '外观',
        children: [
          FluentCardRow(
            key: const ValueKey('appearance-theme-mode'),
            leading: const SizedBox(
              width: 20,
              child: Icon(f.WindowsIcons.color, size: 16),
            ),
            title: const Text('主题'),
            subtitle: const Text('更改应用的浅色或深色外观'),
            trailing: SizedBox(
              width: 160,
              child: f.ComboBox<ThemeMode>(
                isExpanded: true,
                value: prefs.themeMode,
                items: const [
                  f.ComboBoxItem(
                    value: ThemeMode.system,
                    child: Text('使用系统设置'),
                  ),
                  f.ComboBoxItem(value: ThemeMode.light, child: Text('浅色')),
                  f.ComboBoxItem(value: ThemeMode.dark, child: Text('深色')),
                ],
                onChanged: (mode) {
                  if (mode != null) settings.setThemeMode(mode);
                },
              ),
            ),
          ),
        ],
      );
    }
    final systemAccent = supportsSystemAccent(Theme.of(context).platform)
        ? ref.watch(systemAccentProvider).asData?.value
        : null;
    final usingSystemAccent = prefs.followSystemAccent && systemAccent != null;
    if (material) {
      return _MaterialAppearance(
        prefs: prefs,
        settings: settings,
        wallpaperAvailable: systemAccent != null,
      );
    }
    final colors = AppColors.of(context);
    final type = AppTypography.of(context);
    final pageInset = MediaQuery.sizeOf(context).width < 600 ? 16.0 : 24.0;
    return AppPage(
      title: '外观',
      body: ListView(
        padding: EdgeInsets.fromLTRB(pageInset, 8, pageInset, 24),
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...[
                    _GroupLabel('主题', style: type.caption),
                    AppSegmented<ThemeMode>(
                      key: const ValueKey('appearance-theme-mode'),
                      segments: const [
                        AppSegment(
                          value: ThemeMode.system,
                          label: Text('跟随系统'),
                        ),
                        AppSegment(value: ThemeMode.light, label: Text('浅色')),
                        AppSegment(value: ThemeMode.dark, label: Text('深色')),
                      ],
                      selected: prefs.themeMode,
                      onChanged: (s) => settings.setThemeMode(s),
                    ),
                  ],
                  if (AppPlatformStyle.of(context) !=
                      AppPlatformStyle.fluent) ...[
                    const SizedBox(height: 20),
                    _GroupLabel('强调色', style: type.caption),
                    DecoratedBox(
                      key: const ValueKey('appearance-accent-card'),
                      decoration: BoxDecoration(
                        color: colors.card,
                        borderRadius: BorderRadius.circular(
                          AppTokens.cardRadius(context),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 「跟随系统颜色」与色块同在一张卡片里，行间分隔线（§4.8 设置页分组）。
                          if (systemAccent != null) ...[
                            AppSwitchTile(
                              key: const ValueKey(
                                'appearance-follow-system-accent',
                              ),
                              title: const Text('跟随系统颜色'),
                              subtitle: const Text('使用系统的强调色（Android 为壁纸色）'),
                              value: prefs.followSystemAccent,
                              onChanged: settings.setFollowSystemAccent,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                            ),
                            AppDivider(height: 1, color: colors.divider),
                          ],
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Opacity(
                              opacity: usingSystemAccent ? 0.4 : 1,
                              child: Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: [
                                  for (final accent in AccentColor.values)
                                    _AccentSwatch(
                                      accent: accent,
                                      selected: prefs.accent == accent,
                                      onTap: usingSystemAccent
                                          ? null
                                          : () => settings.setAccent(accent),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      usingSystemAccent
                          ? '正在使用系统强调色。'
                          : '强调色用于进度条、链接、主按钮和开关的开启状态。',
                      style: type.caption,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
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
      title: '外观',
      children: [
        // 按钮组外观 40、占位 48，上下间距各减 4。
        const AppGroupTitle('主题', padding: EdgeInsets.fromLTRB(4, 0, 4, 4)),
        AppSegmented<ThemeMode>(
          key: const ValueKey('appearance-theme-mode'),
          expand: true,
          segments: const [
            AppSegment(value: ThemeMode.light, label: Text('浅色')),
            AppSegment(value: ThemeMode.dark, label: Text('深色')),
            AppSegment(value: ThemeMode.system, label: Text('跟随系统')),
          ],
          selected: prefs.themeMode,
          onChanged: settings.setThemeMode,
        ),
        const AppGroupTitle('颜色', padding: EdgeInsets.fromLTRB(4, 20, 4, 8)),
        AppSettingsGroup(
          children: [
            AppSwitchTile(
              key: const ValueKey('appearance-follow-system-accent'),
              title: const Text('使用壁纸颜色'),
              subtitle: Text(
                wallpaperAvailable ? '按壁纸自动生成配色' : '系统未提供壁纸颜色，使用预设颜色',
              ),
              value: prefs.followSystemAccent,
              onChanged: settings.setFollowSystemAccent,
            ),
            AppListTile(
              key: const ValueKey('appearance-accent-card'),
              enabled: !usingWallpaper,
              padding: const EdgeInsets.all(16),
              title: const Text('预设颜色'),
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
      message: accent.label,
      child: AppSwatchButton(
        key: ValueKey('appearance-accent-${accent.name}'),
        label: accent.label,
        color: swatch.primary,
        foreground: swatch.onPrimary,
        selected: selected,
        onTap: onTap,
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(text, style: style),
  );
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final AccentColor accent;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.resolve(Theme.of(context).brightness, accent);
    return Semantics(
      label: accent.label,
      selected: selected,
      button: true,
      enabled: onTap != null,
      child: InkWell(
        key: ValueKey('appearance-accent-${accent.name}'),
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: colors.accent,
                  shape: BoxShape.circle,
                  border: selected
                      ? Border.all(
                          color: colors.text,
                          width: 2,
                          strokeAlign: BorderSide.strokeAlignOutside,
                        )
                      : null,
                ),
                child: selected
                    ? Icon(Icons.check, size: 16, color: colors.onAccent)
                    : null,
              ),
              ExcludeSemantics(
                child: Text(
                  accent.label,
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.text,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
