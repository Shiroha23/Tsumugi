import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/bold_text.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/registry/providers.dart';
import '../sources/cleared_sessions.dart';
import '../sources/labels.dart';
import '../sources/source_actions.dart';
import '../sources/source_monogram.dart';
import '../../l10n/l10n.dart';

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
    if (source == null) return Text(context.l10n.sourceHome);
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
                : AppPageTitle(source.name, source.type.label(context.l10n)),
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
              context.l10n.cookiesCleared,
              style: AppTypography.of(context).supporting.copyWith(
                fontSize: 15,
                height: 20 / 15,
                fontWeight: systemWeight(context, FontWeight.w500),
              ),
            ),
          ),
        ],
      );
    }
    // iPhone：只有居中的源名；清除登录状态后，下面加一行小字（ios.md §3.2）。
    if (!cleared) {
      return Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          source.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, height: 20 / 15),
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            context.l10n.cookiesCleared,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.of(context).supporting.copyWith(
              fontSize: 12,
              height: 16 / 12,
              fontWeight: systemWeight(context, FontWeight.w500),
            ),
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
        tooltip: context.l10n.sourceMenu,
        onSelected: (action) => action(),
        items: _items(context, ref),
      );

  /// 标题栏里的源菜单。
  AppPageAction pageAction(BuildContext context, WidgetRef ref) =>
      AppPageAction.custom(
        this,
        bar: AppBarItem(
          label: context.l10n.sourceMenu,
          icon: Icons.more_horiz,
          menu: _items(context, ref),
        ),
      );

  List<AppMenuItem<VoidCallback>> _items(BuildContext context, WidgetRef ref) {
    final actions = SourceActions(context, ref);
    // iOS 上同一组的条目要么都有图标，要么都没有（HIG「Menus」）。
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    return [
      if (onRefresh case final refresh?)
        AppMenuItem(
          // 菜单关闭后的下一帧页面才重新算作可见，在那之前的刷新会被忽略。
          value: () async {
            await WidgetsBinding.instance.endOfFrame;
            if (context.mounted) refresh();
          },
          label: context.l10n.refresh,
          icon: Icons.refresh,
        ),
      if (onExitSearch case final exit?)
        AppMenuItem(
          value: exit,
          label: context.l10n.exitSourceSearch,
          icon: Icons.close,
        ),
      AppMenuItem(
        value: () => actions.openLogin(source),
        label: context.l10n.loginOrOpenWeb,
        icon: cupertino ? Icons.login : null,
      ),
      if (SourceActions.hasSettings(source))
        AppMenuItem(
          value: () => actions.openSettings(source),
          label: context.l10n.sourceSettings,
          icon: cupertino ? Icons.settings_outlined : null,
        ),
      AppMenuItem(
        value: () => actions.confirmClearSession(source),
        label: context.l10n.clearCookiesAndLogin,
        icon: cupertino ? Icons.cookie_outlined : null,
        isDestructive: true,
      ),
    ];
  }
}
