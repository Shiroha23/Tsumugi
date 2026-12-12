import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/ios_page.dart';
import '../../shared/appearance/appearance_preferences.dart';
import '../../shared/appearance/system_accent.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';

/// 「外观」设置：主题模式与强调色（architecture §4.8）。
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appearanceSettingsProvider);
    final settings = ref.read(appearanceSettingsProvider.notifier);
    final systemAccent = supportsSystemAccent(Theme.of(context).platform)
        ? ref.watch(systemAccentProvider).asData?.value
        : null;
    final usingSystemAccent = prefs.followSystemAccent && systemAccent != null;
    final colors = AppColors.of(context);
    final type = AppTypography.of(context);
    return AppListPage(
      title: const Text('外观'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _GroupLabel('主题', style: type.caption),
                  AppSegmented<ThemeMode>(
                    key: const ValueKey('appearance-theme-mode'),
                    segments: const [
                      AppSegment(value: ThemeMode.system, label: Text('跟随系统')),
                      AppSegment(value: ThemeMode.light, label: Text('浅色')),
                      AppSegment(value: ThemeMode.dark, label: Text('深色')),
                    ],
                    selected: prefs.themeMode,
                    onChanged: (s) => settings.setThemeMode(s),
                  ),
                  const SizedBox(height: 20),
                  _GroupLabel('强调色', style: type.caption),
                  if (systemAccent != null)
                    AppSwitchTile(
                      key: const ValueKey('appearance-follow-system-accent'),
                      title: const Text('跟随系统颜色'),
                      subtitle: const Text('使用系统的强调色（Android 为壁纸色）'),
                      value: prefs.followSystemAccent,
                      onChanged: settings.setFollowSystemAccent,
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: isIosInterface(context)
                          ? iosGroupSurface(context)
                          : colors.card,
                      borderRadius: BorderRadius.circular(
                        isIosInterface(context) ? 10 : 12,
                      ),
                    ),
                    child: Padding(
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
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      usingSystemAccent
                          ? '正在使用系统强调色。'
                          : '强调色用于进度条、链接、主按钮和开关的开启状态。',
                      style: type.caption,
                    ),
                  ),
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
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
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
                    ? AppIcon(Icons.check, size: 16, color: colors.onAccent)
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
