import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell.dart';
import '../../core/engine/declarative/template.dart';
import '../../shared/widgets/empty_state.dart';
import '../../sources/model/app_structure.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../common/search_item_tile.dart';
import '../common/source_header.dart';
import '../common/source_search.dart';
import '../common/source_session.dart';
import '../explore/explore_preferences.dart';
import '../source_home/source_home_page.dart';
import '../source_home/source_home_routes.dart';
import 'source_app_content.dart';
import 'source_app_controller.dart';

/// 路由入口按清单选择界面，打开记录归属于路由。
class SourceEntryPage extends ConsumerStatefulWidget {
  const SourceEntryPage({super.key, required this.sourceId});

  final String sourceId;

  @override
  ConsumerState<SourceEntryPage> createState() => _SourceEntryPageState();
}

class _SourceEntryPageState extends ConsumerState<SourceEntryPage> {
  bool _recorded = false;

  @override
  Widget build(BuildContext context) {
    final installed = ref.watch(installedSourcesProvider());
    final source = installed.value == null
        ? null
        : findInstalledSource(installed.value!, widget.sourceId);
    if (!_recorded && source?.isUsable == true) {
      _recorded = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        recordSourceOpen(
          ref.read(exploreSettingsProvider.notifier),
          widget.sourceId,
          ref.read(exploreNowProvider)(),
        );
      });
    }
    if (installed is AsyncLoading && !installed.hasValue) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '返回',
            icon: const BackButtonIcon(),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/sources');
              }
            },
          ),
          title: const SourceTitle(source: null),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (source?.isUsable == true && source!.appStructure != null) {
      return SourceAppPage(source: source);
    }
    return SourceHomePage(sourceId: widget.sourceId);
  }
}

class SourceAppPage extends ConsumerWidget {
  const SourceAppPage({super.key, required this.source});

  final InstalledSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = sourceAppControllerProvider(source.id);
    final view = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final structure = view.structure;
    final tab = view.tab;
    final searching = view.searching;
    final current = ModalRoute.isCurrentOf(context) == true;
    if (tab != null) _reportVisibility(context, controller, tab, current);

    void back() {
      if (searching) {
        controller.exitSearch();
      } else if (context.canPop()) {
        context.pop();
      } else {
        context.go('/sources');
      }
    }

    void follow(Link link) =>
        _followLink(context, source, view, controller, link, subpage: false);

    final tabs = structure?.tabs ?? const <AppTab>[];
    final keys = structure == null
        ? const <AppTabKey>[]
        : appTabKeys(structure);
    final selected = tab == null ? -1 : keys.indexOf(tab);
    final wide = MediaQuery.sizeOf(context).width >= AppShell.wideBreakpoint;
    final showTabs = tabs.length > 1 && selected >= 0;

    return PopScope(
      canPop: !searching,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && searching) controller.exitSearch();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '返回',
            icon: const BackButtonIcon(),
            onPressed: back,
          ),
          title: searching
              ? SourceSearchField(
                  autofocus: true,
                  keyword: view.keyword,
                  onSubmit: controller.search,
                )
              : SourceTitle(source: source),
          actions: [
            if (!searching && tab != null)
              IconButton(
                tooltip: '刷新',
                icon: const Icon(Icons.refresh),
                onPressed: () => controller.refresh(tab),
              ),
            if (!searching && supportsSourceSearch(source.manifest!))
              IconButton(
                tooltip: '在此源中搜索',
                icon: const Icon(Icons.search),
                onPressed: controller.enterSearch,
              ),
            SourceMenu(source: source),
          ],
        ),
        body: selected < 0
            ? const Center(child: CircularProgressIndicator())
            : IndexedStack(
                index: searching ? 1 : 0,
                sizing: StackFit.expand,
                children: [
                  Column(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            if (showTabs && wide)
                              NavigationRail(
                                labelType: NavigationRailLabelType.all,
                                scrollable: true,
                                selectedIndex: selected,
                                onDestinationSelected: (index) =>
                                    controller.selectTab(keys[index]),
                                destinations: [
                                  for (final entry in tabs)
                                    NavigationRailDestination(
                                      icon: Icon(_tabIcon(entry.icon)),
                                      label: Text(entry.title),
                                    ),
                                ],
                              ),
                            Expanded(
                              child: IndexedStack(
                                sizing: StackFit.expand,
                                index: selected,
                                children: [
                                  for (final key in keys)
                                    KeyedSubtree(
                                      key: ValueKey(key),
                                      // IndexedStack 不停止隐藏子树的动画。
                                      child: TickerMode(
                                        enabled: !searching && tab == key,
                                        child: switch (view.pages[key]) {
                                          final page? => SourceAppContent(
                                            key: ObjectKey(page.contentKey),
                                            page: page,
                                            instance: key,
                                            source: source,
                                            controller: controller,
                                            active:
                                                current &&
                                                !searching &&
                                                tab == key,
                                            onLink: follow,
                                          ),
                                          null => const SizedBox.shrink(),
                                        },
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (showTabs && !wide)
                        NavigationBar(
                          selectedIndex: selected,
                          onDestinationSelected: (index) =>
                              controller.selectTab(keys[index]),
                          destinations: [
                            for (final entry in tabs)
                              NavigationDestination(
                                icon: Icon(_tabIcon(entry.icon)),
                                label: entry.title,
                              ),
                          ],
                        ),
                    ],
                  ),
                  if (searching)
                    SourceSearchResults(
                      sourceId: source.id,
                      type: source.type,
                      keyword: view.keyword,
                      feed: view.searchFeed,
                      onLoadMore: controller.loadMoreSearch,
                      active: current,
                    )
                  else
                    const SizedBox.shrink(),
                ],
              ),
      ),
    );
  }
}

