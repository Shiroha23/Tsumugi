import 'dart:math' as math;

import '../../shared/ui/platform_style.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/cupertino_grouped_page.dart';
import '../../shared/ui/cupertino_layout.dart';
import '../../shared/ui/material_layout.dart';
import '../../shared/ui/cupertino_scroll_edge.dart';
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
import 'source_monogram.dart';
import 'sources_routes.dart';
import '../../l10n/l10n.dart';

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
    final manage = AppIconButton(
      label: updates > 0
          ? context.l10n.manageSourcesUpdates(updates)
          : context.l10n.manageSources,
      icon: Badge(
        isLabelVisible: updates > 0,
        label: Text('$updates'),
        offset: const Offset(8, -8),
        child: const Icon(Icons.tune),
      ),
      onPressed: () => context.push(SourcesRoutes.manage),
    );

    return AppPage(
      largeTitle: true,
      underBar: true,
      search: topLevelSearch(context, trailing: manage),
      onRefresh: () async {
        await Future.wait([
          ref.refresh(exploreSourcesProvider.future),
          ref.refresh(searchOnlySourcesProvider.future),
        ]);
      },
      title: context.l10n.sources,
      actions: [
        if (material)
          AppPageAction.custom(manage)
        else
          AppPageAction.bar(
            AppBarItem(
              label: context.l10n.manageSources,
              text: context.l10n.manage,
              badge: updates,
              onPressed: () => context.push(SourcesRoutes.manage),
            ),
          ),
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

bool _material(BuildContext context) =>
    AppPlatformStyle.of(context) == AppPlatformStyle.material;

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
    if (launchable.isEmpty && searchOnly.isEmpty) {
      if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: const [SliverFillRemaining(child: _EmptyLauncher())],
        );
      }
      return CustomScrollView(
        slivers: [
          const SliverBarInset(),
          const SliverFillRemaining(
            hasScrollBody: false,
            child: _EmptyLauncher(),
          ),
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

    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    return CustomScrollView(
      slivers: [
        const SliverBarInset(),
        if (material) SliverToBoxAdapter(child: _materialTop(context)),
        if (types.length > 1 && !material)
          SliverPadding(
            padding: cupertinoPageInsets(context),
            sliver: SliverToBoxAdapter(
              child: cupertinoSegmentedWidth(
                context,
                AppSegmented<Object>(
                  segments: [
                    AppSegment(
                      value: context.l10n.all,
                      label: Text(context.l10n.all),
                    ),
                    for (final type in MediaType.values.where(types.contains))
                      AppSegment(
                        value: type,
                        label: Text(type.label(context.l10n)),
                      ),
                  ],
                  selected: selected ?? context.l10n.all,
                  onChanged: (value) => ref
                      .read(exploreSettingsProvider.notifier)
                      .change(
                        (p) => p.withType(value is MediaType ? value : null),
                      ),
                ),
              ),
            ),
          )
        else if (types.length > 1)
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: materialPageInsets(context),
              child: Row(
                spacing: 8,
                children: [
                  for (final type in [
                    null,
                    ...MediaType.values.where(types.contains),
                  ])
                    AppChoiceChip(
                      label: Text(
                        type?.label(context.l10n) ?? context.l10n.all,
                      ),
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
                    ? context.l10n.noBrowsableSources
                    : context.l10n.noBrowsableSourcesOfType,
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
        SliverPadding(
          padding: EdgeInsets.only(
            bottom: 24 + (material ? 0 : MediaQuery.paddingOf(context).bottom),
          ),
        ),
      ],
    );
  }
}

/// 宽屏有标题栏（右侧为「源管理」），不再另留白。
Widget _materialTop(BuildContext context) =>
    WindowClass.of(context) == WindowClass.compact
    ? materialPageTop(context)
    : const SizedBox(height: 8);

class _LauncherSkeleton extends StatelessWidget {
  const _LauncherSkeleton();

  @override
  Widget build(BuildContext context) => CustomScrollView(
    slivers: [
      const SliverBarInset(),
      if (_material(context)) SliverToBoxAdapter(child: _materialTop(context)),
      _SourceGrid(
        count: 18,
        builder: (context, _) => Column(
          children: [
            SkeletonBox(
              width: _SourceTile.iconSize,
              height: _SourceTile.iconSize,
              radius: _material(context) ? 20 : 16,
            ),
            const SizedBox(height: 6),
            const SkeletonBox(width: 44, height: 8),
            if (_material(context)) ...const [
              SizedBox(height: 4),
              SkeletonBox(width: 32, height: 8),
            ],
          ],
        ),
      ),
    ],
  );
}

class _SourceGrid extends StatelessWidget {
  const _SourceGrid({required this.count, required this.builder});

  final int count;
  final IndexedWidgetBuilder builder;

  /// 手机 4 列；更宽时按每列至少 96 计算（android.md §5.4，ios.md 画板 7 同为行 16、列 8）。
  @override
  Widget build(BuildContext context) {
    final insets = _material(context)
        ? materialPageInsets(context).copyWith(top: 20, bottom: 14)
        // 分段控件的触控区已在下方留 8。
        : cupertinoPageInsets(context).copyWith(top: 12, bottom: 20);
    // iOS 的辅助功能字号下减少列数（ios.md §8）。
    final large = !_material(context) && cupertinoLargeText(context);
    final column = large ? MediaQuery.textScalerOf(context).scale(56) : 96;
    return SliverPadding(
      padding: insets,
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) => SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: math.max(
              large ? 2 : 4,
              ((constraints.crossAxisExtent + 8) / (column + 8)).floor(),
            ),
            mainAxisExtent: _SourceTile.extent(context),
            crossAxisSpacing: 8,
            mainAxisSpacing: 16,
          ),
          itemCount: count,
          itemBuilder: builder,
        ),
      ),
    );
  }
}

