import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/ui/cupertino_scroll_edge.dart';
import '../../shared/widgets/content_switch_fade.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../../sources/registry/providers.dart';
import '../common/adaptive_cover_shape.dart';
import '../common/search_item_grid.dart';
import '../common/source_header.dart';
import '../common/source_search.dart';
import 'source_home_controller.dart';
import '../../l10n/l10n.dart';
import '../../l10n/app_text_l10n.dart';

class SourceHomePage extends ConsumerWidget {
  const SourceHomePage({super.key, required this.sourceId});

  final String sourceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = sourceHomeControllerProvider(sourceId);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final source = state.source;
    final searching = state.hasExplore && state.searching;
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;

    final pad = CupertinoPadScope.of(context) != null;
    final searchField = SourceSearchField(
      autofocus: true,
      keyword: state.keyword,
      onSubmit: controller.search,
    );

    void back() {
      if (searching) {
        controller.exitSearch();
      } else if (context.canPop()) {
        context.pop();
      } else {
        context.go('/sources');
      }
    }

    final usable = source?.isUsable == true;
    // 宽屏左侧另有分类列表，仍用实底。
    final categories =
        state.hasExplore && WindowClass.of(context) == WindowClass.compact;
    return PopScope(
      canPop: !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && searching) controller.exitSearch();
      },
      child: AppPage(
        underBar: usable && (!state.hasExplore || categories),
        ownEdges: usable && categories,
        listSearch:
            usable &&
                !state.hasExplore &&
                AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
            ? SourceSearchField(
                keyword: state.keyword,
                onSubmit: controller.search,
              )
            : null,
        onRefresh: state.hasExplore ? controller.reload : null,
        refreshEnabled: !searching,
        toolbarHeight: SourceTitle.toolbarHeightOf(context),
        leading: fluent
            ? null
            : AppIconButton(
                label: context.l10n.back,
                icon: const Icon(Icons.arrow_back),
                onPressed: back,
              ),
        sidebarRoot: !searching && !context.canPop(),
        title: pad ? source?.name ?? context.l10n.sourceHome : null,
        largeTitle: pad,
        padSearch: pad && state.hasExplore
            ? (
                label: context.l10n.searchThisSource,
                onTap: controller.enterSearch,
                field: searching ? searchField : null,
              )
            : null,
        titleWidget: pad
            ? SourceTitle(source: source, large: true)
            : searching
            ? searchField
            : SourceTitle(source: source),
        actions: [
          if (state.hasExplore && !searching)
            AppPageAction(
              label: context.l10n.refresh,
              icon: Icons.refresh,
              onPressed: controller.reload,
            ),
          if (state.hasExplore && !searching && !pad)
            AppPageAction(
              label: context.l10n.searchThisSource,
              icon: Icons.search,
              onPressed: controller.enterSearch,
            ),
          if (source != null && source.isUsable)
            SourceMenu(
              source: source,
              // Windows 的源主页面没有返回箭头，由菜单退出搜索（同源应用）。
              onExitSearch: fluent && searching ? controller.exitSearch : null,
            ).pageAction(context, ref),
        ],
        body: switch (state.installed) {
          AsyncError(:final error) => SourceErrorView(
            error: error,
            onRetry: () => ref.invalidate(installedSourcesProvider()),
          ),
          AsyncData(:final value) when value?.isUsable == true => _SourceBody(
            key: ValueKey(sourceId),
            state: state,
            source: value!,
            controller: controller,
          ),
          AsyncData(:final value) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                EmptyState(
                  icon: Icons.extension_off_outlined,
                  message: switch (value) {
                    null => context.l10n.sourceNotFound,
                    InstalledSource(manifest: null, :final loadError) =>
                      loadError == null
                          ? context.l10n.sourceManifestUnavailable
                          : context.l10n.text(loadError),
                    _ => context.l10n.sourceDisabled,
                  },
                ),
                AppButton(onPressed: back, child: Text(context.l10n.back)),
              ],
            ),
          ),
          _ => const _CategorySkeleton(),
        },
      ),
    );
  }
}

class _SourceBody extends StatelessWidget {
  const _SourceBody({
    super.key,
    required this.state,
    required this.source,
    required this.controller,
  });

  final SourceHomeState state;
  final InstalledSource source;
  final SourceHomeController controller;

  @override
  Widget build(BuildContext context) {
    final search = SourceSearchResults(
      sourceId: source.id,
      sourceName: source.name,
      type: source.type,
      keyword: state.keyword,
      feed: state.searchFeed,
      onLoadMore: controller.loadMoreSearch,
      shape: source.manifest!.coverShape,
    );
    if (!state.hasExplore) {
      // iOS 的搜索框由页面框架放（ios.md §4.5）。
      if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
        return search;
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SourceSearchField(
              keyword: state.keyword,
              onSubmit: controller.search,
            ),
          ),
          Expanded(child: search),
        ],
      );
    }

    return IndexedStack(
      index: state.searching ? 1 : 0,
      sizing: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: state.searching,
          child: TickerMode(
            enabled: !state.searching,
            child: _Categories(
              state: state,
              source: source,
              controller: controller,
            ),
          ),
        ),
        if (!state.searching)
          const SizedBox.shrink()
        else if (CupertinoBarInset.of(context) > 0)
          CupertinoScrollEdges(child: search)
        else
          search,
      ],
    );
  }
}

