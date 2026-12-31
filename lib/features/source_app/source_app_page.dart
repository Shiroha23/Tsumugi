import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/declarative/template.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/cupertino_layout.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/app_icons.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/native/native_route.dart';
import '../../shared/ui/native/native_source_error.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../shared/ui/page_refresh.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/ui/cupertino_scroll_edge.dart';
import '../../shared/ui/scroll_to_top.dart';
import '../../shared/widgets/content_switch_fade.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/fluent_selector_transition.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/app_structure.dart' hide AppPage;
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../../sources/registry/providers.dart';
import '../../sources/source.dart';
import '../common/native_items.dart';
import '../common/search_item_grid.dart';
import '../common/search_item_tile.dart' show openSearchItem;
import '../common/source_app_link.dart';
import '../common/source_header.dart';
import '../common/source_search.dart';
import '../common/source_session.dart';
import '../explore/explore_preferences.dart';
import '../source_home/native_source_home.dart';
import '../source_home/source_home_page.dart';
import '../source_home/source_home_routes.dart';
import '../sources/cleared_sessions.dart';
import 'source_app_content.dart';
import 'source_app_controller.dart';
import 'source_app_filters.dart';
import 'material_source_app.dart';
import '../../l10n/l10n.dart';

part 'native_source_app.dart';

/// 路由入口按清单选择界面，打开记录归属于路由。
class SourceEntryPage extends ConsumerStatefulWidget {
  const SourceEntryPage({
    super.key,
    required this.sourceId,
    this.session,
    this.query = const {},
  });

  final String sourceId;
  final Object? session;
  final Map<String, String> query;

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
    final native = ref.watch(nativeShellProvider);
    if (native && source?.isUsable == true && source!.appStructure != null) {
      return NativeSourceAppPage(
        source: source,
        session: widget.session,
        query: widget.query,
      );
    }
    if (native) return NativeSourceHomePage(sourceId: widget.sourceId);
    if (installed is AsyncLoading && !installed.hasValue) {
      final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
      return AppPage(
        fluentCaptionBackOnly: true,
        leading: fluent
            ? null
            : AppIconButton(
                label: context.l10n.back,
                icon: const Icon(Icons.arrow_back),
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/sources');
                  }
                },
              ),
        sidebarRoot: !context.canPop(),
        titleWidget: const SourceTitle(source: null),
        body: const SearchItemGridSkeleton(),
      );
    }
    if (source?.isUsable == true && source!.appStructure != null) {
      return SourceAppPage(
        source: source,
        session: widget.session,
        query: widget.query,
      );
    }
    return SourceHomePage(sourceId: widget.sourceId);
  }
}

class SourceAppPage extends ConsumerWidget {
  const SourceAppPage({
    super.key,
    required this.source,
    this.session,
    this.query = const {},
  });