/// 源图块：首字占位图标（不加载清单中的 `icon`，会对源站发请求）、名称、类型与状态。
class _SourceTile extends ConsumerWidget {
  const _SourceTile({required this.source});

  static const iconSize = 64.0;

  /// 名称与（仅安卓）类型两行文字的样式。
  static (TextStyle, TextStyle?) _styles(BuildContext context) {
    final type = AppTypography.of(context);
    return (type.coverTitle, _material(context) ? type.caption : null);
  }

  /// 图块高度：图标与边距固定，两行文字按当前文字缩放计算（系统放大字体时不溢出）。
  static double extent(BuildContext context) {
    final (name, kind) = _styles(context);
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle? style) => style == null
        ? 0
        : scaler.scale(style.fontSize ?? 14) * (style.height ?? 1.4);

    return iconSize + 6 + line(name) + line(kind) + 4;
  }

  final InstalledSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final (nameStyle, kindStyle) = _styles(context);
    final update =
        ref.watch(sourceRepositoryStatusProvider)[source.id]
            is SourceUpdateAvailable;
    return CoverAction(
      key: ValueKey('launcher-source-${source.id}'),
      label: source.name,
      borderRadius: BorderRadius.circular(_material(context) ? 20 : 16),
      onTap: () => context.push(SourceHomeRoutes.path(source.id)),
      child: Column(
        children: [
          SourceMonogram(name: source.name, size: iconSize),
          const SizedBox(height: 6),
          TruncationTooltip(
            message: source.name,
            child: Text(
              source.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: nameStyle,
            ),
          ),
          if (kindStyle != null)
            Text(
              update
                  ? context.l10n.typeUpdatable(source.type.label(context.l10n))
                  : source.type.label(context.l10n),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: kindStyle.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

class _SearchOnlyGroup extends StatelessWidget {
  const _SearchOnlyGroup({required this.sources});

  final List<InstalledSource> sources;

  @override
  Widget build(BuildContext context) {
    final description = context.l10n.searchOnlyHint;
    if (!_material(context)) {
      return Padding(
        padding: cupertinoPageInsets(context),
        child: CupertinoCard(
          child: CupertinoGroupRow(
            key: const ValueKey('launcher-search-only'),
            minHeight: 64,
            title: Text(context.l10n.searchOnly),
            subtitle: Text(description),
            value: '${sources.length}',
            disclosure: true,
            onTap: () => Navigator.of(context).push(
              AppPageRoute<void>.imperative(
                builder: (_) => const _SearchOnlyPage(),
              ),
            ),
          ),
        ),
      );
    }
    final tile = AppExpansionTile(
      key: const ValueKey('launcher-search-only'),
      card: true,
      title: Text(context.l10n.searchOnlyCount(sources.length)),
      subtitle: Text(description),
      shape: const Border(),
      children: [for (final source in sources) _searchOnlyRow(context, source)],
    );
    return Padding(padding: materialPageInsets(context), child: tile);
  }

  static Widget _searchOnlyRow(BuildContext context, InstalledSource source) {
    void open() => context.push(SourceHomeRoutes.path(source.id));
    void showActions([Offset? position]) => runAppContextAction(
      context: context,
      title: source.name,
      position: position,
      actions: [
        AppDialogAction(
          label: context.l10n.open,
          icon: Icons.open_in_new,
          onPressed: () => open,
        ),
      ],
    );
    return AppActionRegion(
      key: ValueKey('launcher-search-only-${source.id}'),
      onContextMenu: showActions,
      child: _material(context)
          ? AppListTile(
              leading: SourceMonogram(name: source.name, size: 40),
              title: Text(source.name),
              subtitle: Text(source.type.label(context.l10n)),
              onTap: open,
              onLongPress: showActions,
            )
          : CupertinoGroupRow(
              minHeight: 60,
              leading: SourceMonogram(name: source.name, size: 32),
              title: Text(source.name),
              subtitle: Text(source.type.label(context.l10n)),
              disclosure: true,
              onTap: open,
              onLongPress: showActions,
            ),
    );
  }
}

/// iOS：只支持搜索的源单独一页。
class _SearchOnlyPage extends ConsumerWidget {
  const _SearchOnlyPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = ref.watch(exploreSettingsProvider).value?.type;
    final all = ref.watch(searchOnlySourcesProvider).value ?? const [];
    final matching = [
      for (final source in all)
        if (type == null || source.type == type) source,
    ];
    // 与启动台一致：所选类型下没有源时不筛选。
    final sources = matching.isEmpty ? all : matching;
    return CupertinoGroupedPage.slivers(
      title: context.l10n.searchOnly,
      slivers: [
        if (sources.isNotEmpty)
          CupertinoSliverGroup(
            itemCount: sources.length,
            itemBuilder: (context, i) =>
                _SearchOnlyGroup._searchOnlyRow(context, sources[i]),
          ),
      ],
    );
  }
}

class _EmptyLauncher extends StatelessWidget {
  const _EmptyLauncher();

  @override
  Widget build(BuildContext context) {
    void openRepositories() => Navigator.of(context).push(
      AppPageRoute<void>.imperative(builder: (_) => const RepositoriesPage()),
    );
    if (_material(context)) {
      return MaterialStatusView(
        icon: Icons.extension_outlined,
        title: context.l10n.noEnabledSources,
        description: context.l10n.noEnabledSourcesInstall,
        actions: [
          AppButton(
            onPressed: () => showImportSourceDialog(context),
            child: Text(context.l10n.importSource),
          ),
          AppButton(
            variant: AppButtonVariant.outlined,
            onPressed: openRepositories,
            child: Text(context.l10n.browseRepositories),
          ),
        ],
      );
    }
    return CupertinoStatusView(
      icon: Icons.extension_outlined,
      title: context.l10n.noEnabledSources,
      description: context.l10n.noEnabledSourcesInstall,
      actions: [
        const CupertinoImportButton(),
        CupertinoActionButton(
          label: context.l10n.browseRepositories,
          onPressed: openRepositories,
        ),
      ],
    );
  }
}