class _Categories extends StatelessWidget {
  const _Categories({
    required this.state,
    required this.source,
    required this.controller,
  });

  final SourceHomeState state;
  final InstalledSource source;
  final SourceHomeController controller;

  @override
  Widget build(BuildContext context) {
    switch (state.categories) {
      case AsyncError(:final error):
        return CupertinoBelowBar(
          child: SourceErrorView(
            error: error,
            sourceId: source.id,
            onRetry: controller.reload,
          ),
        );
      case AsyncData(:final value) when value.isEmpty:
        return CupertinoBelowBar(
          child: EmptyState(
            icon: Icons.category_outlined,
            message: context.l10n.sourceNoExplore,
          ),
        );
      case AsyncData(:final value):
        final selected = value.indexWhere((c) => c.id == state.categoryId);
        Widget grid(CoverShape shape) => KeyedSubtree(
          key: ValueKey(state.categoryId),
          child: SearchItemGrid(
            key: const ValueKey('source-home-grid'),
            sourceId: source.id,
            type: source.type,
            feed: state.categoryFeed,
            onLoadMore: controller.loadMoreCategories,
            active: !state.searching,
            shape: shape,
          ),
        );
        return _CategoryLayout(
          sidebar: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            itemCount: value.length,
            itemBuilder: (context, i) {
              final category = value[i];
              final colors = Theme.of(context).colorScheme;
              // 与导航侧栏的选中指示一致：填充色而不只是文字变色。
              return AppListTile(
                key: ValueKey('source-home-category-${category.id}'),
                selected: i == selected,
                selectedTileColor: colors.secondaryContainer,
                selectedColor: colors.onSecondaryContainer,
                shape: const StadiumBorder(),
                dense: true,
                title: Text(category.name),
                onTap: () => controller.selectCategory(category.id),
              );
            },
          ),
          tabs: _CategoryTabs(
            categories: value,
            selected: selected,
            onSelected: (index) => controller.selectCategory(value[index].id),
          ),
          grid: AdaptiveCoverShape(
            sourceId: source.id,
            list: ['category', state.categoryId],
            hint: source.manifest!.coverShape,
            hasItems: state.categoryFeed.items.isNotEmpty,
            builder: (context, shape) => ContentSwitchFade(
              selection: state.categoryId,
              child: grid(shape),
            ),
          ),
        );
      case _:
        return _CategorySkeleton(shape: source.manifest!.coverShape);
    }
  }
}

class _CategoryLayout extends StatelessWidget {
  const _CategoryLayout({
    required this.sidebar,
    required this.tabs,
    required this.grid,
  });

  final Widget sidebar;
  final Widget tabs;
  final Widget grid;

  @override
  Widget build(BuildContext context) {
    final wide = WindowClass.of(context) != WindowClass.compact;
    if (!wide) return CupertinoBarHeader(header: tabs, body: grid);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 200, child: sidebar),
        const AppVerticalDivider(width: 1),
        Expanded(child: grid),
      ],
    );
  }
}

class _CategorySkeleton extends StatelessWidget {
  const _CategorySkeleton({this.shape = CoverShape.portrait});

  final CoverShape shape;

  @override
  Widget build(BuildContext context) => _CategoryLayout(
    sidebar: const SkeletonList(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      tile: SkeletonTile(dense: true),
    ),
    tabs: ExcludeSemantics(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          spacing: 4,
          children: [
            for (final width in [48.0, 60.0, 40.0])
              AppSelectionButton(
                selected: false,
                onPressed: null,
                child: SkeletonLine(width: width),
              ),
          ],
        ),
      ),
    ),
    grid: SearchItemGridSkeleton(shape: shape),
  );
}

class _CategoryTabs extends StatefulWidget {
  const _CategoryTabs({
    required this.categories,
    required this.selected,
    required this.onSelected,
  });

  final List<ExploreCategory> categories;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  State<_CategoryTabs> createState() => _CategoryTabsState();
}

class _CategoryTabsState extends State<_CategoryTabs>
    with TickerProviderStateMixin {
  late TabController _tabs = _createController();

  TabController _createController() => TabController(
    length: widget.categories.length,
    initialIndex: widget.selected,
    vsync: this,
  );

  @override
  void didUpdateWidget(covariant _CategoryTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.categories.length != oldWidget.categories.length) {
      _tabs.dispose();
      _tabs = _createController();
    } else if (_tabs.index != widget.selected) {
      _tabs.animateTo(widget.selected);
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppTabBar(
    controller: _tabs,
    onTap: widget.onSelected,
    tabs: [
      for (final category in widget.categories)
        Text(
          category.name,
          key: ValueKey('source-home-category-${category.id}'),
        ),
    ],
  );
}