  final InstalledSource source;
  final Object? session;
  final Map<String, String> query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = sourceAppControllerProvider((
      sourceId: source.id,
      session: session,
    ));
    final view = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final settings = ref.watch(exploreSettingsProvider);
    if (settings.hasValue) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          controller.configureRoot(query, settings.value?.tabOf(source.id));
        }
      });
    }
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

    void follow(Link link) => _followLink(
      context,
      source,
      view,
      controller,
      link,
      scope: (session: session, hasRoot: true),
      subpage: false,
    );

    final tabs = structure?.tabs ?? const <AppTab>[];
    final keys = structure == null
        ? const <AppTabKey>[]
        : appTabKeys(structure);
    final selected = tab == null ? -1 : keys.indexOf(tab);
    // 宽屏（≥ 840）标签在顶部，其他宽度在底部（architecture §4.7）。
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    // iPad 横竖屏都在标题下（ios.md §3.3）。
    final topTabs =
        fluent ||
        WindowClass.of(context) == WindowClass.expanded ||
        cupertino && WindowClass.of(context) != WindowClass.compact;
    final showTabs = tabs.length > 1 && selected >= 0;
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    // 宽屏由导航轨进入，只有从别的页面打开时才有返回按钮（画板 A4-4）。
    final rail =
        material &&
        !searching &&
        WindowClass.of(context) == WindowClass.expanded;
    final alignTitle =
        rail && !(ModalRoute.of(context)?.impliesAppBarDismissal ?? false);
    final canSearch = supportsSourceSearch(source.manifest!);
    final pad = CupertinoPadScope.of(context) != null;

    Widget tabContent() {
      final content = IndexedStack(
        sizing: StackFit.expand,
        index: selected,
        children: [
          for (final key in keys)
            KeyedSubtree(
              key: ValueKey(key),
              // IndexedStack 不停止隐藏子树的动画。
              child: TickerMode(
                enabled: !searching && tab == key,
                child: _edges(
                  cupertino,
                  !searching && tab == key,
                  switch (view.pages[key]) {
                    final page? => SourceAppContent(
                      key: ObjectKey(page.contentKey),
                      page: page,
                      instance: key,
                      source: source,
                      controller: controller,
                      active: current && !searching && tab == key,
                      onLink: follow,
                    ),
                    null => const SizedBox.shrink(),
                  },
                ),
              ),
            ),
        ],
      );
      return fluent
          ? FluentSelectorTransition(
              index: showTabs && !searching ? selected : null,
              selection: tab,
              child: Material(type: MaterialType.transparency, child: content),
            )
          : cupertino
          // iOS 切换标签直接换内容（ios.md §7）。
          ? Material(type: MaterialType.transparency, child: content)
          : ContentSwitchFade(selection: tab, child: content);
    }

    final bottomTabs = showTabs && !topTabs
        ? Builder(
            builder: (context) => AppNavigationBar(
              selectedIndex: selected,
              onDestinationSelected: (index) => cupertino && index == selected
                  ? scrollVisibleToTop(Scaffold.of(context).context)
                  : controller.selectTab(keys[index]),
              destinations: [
                for (final entry in tabs)
                  AppNavigationDestination(
                    icon: Icon(_tabIcon(entry.icon)),
                    selectedIcon: Icon(_tabIcon(entry.icon, selected: true)),
                    label: entry.title,
                  ),
              ],
            ),
          )
        : null;

    final searchField = SourceSearchField(
      autofocus: true,
      keyword: view.keyword,
      onSubmit: controller.search,
    );
    return PopScope(
      canPop: !searching,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && searching) controller.exitSearch();
      },
      child: PageRefresh(
        onRefresh: !searching && tab != null
            ? () => controller.refresh(tab)
            : null,
        child: AppPage(
          underBar: true,
          ownEdges: true,
          fluentCaptionBackOnly: true,
          leading: fluent || rail
              ? null
              : AppIconButton(
                  label: context.l10n.back,
                  icon: const Icon(Icons.arrow_back),
                  onPressed: back,
                ),
          autoSizeFluentHeader: !searching,
          toolbarHeight: SourceTitle.toolbarHeightOf(context),
          sidebarRoot: !searching && !context.canPop(),
          // iPad：源名是大标题，搜索框在右上角（ios.md §3.3）。
          title: pad ? source.name : null,
          largeTitle: pad,
          padSearch: pad && canSearch
              ? (
                  label: context.l10n.searchThisSource,
                  onTap: controller.enterSearch,
                  field: searching ? searchField : null,
                )
              : null,
          titleWidget: pad
              ? SourceTitle(source: source, large: true)
              : searching && !fluent
              ? searchField
              : Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: alignTitle ? 12 : 0,
                  ),
                  child: SourceTitle(source: source),
                ),
          actions: [
            if (fluent &&
                (selected < 0 ||
                    (!searching &&
                        view.pages[tab]?.sections.any(
                              (section) => section.result?.isLoading == true,
                            ) ==
                            true)))
              const AppPageAction.custom(
                SizedBox.square(
                  dimension: 16,
                  child: AppProgressRing(strokeWidth: 2),
                ),
              ),
            if (fluent)
              AppPageAction.custom(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    if (supportsSourceSearch(source.manifest!))
                      Flexible(
                        child: SizedBox(
                          width: 240,
                          child: SourceSearchField(
                            key: ValueKey(view.keyword),
                            keyword: view.keyword,
                            onSubmit: controller.enterSearch,
                          ),
                        ),
                      ),
                    SourceMenu(
                      source: source,
                      onRefresh: tab == null
                          ? null
                          : () => controller.refresh(tab),
                      onExitSearch: searching ? controller.exitSearch : null,
                    ),
                  ],
                ),
              ),
            if (!searching && tab != null)
              ?SourceAppFilters.action(
                context,
                page: view.pages[tab],
                controller: controller,
                instance: tab,
              ),
            if (rail && canSearch)
              AppPageAction.custom(
                MaterialSourceSearchEntry(onTap: controller.enterSearch),
              )
            else if (!fluent && !pad && !searching && canSearch)
              AppPageAction(
                label: context.l10n.searchThisSource,
                icon: Icons.search,
                onPressed: controller.enterSearch,
              ),
            if (!fluent)
              SourceMenu(
                source: source,
                // 触屏用下拉刷新，「刷新」放在菜单里（画板 A1-9、ios.md §5.17）。
                onRefresh: !searching && tab != null
                    ? () => controller.refresh(tab)
                    : null,
              ).pageAction(context, ref),
          ],
          fluentTitleSelector: fluent && showTabs && !searching
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FluentSelectorBar<int>(
                    segments: [
                      for (final (index, entry) in tabs.indexed)
                        AppSegment(value: index, label: Text(entry.title)),
                    ],
                    selected: selected,
                    onChanged: (index) => controller.selectTab(keys[index]),
                  ),
                )
              : null,
          bottom: !fluent && showTabs && topTabs && !searching
              ? cupertino
                    ? _CupertinoTabs(
                        titles: [for (final entry in tabs) entry.title],
                        selected: selected,
                        onSelect: (index) => controller.selectTab(keys[index]),
                      )
                    : _TopTabs(
                        titles: [for (final entry in tabs) entry.title],
                        icons: [for (final entry in tabs) entry.icon],
                        selected: selected,
                        onSelect: (index) => controller.selectTab(keys[index]),
                      )
              : null,
          body: selected < 0
              ? SearchItemGridSkeleton(shape: source.manifest!.coverShape)
              : IndexedStack(
                  index: searching ? 1 : 0,
                  sizing: StackFit.expand,
                  children: [
                    if (cupertino)
                      // 内容从标签栏下面滚过（ios.md §3.1）。
                      Scaffold(
                        extendBody: true,
                        body: tabContent(),
                        bottomNavigationBar: bottomTabs,
                      )
                    else
                      Column(
                        children: [
                          Expanded(
                            child: Row(
                              children: [Expanded(child: tabContent())],
                            ),
                          ),
                          ?bottomTabs,
                        ],
                      ),
                    if (searching)
                      _edges(
                        cupertino,
                        true,
                        SourceSearchResults(
                          sourceId: source.id,
                          sourceName: source.name,
                          type: source.type,
                          keyword: view.keyword,
                          feed: view.searchFeed,
                          onLoadMore: controller.loadMoreSearch,
                          active: current,
                          shape: source.manifest!.coverShape,
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                  ],
                ),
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
    required this.scope,
  });

  final String sourceId;
  final String pageId;
  final Map<String, String> query;
  final SourceAppRouteScope scope;

  @override
  ConsumerState<SourceAppSubpage> createState() => _SourceAppSubpageState();
}

