import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../common/search_item_grid.dart';
import '../sources/labels.dart';
import '../sources/source_actions.dart';
import 'source_home_controller.dart';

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

    void back() {
      if (searching) {
        controller.exitSearch();
      } else if (context.canPop()) {
        context.pop();
      } else {
        context.go('/sources');
      }
    }

    final actions = SourceActions(context, ref);
    return PopScope(
      canPop: !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && searching) controller.exitSearch();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '返回',
            icon: const BackButtonIcon(),
            onPressed: back,
          ),
          title: searching
              ? _SearchField(
                  autofocus: true,
                  keyword: state.keyword,
                  onSubmit: controller.search,
                )
              : _SourceTitle(source: source),
          actions: [
            if (state.hasExplore && !searching)
              IconButton(
                tooltip: '刷新',
                icon: const Icon(Icons.refresh),
                onPressed: controller.reload,
              ),
            if (state.hasExplore && !searching)
              IconButton(
                tooltip: '在此源中搜索',
                icon: const Icon(Icons.search),
                onPressed: controller.enterSearch,
              ),
            if (source != null && source.isUsable)
              PopupMenuButton<VoidCallback>(
                tooltip: '源菜单',
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: () => actions.openLogin(source),
                    child: const Text('登录 / 打开网页'),
                  ),
                  if (SourceActions.hasSettings(source))
                    PopupMenuItem(
                      value: () => actions.openSettings(source),
                      child: const Text('源设置'),
                    ),
                  PopupMenuItem(
                    value: () => actions.confirmClearSession(source),
                    child: const Text('清除 Cookie 与登录状态'),
                  ),
                ],
              ),
          ],
        ),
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
                    null => '源不存在',
                    InstalledSource(manifest: null, :final loadError) =>
                      loadError ?? '源清单不可用',
                    _ => '这个源已禁用',
                  },
                ),
                FilledButton(onPressed: back, child: const Text('返回')),
              ],
            ),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _SourceTitle extends StatelessWidget {
  const _SourceTitle({required this.source});

  final InstalledSource? source;

  @override
  Widget build(BuildContext context) {
    final source = this.source;
    if (source == null) return const Text('源主页');
    return Row(
      children: [
        Icon(source.type.icon),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                source.type.label,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.keyword,
    required this.onSubmit,
    this.autofocus = false,
  });

  final String keyword;
  final ValueChanged<String> onSubmit;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextFormField(
    key: const ValueKey('source-home-search'),
    initialValue: keyword,
    autofocus: autofocus,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: '在此源中搜索',
      isDense: true,
      prefixIcon: autofocus ? null : const Icon(Icons.search),
    ),
    onFieldSubmitted: onSubmit,
  );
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
    final search = state.keyword.isEmpty
        ? const EmptyState(icon: Icons.search, message: '输入关键词搜索此源')
        : KeyedSubtree(
            key: ValueKey(state.keyword),
            child: SearchItemGrid(
              key: const ValueKey('source-home-search-grid'),
              sourceId: source.id,
              type: source.type,
              feed: state.searchFeed,
              onLoadMore: controller.loadMoreSearch,
              emptyMessage: '没有搜索结果',
            ),
          );
    if (!state.hasExplore) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: _SearchField(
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
        state.searching ? search : const SizedBox.shrink(),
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
        return SourceErrorView(
          error: error,
          sourceId: source.id,
          onRetry: controller.reload,
        );
      case AsyncData(:final value) when value.isEmpty:
        return const EmptyState(
          icon: Icons.category_outlined,
          message: '这个源没有发现页分类\n可在此源中搜索',
        );
      case AsyncData(:final value):
        final selected = value.indexWhere((c) => c.id == state.categoryId);
        final grid = KeyedSubtree(
          key: ValueKey(state.categoryId),
          child: SearchItemGrid(
            key: const ValueKey('source-home-grid'),
            sourceId: source.id,
            type: source.type,
            feed: state.categoryFeed,
            onLoadMore: controller.loadMoreCategories,
            active: !state.searching,
          ),
        );
        final wide =
            MediaQuery.sizeOf(context).width >= AppShell.wideBreakpoint;
        return Flex(
          direction: wide ? Axis.horizontal : Axis.vertical,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 200,
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      itemCount: value.length,
                      itemBuilder: (context, i) {
                        final category = value[i];
                        final colors = Theme.of(context).colorScheme;
                        // 与导航侧栏的选中指示一致：填充色而不只是文字变色。
                        return ListTile(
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
                  ),
                  const VerticalDivider(width: 1),
                ],
              )
            else
              _CategoryTabs(
                categories: value,
                selected: selected,
                onSelected: (index) =>
                    controller.selectCategory(value[index].id),
              ),
            Expanded(child: grid),
          ],
        );
      case _:
        return const Center(child: CircularProgressIndicator());
    }
  }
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
  Widget build(BuildContext context) => TabBar(
    controller: _tabs,
    isScrollable: true,
    tabAlignment: TabAlignment.start,
    onTap: widget.onSelected,
    tabs: [
      for (final category in widget.categories)
        Tab(
          key: ValueKey('source-home-category-${category.id}'),
          text: category.name,
        ),
    ],
  );
}
