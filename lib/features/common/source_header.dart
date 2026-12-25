import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/registry/providers.dart';
import '../sources/cleared_sessions.dart';
import '../sources/labels.dart';
import '../sources/source_actions.dart';
import '../sources/source_monogram.dart';

class SourceTitle extends ConsumerWidget {
  const SourceTitle({super.key, required this.source, this.large = false});

  final InstalledSource? source;

  /// iPad 的大标题：只有源名，状态写在右侧。
  final bool large;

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
    final base = AppPlatformStyle.of(context) == AppPlatformStyle.material
        ? 64.0
        : kToolbarHeight;
    return base + extra.clamp(0, double.infinity) * 1.25;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = this.source;
    if (source == null) return const Text('源主页');
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return Row(
        spacing: 12,
        children: [
          FluentSourceIcon(source.name),
          Expanded(
            child: Text(
              source.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      // 宽屏为 40 的图标与 22 的源名，不写类型（画板 A4-4）。
      final expanded = WindowClass.of(context) == WindowClass.expanded;
      return Row(
        spacing: expanded ? 12 : 4,
        children: [
          SourceMonogram(name: source.name, size: expanded ? 40 : 32),
          Expanded(
            child: expanded
                ? Text(
                    source.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : AppPageTitle(source.name, source.type.label),
          ),
        ],
      );
    }
    final cleared = ref.watch(clearedSessionsProvider).contains(source.id);
    if (large) {
      if (!cleared) return Text(source.name);
      return Row(
        spacing: 12,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(child: Text(source.name)),
          Semantics(
            liveRegion: true,
            child: Text(
              ClearedSessions.label,
              style: AppTypography.of(context).supporting,
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        AppIcon(source.type.icon),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              Semantics(
                liveRegion: cleared,
                child: Text(
                  cleared ? ClearedSessions.label : source.type.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class SourceMenu extends ConsumerWidget {
  const SourceMenu({
    super.key,
    required this.source,
    this.onRefresh,
    this.onExitSearch,
  });

  final InstalledSource source;

  final VoidCallback? onRefresh;
  final VoidCallback? onExitSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      AppMenuButton<VoidCallback>(
        tooltip: '源菜单',
        onSelected: (action) => action(),
        items: _items(context, ref),
      );

  /// 标题栏里的源菜单。
  AppPageAction pageAction(BuildContext context, WidgetRef ref) =>
      AppPageAction.custom(
        this,
        bar: AppBarItem(
          label: '源菜单',
          icon: Icons.more_horiz,
          menu: _items(context, ref),
        ),
      );

  List<AppMenuItem<VoidCallback>> _items(BuildContext context, WidgetRef ref) {
    final actions = SourceActions(context, ref);
    return [
      if (onRefresh case final refresh?)
        AppMenuItem(value: refresh, label: '刷新', icon: Icons.refresh),
      if (onExitSearch case final exit?)
        AppMenuItem(value: exit, label: '退出源内搜索', icon: Icons.close),
      AppMenuItem(value: () => actions.openLogin(source), label: '登录 / 打开网页'),
      if (SourceActions.hasSettings(source))
        AppMenuItem(value: () => actions.openSettings(source), label: '源设置'),
      AppMenuItem(
        value: () => actions.confirmClearSession(source),
        label: '清除 Cookie 与登录状态',
        isDestructive: true,
      ),
    ];
  }
}