class _SourceAppSubpageState extends ConsumerState<SourceAppSubpage> {
  final _instance = Object();
  late final _controller = ref.read(
    sourceAppControllerProvider((
      sourceId: widget.sourceId,
      session: widget.scope.session,
    )).notifier,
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
    final view = ref.watch(
      sourceAppControllerProvider((
        sourceId: widget.sourceId,
        session: widget.scope.session,
      )),
    );
    final installed = ref.watch(installedSourcesProvider());
    final source = view.source;
    final page = view.pages[_instance];
    final current = ModalRoute.isCurrentOf(context) == true;
    _reportVisibility(context, _controller, _instance, current);
    final template = page?.definition.title;
    final title = template == null
        ? source?.name ?? context.l10n.sourceApp
        : appDisplayText(
            renderTemplate(template, {
              for (final entry in page!.params.entries)
                'param.${entry.key}': entry.value,
            }),
          );
    final native = ref.watch(nativeShellProvider);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _registered) _controller.cancelPage(_instance);
      },
      child: native
          ? _NativeSourceAppSubpage(
              title: title,
              page: page,
              instance: _instance,
              source: source,
              controller: _controller,
              missing: _registered && installed is! AsyncLoading,
              onLink: (link) => _followLink(
                context,
                source!,
                view,
                _controller,
                link,
                scope: widget.scope,
                subpage: true,
              ),
            )
          : PageRefresh(
              onRefresh: page != null && source != null
                  ? () => _controller.refresh(_instance)
                  : null,
              child: AppPage(
                underBar: true,
                leading: AppIconButton(
                  label: context.l10n.back,
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => context.pop(),
                ),
                titleWidget: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                actions: [
                  ?SourceAppFilters.action(
                    context,
                    page: page,
                    controller: _controller,
                    instance: _instance,
                  ),
                  if (page != null && source != null)
                    AppPageAction(
                      label: context.l10n.refresh,
                      icon: Icons.refresh,
                      onPressed: () => _controller.refresh(_instance),
                    ),
                ],
                body: page == null || source == null
                    ? !_registered || installed is AsyncLoading
                          ? SearchItemGridSkeleton(
                              shape:
                                  source
                                      ?.appStructure
                                      ?.pages[widget.pageId]
                                      ?.coverShape ??
                                  source?.manifest?.coverShape ??
                                  CoverShape.portrait,
                            )
                          : CupertinoBelowBar(
                              child: EmptyState(
                                icon: Icons.article_outlined,
                                message: context.l10n.pageNotFound,
                              ),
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
                          scope: widget.scope,
                          subpage: true,
                        ),
                      ),
              ),
            ),
    );
  }
}

