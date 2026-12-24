import '../../shared/ui/platform_style.dart';

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/widgets/app_route_page.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../sources/repository/providers.dart';
import '../common/cover_action.dart';
import '../explore/explore_controller.dart';
import '../explore/explore_preferences.dart';
import '../search/search_entry.dart';
import '../source_home/source_home_routes.dart';
import 'import_source_dialog.dart';
import 'labels.dart';
import 'repository/repositories_page.dart';
import 'sources_routes.dart';

/// 源启动台（`/sources`，architecture §4.7）：可逛的已启用源以图块排列，最近打开的在前；
/// 只支持搜索的源折叠在末尾。点源进入源应用 / 源主页，右上「管理」进入源管理。
///
/// 列表、顺序与类型筛选的规则沿用原发现页（§5.1），偏好仍存于 `explore.json`。
class SourcesLauncherPage extends ConsumerWidget {
  const SourcesLauncherPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final launchable = ref.watch(exploreSourcesProvider);
    final searchOnly = ref.watch(searchOnlySourcesProvider);
    final preferences = ref.watch(exploreSettingsProvider);
    final updates = ref
        .watch(sourceRepositoryStatusProvider)
        .values
        .whereType<SourceUpdateAvailable>()
        .length;
    final loading =
        launchable.isLoading || searchOnly.isLoading || preferences.isLoading;

    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    Widget badge(Widget child, Offset offset) => Badge(
      isLabelVisible: updates > 0,
      label: Text('$updates'),
      offset: offset,
      child: child,
    );
    final manage = AppIconButton(
      label: updates > 0 ? '源管理，$updates 个可更新' : '源管理',
      icon: badge(const Icon(Icons.tune), const Offset(8, -8)),
      onPressed: () => context.push(SourcesRoutes.manage),
    );

    return AppPage(
      largeTitle: true,
      search: topLevelSearch(context, trailing: manage),
      onRefresh: () async {
        await Future.wait([
          ref.refresh(exploreSourcesProvider.future),
          ref.refresh(searchOnlySourcesProvider.future),
        ]);
      },
      title: '源',
      actions: [
        if (material)
          AppPageAction.custom(manage)
        else ...[
          AppPageAction.custom(
            badge(
              AppButton(
                variant: AppButtonVariant.text,
                onPressed: () => context.push(SourcesRoutes.manage),
                child: const Text('管理'),
              ),
              const Offset(-4, 4),
            ),
          ),
          AppPageAction.custom(const SizedBox(width: 8)),
        ],
      ],
      body: loading
          ? const _LauncherSkeleton()
          : _Body(
              launchable: launchable.value ?? const [],
              searchOnly: searchOnly.value ?? const [],
              preferences:
                  preferences.value ?? const ExplorePreferences.empty(),
            ),
    );
  }
}

/// iOS 的搜索入口随内容滚动；安卓固定在页面顶部，宽屏在侧栏。
bool _searchInPage(BuildContext context) =>
    AppPlatformStyle.of(context) != AppPlatformStyle.material &&
    WindowClass.of(context) != WindowClass.expanded;

class _Body extends ConsumerWidget {
  const _Body({
    required this.launchable,
    required this.searchOnly,
    required this.preferences,
  });

  final List<InstalledSource> launchable;
  final List<InstalledSource> searchOnly;
  final ExplorePreferences preferences;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searchInPage = _searchInPage(context);
    if (launchable.isEmpty && searchOnly.isEmpty) {
      if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: const [SliverFillRemaining(child: _EmptyLauncher())],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (searchInPage) const SearchEntry(),
          const Expanded(child: _EmptyLauncher()),
        ],
      );
    }

    final types = {
      for (final source in launchable) source.type,
      for (final source in searchOnly) source.type,
    };
    final selected = types.contains(preferences.type) ? preferences.type : null;
    bool matches(InstalledSource s) => selected == null || s.type == selected;
    final tiles = orderExploreSources([
      for (final source in launchable)
        if (matches(source)) source,
    ], preferences.recent);
    final plain = [
      for (final source in searchOnly)
        if (matches(source)) source,
    ];

    return CustomScrollView(
      slivers: [
        if (searchInPage) const SliverToBoxAdapter(child: SearchEntry()),
        if (types.length > 1)
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                spacing: 8,
                children: [
                  for (final type in [
                    null,
                    ...MediaType.values.where(types.contains),
                  ])
                    AppChoiceChip(
                      label: Text(type?.label ?? '全部'),
                      selected: type == selected,
                      onSelected: (checked) {
                        if (!checked) return;
                        ref
                            .read(exploreSettingsProvider.notifier)
                            .change((p) => p.withType(type));
                      },
                    ),
                ],
              ),
            ),
          ),
        if (tiles.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: EmptyState(
                icon: Icons.filter_list_off,
                message: selected == null
                    ? '没有提供分类或源应用的已启用源'
                    : '当前类型没有提供分类或源应用的源',
              ),
            ),
          )
        else
          _SourceGrid(
            count: tiles.length,
            builder: (context, i) => _SourceTile(source: tiles[i]),
          ),
        if (plain.isNotEmpty)
          SliverToBoxAdapter(child: _SearchOnlyGroup(sources: plain)),
        const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
      ],
    );
  }
}

