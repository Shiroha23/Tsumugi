import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../shared/appearance/appearance_preferences.dart';

/// 「外观」设置：主题模式与强调色（architecture §4.8）。
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appearanceSettingsProvider);
    final settings = ref.read(appearanceSettingsProvider.notifier);
    final colors = AppColors.of(context);
    final type = AppTypography.of(context);
    final pageInset = MediaQuery.sizeOf(context).width < 600 ? 16.0 : 24.0;
    return Scaffold(
      appBar: AppBar(title: const Text('外观')),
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
                  _GroupLabel('主题', style: type.caption),
                  SegmentedButton<ThemeMode>(
                    key: const ValueKey('appearance-theme-mode'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('跟随系统'),
                      ),
                      ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                      ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                    ],
                    selected: {prefs.themeMode},
                    onSelectionChanged: (s) => settings.setThemeMode(s.single),
                  ),
                  const SizedBox(height: 20),
                  _GroupLabel('强调色', style: type.caption),
                  DecoratedBox(
                    key: const ValueKey('appearance-accent-card'),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final accent in AccentColor.values)
                            _AccentSwatch(
                              accent: accent,
                              selected: prefs.accent == accent,
                              onTap: () => settings.setAccent(accent),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '强调色用于进度条、链接、主按钮和开关的开启状态。',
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
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final color = Theme.of(context).brightness == Brightness.dark
        ? accent.dark
        : accent.light;
    return Semantics(
      label: accent.label,
      selected: selected,
      button: true,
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
                  color: color,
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