/// 每个标签各自滚动，各有一份滚动边缘效果（ios.md §3.4）。
Widget _edges(bool cupertino, bool enabled, Widget child) => cupertino
    ? Builder(
        builder: (context) => AppNativeControls.of(context)
            ? CupertinoScrollEdges(enabled: enabled, child: child)
            : child,
      )
    : child;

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

void _followLink(
  BuildContext context,
  InstalledSource source,
  SourceAppView view,
  SourceAppController controller,
  Link link, {
  required SourceAppRouteScope scope,
  required bool subpage,
}) {
  void returnToRoot() {
    if (subpage) {
      Navigator.of(context)
          .popUntil((route) => route.settings.name == SourceHomeRoutes.name);
    }
  }

  final structure = view.structure;
  if (structure == null) return;
  followSourceAppLink(
    context,
    source,
    link,
    scope: scope,
    onTab: scope.hasRoot
        ? (page, params) {
            final tab = appTabKeys(structure)
                .firstWhere((tab) => tab.page == page);
            returnToRoot();
            controller.selectTab(tab, params: params);
          }
        : null,
    onSearch: scope.hasRoot
        ? (keyword) {
            returnToRoot();
            controller.enterSearch(keyword);
          }
        : null,
  );
}

IconData _tabIcon(String name, {bool selected = false}) => switch (name) {
  'home' => selected ? Icons.home : Icons.home_outlined,
  'category' => selected ? Icons.category : Icons.category_outlined,
  'ranking' => selected ? Icons.leaderboard : Icons.leaderboard_outlined,
  'update' => Icons.update,
  'star' => selected ? Icons.star : Icons.star_outline,
  'list' => Icons.list,
  'search' => Icons.search,
  'tag' => selected ? Icons.sell : Icons.sell_outlined,
  'person' => selected ? Icons.person : Icons.person_outline,
  'book' => selected ? Icons.menu_book : Icons.menu_book_outlined,
  'video' => Icons.ondemand_video,
  'music' => selected ? Icons.music_note : Icons.music_note_outlined,
  _ => Icons.apps,
};

/// iPad 的分区：标题下方宽 420 的分段控件（ios.md §3.3）。
class _CupertinoTabs extends StatelessWidget implements PreferredSizeWidget {
  const _CupertinoTabs({
    required this.titles,
    required this.selected,
    required this.onSelect,
  });

  final List<String> titles;
  final int selected;
  final ValueChanged<int> onSelect;

  // 分段控件连同上下各 6 的触控区高 44，再留 4；内容自带其余间距。
  @override
  Size get preferredSize => const Size.fromHeight(48);

  @override
  Widget build(BuildContext context) => Padding(
    padding: cupertinoPageInsets(context).copyWith(bottom: 4),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: SizedBox(
        width: 420,
        child: AppSegmented<int>(
          segments: [
            for (final (index, title) in titles.indexed)
              AppSegment(value: index, label: Text(title)),
          ],
          selected: selected,
          onChanged: onSelect,
        ),
      ),
    ),
  );
}

/// 宽屏时源应用的顶部标签栏（architecture §4.7）；选中项由控制器决定。
class _TopTabs extends StatefulWidget implements PreferredSizeWidget {
  const _TopTabs({
    required this.titles,
    required this.icons,
    required this.selected,
    required this.onSelect,
  });

  final List<String> titles;
  final List<String> icons;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Size get preferredSize => const Size.fromHeight(kTextTabBarHeight);

  @override
  State<_TopTabs> createState() => _TopTabsState();
}

class _TopTabsState extends State<_TopTabs> with TickerProviderStateMixin {
  late TabController _controller = _create();

  TabController _create() => TabController(
    length: widget.titles.length,
    initialIndex: widget.selected,
    vsync: this,
  );

  @override
  void didUpdateWidget(covariant _TopTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.titles.length != _controller.length) {
      _controller.dispose();
      _controller = _create();
    } else if (widget.selected != _controller.index) {
      _controller.animateTo(widget.selected);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 安卓的标签只有文字（画板 A4-4）。
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final bar = AppTabBar(
      key: const ValueKey('source-app-top-tabs'),
      controller: _controller,
      onTap: widget.onSelect,
      tabs: material
          ? [for (final title in widget.titles) Text(title)]
          : _tabs(),
      selectedTabs: material ? null : _tabs(selected: true),
    );
    return material
        ? Padding(
            padding: EdgeInsets.symmetric(
              horizontal: materialSourceGutter(context),
            ),
            child: bar,
          )
        : bar;
  }

  List<Widget> _tabs({bool selected = false}) => [
    for (final (index, title) in widget.titles.indexed)
      Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Icon(
            AppIcons.of(
              context,
              _tabIcon(widget.icons[index], selected: selected),
            ),
            size: 18,
          ),
          Text(title),
        ],
      ),
  ];
}