class _LauncherSkeleton extends StatelessWidget {
  const _LauncherSkeleton();

  @override
  Widget build(BuildContext context) => CustomScrollView(
    slivers: [
      if (_searchInPage(context))
        const SliverToBoxAdapter(child: SearchEntry()),
      _SourceGrid(
        count: 18,
        builder: (context, _) => const Padding(
          padding: _SourceTile.padding,
          child: Column(
            children: [
              SkeletonBox(
                width: _SourceTile.iconSize,
                height: _SourceTile.iconSize,
                radius: 14,
              ),
              SizedBox(height: 6),
              SkeletonBox(width: 44, height: 8),
              SizedBox(height: 4),
              SkeletonBox(width: 32, height: 8),
            ],
          ),
        ),
      ),
    ],
  );
}

class _SourceGrid extends StatelessWidget {
  const _SourceGrid({required this.count, required this.builder});

  final int count;
  final IndexedWidgetBuilder builder;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
    sliver: SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 104,
        mainAxisExtent: _SourceTile.extent(context),
        crossAxisSpacing: 4,
        mainAxisSpacing: 8,
      ),
      itemCount: count,
      itemBuilder: builder,
    ),
  );
}

/// 源图块：首字占位图标（不加载清单中的 `icon`，会对源站发请求）、名称、类型与状态。
class _SourceTile extends ConsumerWidget {
  const _SourceTile({required this.source});

  static const iconSize = 56.0;
  static const padding = EdgeInsets.symmetric(horizontal: 4, vertical: 6);

  /// 图块高度：图标与边距固定，两行文字按当前文字缩放计算（系统放大字体时不溢出）。
  static double extent(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle? style) {
      final size = style?.fontSize ?? 14;
      return scaler.scale(size) * (style?.height ?? 1.4);
    }

    return 2 * 6 +
        iconSize +
        6 +
        line(theme.labelMedium) +
        line(theme.labelSmall) +
        4;
  }

  final InstalledSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final update =
        ref.watch(sourceRepositoryStatusProvider)[source.id]
            is SourceUpdateAvailable;
    return CoverAction(
      key: ValueKey('launcher-source-${source.id}'),
      label: source.name,
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.push(SourceHomeRoutes.path(source.id)),
      child: Padding(
        padding: padding,
        child: Column(
          children: [
            SourceMonogram(name: source.name, size: iconSize),
            const SizedBox(height: 6),
            Text(
              source.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelMedium,
            ),
            Text(
              update ? '${source.type.label} · 可更新' : source.type.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 源的首字占位图标（启动台与桌面侧栏共用）。
class SourceMonogram extends StatelessWidget {
  const SourceMonogram({super.key, required this.name, required this.size});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: material ? scheme.secondaryContainer : colors.selected,
        borderRadius: BorderRadius.circular(
          // 安卓画板：24 用圆角 8，32 用 10。
          material && size <= 32
              ? 4 + size * 3 / 16
              : math.min(14, size * 0.28),
        ),
      ),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: material && size <= 24 ? 12 : size * 0.42,
          fontWeight: FontWeight.w600,
          color: material ? scheme.onSecondaryContainer : colors.text,
          height: 1,
        ),
      ),
    );
  }
}

class _SearchOnlyGroup extends StatelessWidget {
  const _SearchOnlyGroup({required this.sources});

  final List<InstalledSource> sources;

  @override
  Widget build(BuildContext context) {
    return AppExpansionTile(
      key: const ValueKey('launcher-search-only'),
      title: Text('仅支持搜索（${sources.length}）'),
      subtitle: const Text('没有首页可逛，参与全局搜索'),
      shape: const Border(),
      children: [for (final source in sources) _searchOnlyRow(context, source)],
    );
  }

  Widget _searchOnlyRow(BuildContext context, InstalledSource source) {
    void open() => context.push(SourceHomeRoutes.path(source.id));
    void showActions([Offset? position]) => runAppContextAction(
      context: context,
      title: source.name,
      position: position,
      actions: [
        AppDialogAction(
          label: '打开',
          icon: Icons.open_in_new,
          onPressed: () => open,
        ),
      ],
    );
    return AppActionRegion(
      key: ValueKey('launcher-search-only-${source.id}'),
      onContextMenu: showActions,
      child: AppListTile(
        leading: SourceMonogram(name: source.name, size: 36),
        title: Text(source.name),
        subtitle: Text(source.type.label),
        onTap: open,
        onLongPress: showActions,
      ),
    );
  }
}

class _EmptyLauncher extends StatelessWidget {
  const _EmptyLauncher();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const EmptyState(
            icon: Icons.extension_outlined,
            message: '还没有启用的源\n导入一个源，或从规则仓库安装',
          ),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              AppButton(
                onPressed: () => showImportSourceDialog(context),
                icon: const Icon(Icons.add),
                child: const Text('导入源'),
              ),
              AppButton(
                variant: AppButtonVariant.secondary,
                onPressed: () => Navigator.of(context).push(
                  AppPageRoute<void>.imperative(
                    builder: (_) => const RepositoriesPage(),
                  ),
                ),
                icon: const Icon(Icons.inventory_2_outlined),
                child: const Text('浏览规则仓库'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
