import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';
import '../../sources/registry/providers.dart';
import '../sources/labels.dart';
import '../sources/source_actions.dart';

class SourceTitle extends StatelessWidget {
  const SourceTitle({super.key, required this.source});

  final InstalledSource? source;

  static double toolbarHeightOf(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final theme = Theme.of(context);
    final titleSize =
        theme.appBarTheme.titleTextStyle?.fontSize ??
        theme.textTheme.titleLarge?.fontSize ??
        20;
    final typeSize = theme.textTheme.labelMedium?.fontSize ?? 12;
    final extra =
        scaler.scale(titleSize) - titleSize + scaler.scale(typeSize) - typeSize;
    return kToolbarHeight + extra.clamp(0, double.infinity) * 1.25;
  }

  @override
  Widget build(BuildContext context) {
    final source = this.source;
    if (source == null) return const Text('源主页');
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    return Row(
      children: [
        AppIcon(source.type.icon),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            mainAxisSize: fluent ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                source.type.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: fluent
                    ? f.FluentTheme.of(context).typography.caption
                    : Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class SourceMenu extends ConsumerWidget {
  const SourceMenu({super.key, required this.source});

  final InstalledSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = SourceActions(context, ref);
    return AppMenuButton<VoidCallback>(
      tooltip: '源菜单',
      onSelected: (action) => action(),
      items: [
        AppMenuItem(value: () => actions.openLogin(source), label: '登录 / 打开网页'),
        if (SourceActions.hasSettings(source))
          AppMenuItem(value: () => actions.openSettings(source), label: '源设置'),
        AppMenuItem(
          value: () => actions.confirmClearSession(source),
          label: '清除 Cookie 与登录状态',
          isDestructive: true,
        ),
      ],
    );
  }
}
