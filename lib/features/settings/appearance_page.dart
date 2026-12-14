import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/appearance/appearance_preferences.dart';
import '../../shared/appearance/system_accent.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/platform_style.dart';

/// 「外观」设置：主题模式与强调色（architecture §4.8）。
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final prefs = ref.watch(appearanceSettingsProvider);
    final settings = ref.read(appearanceSettingsProvider.notifier);
    final systemAccent = supportsSystemAccent(Theme.of(context).platform)
        ? ref.watch(systemAccentProvider).asData?.value
        : null;
    final usingSystemAccent = prefs.followSystemAccent && systemAccent != null;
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
                  if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent)
                    AppCard(
                      key: const ValueKey('appearance-theme-mode'),
                      margin: EdgeInsets.zero,
                      child: f.ListTile(
                        leading: const Icon(f.FluentIcons.color),
                        title: const Text('主题'),
                        subtitle: const Text('选择模式'),
                        trailing: f.ComboBox<ThemeMode>(
                          value: prefs.themeMode,
                          items: const [
                            f.ComboBoxItem(
                              value: ThemeMode.system,
                              child: Text('跟随系统'),
                            ),
                            f.ComboBoxItem(
                              value: ThemeMode.light,
                              child: Text('浅色'),
                            ),
                            f.ComboBoxItem(
                              value: ThemeMode.dark,
                              child: Text('深色'),
                            ),
                          ],
                          onChanged: (mode) {
                            if (mode != null) settings.setThemeMode(mode);
                          },
                        ),
                      ),
                    )
                  else ...[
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
                          if (material || systemAccent != null) ...[
                            AppSwitchTile(
                              key: const ValueKey(
                                'appearance-follow-system-accent',
                              ),
                              title: Text(material ? '使用壁纸颜色' : '跟随系统颜色'),
                              subtitle: material
                                  ? (systemAccent == null
                                        ? const Text('系统未提供壁纸颜色，使用预设颜色')
                                        : null)
                                  : const Text('使用系统的强调色（Android 为壁纸色）'),
                              value: prefs.followSystemAccent,
                              onChanged: settings.setFollowSystemAccent,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                            ),
                            if (!material || !prefs.followSystemAccent)
                              AppDivider(height: 1, color: colors.divider),
                          ],
                          if (!material || !prefs.followSystemAccent)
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
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final colors = material
        ? AppColors.of(context)
        : AppColors.resolve(Theme.of(context).brightness, accent);
    final swatch = material
        ? ColorScheme.fromSeed(
            seedColor: accent.light,
            brightness: Theme.of(context).brightness,
          )
        : null;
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
                  color: swatch?.primary ?? colors.accent,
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
                    ? Icon(
                        material ? Icons.check_rounded : Icons.check,
                        size: 16,
                        color: swatch?.onPrimary ?? colors.onAccent,
                      )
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