class SourceAppSubpage extends ConsumerStatefulWidget {
  const SourceAppSubpage({
    super.key,
    required this.sourceId,
    required this.pageId,
    required this.query,
  });

  final String sourceId;
  final String pageId;
  final Map<String, String> query;

  @override
  ConsumerState<SourceAppSubpage> createState() => _SourceAppSubpageState();
}

class _SourceAppSubpageState extends ConsumerState<SourceAppSubpage> {
  final _instance = Object();
  late final _controller = ref.read(
    sourceAppControllerProvider(widget.sourceId).notifier,
  );
  bool _registered = false;

  void _register() {
    final pageId = widget.pageId;
    final query = widget.query;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.registerPage(_instance, pageId, query);
      _registered = true;
    });
  }

  @override
  void initState() {
    super.initState();
    _register();
  }

  @override
  void didUpdateWidget(covariant SourceAppSubpage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pageId != oldWidget.pageId ||
        !mapEquals(widget.query, oldWidget.query)) {
      _register();
    }
  }

  @override
  void dispose() {
    if (_registered) _controller.unregisterPage(_instance);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(sourceAppControllerProvider(widget.sourceId));
    final installed = ref.watch(installedSourcesProvider());
    final source = view.source;
    final page = view.pages[_instance];
    final current = ModalRoute.isCurrentOf(context) == true;
    _reportVisibility(context, _controller, _instance, current);
    final template = page?.definition.title;
    final title = template == null
        ? source?.name ?? '源应用'
        : appDisplayText(
            renderTemplate(template, {
              for (final entry in page!.params.entries)
                'param.${entry.key}': entry.value,
            }),
          );
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _registered) _controller.cancelPage(_instance);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '返回',
            icon: const BackButtonIcon(),
            onPressed: () => context.pop(),
          ),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            if (page != null && source != null)
              IconButton(
                tooltip: '刷新',
                icon: const Icon(Icons.refresh),
                onPressed: () => _controller.refresh(_instance),
              ),
          ],
        ),
        body: page == null || source == null
            ? !_registered || installed is AsyncLoading
                  ? const Center(child: CircularProgressIndicator())
                  : const EmptyState(
                      icon: Icons.article_outlined,
                      message: '页面不存在',
                    )
            : SourceAppContent(
                key: ObjectKey(page.contentKey),
                page: page,
                instance: _instance,
                source: source,
                controller: _controller,
                active: current,
                onLink: (link) => _followLink(
                  context,
                  source,
                  view,
                  _controller,
                  link,
                  subpage: true,
                ),
              ),
      ),
    );
  }
}

void _reportVisibility(
  BuildContext context,
  SourceAppController controller,
  Object instance,
  bool current,
) {
  final route = ModalRoute.of(context);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    bool isCurrent() => route?.isCurrent == true;
    if (context.mounted) {
      controller.setVisible(instance, current && isCurrent(), isCurrent);
    }
  });
}

/// 源给出的 Link 只有本源页面、条目和搜索三个目的地。
void _followLink(
  BuildContext context,
  InstalledSource source,
  SourceAppView view,
  SourceAppController controller,
  Link link, {
  required bool subpage,
}) {
  void returnToRoot() {
    if (subpage) {
      Navigator.of(context)
          .popUntil((route) => route.settings.name == SourceHomeRoutes.name);
    }
  }

  switch (link) {
    case ItemLink(:final id):
      openSearchItem(
        context,
        sourceId: source.id,
        type: source.type,
        item: SearchItem(id: id, title: ''),
      );
    case PageLink(:final page, :final params):
      final structure = view.structure;
      if (structure == null || !structure.pages.containsKey(page)) return;
      final tab = appTabKeys(structure)
          .where((tab) => tab.page == page)
          .firstOrNull;
      if (tab != null) {
        returnToRoot();
        controller.selectTab(tab, params: params);
      } else {
        unawaited(
          context.push<void>(
            SourceHomeRoutes.page(source.id, page, params: params),
          ),
        );
      }
    case SearchLink(:final keyword):
      if (!supportsSourceSearch(source.manifest!)) return;
      returnToRoot();
      controller.enterSearch(keyword);
  }
}

IconData _tabIcon(String name) => switch (name) {
  'home' => Icons.home_outlined,
  'category' => Icons.category_outlined,
  'ranking' => Icons.leaderboard_outlined,
  'update' => Icons.update,
  'star' => Icons.star_outline,
  'list' => Icons.list,
  'search' => Icons.search,
  'tag' => Icons.sell_outlined,
  'person' => Icons.person_outline,
  'book' => Icons.menu_book_outlined,
  'video' => Icons.ondemand_video,
  'music' => Icons.music_note_outlined,
  _ => Icons.apps,
};
