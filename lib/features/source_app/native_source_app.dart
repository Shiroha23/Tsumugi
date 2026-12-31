part of 'source_app_page.dart';

// iPhone 的源应用（docs/design/ios.md §13）。分区按滚动位置加载：系统报告某个分区
// 进入画面后才请求它。

/// 源应用的一页内容：分区或条目流，加上筛选表单。根页的每个标签与子页面各有一个。
class _NativeAppContent {
  _NativeAppContent(this.onChanged);

  final VoidCallback onChanged;

  /// 正在画面里的分区。页面还没轮到显示时请求会被忽略，所以每次重建都再试一次。
  final _visible = <int>{};
  Object? _contentKey;

  /// 各横幅正在显示的一张。
  final _banners = <int, int>{};
  bool _filtering = false;

  /// 横幅翻到下一张；没有横幅时返回 false。
  bool advance(AppPageView page) {
    var moved = false;
    for (final (i, section) in page.sections.indexed) {
      if (section.result?.value case AppBannersResult(:final items)
          when items.length > 1 && _visible.contains(i)) {
        _banners[i] = ((_banners[i] ?? 0) + 1) % items.length;
        moved = true;
      }
    }
    return moved;
  }

  static bool _shown(AppFilterView filter) =>
      filter.options.isNotEmpty || filter.error != null || filter.loading;

  /// 导航栏里的「筛选 · N」；只有第一组时它在页面顶部，这里没有。
  List<BloomNativeNode> filterButton(BuildContext context, AppPageView? page) {
    final hidden = page?.filters.skip(1).where(_shown) ?? const [];
    if (hidden.isEmpty) return const [];
    final changed = hidden.where((filter) => filter.changed).length;
    return [
      BloomNativeButton(
        key: 'filter',
        label: changed == 0
            ? context.l10n.filter
            : context.l10n.filterCount(changed),
        style: BloomNativeButtonStyle.automatic,
        onPressed: () {
          _filtering = true;
          onChanged();
        },
      ),
    ];
  }

  BloomNativeNode build(
    BuildContext context,
    WidgetRef ref, {
    required AppPageView page,
    required Object instance,
    required InstalledSource source,
    required SourceAppController controller,
    required bool active,
    required ValueChanged<Link> onLink,
  }) {
    if (!identical(_contentKey, page.contentKey)) {
      _contentKey = page.contentKey;
      _visible.clear();
      _banners.clear();
    }
    final width = nativeContentWidth(context);
    final id = '${identityHashCode(page.contentKey)}';
    void tap(SearchItem item) {
      if (item.link case final link?) {
        onLink(link);
      } else {
        openSearchItem(
          context,
          sourceId: source.id,
          type: source.type,
          item: item,
        );
      }
    }

    final List<BloomNativeNode> children;
    if (page.definition.kind == AppPageKind.feed) {
      if (active &&
          page.feed.page == 0 &&
          page.feed.error == null &&
          (page.waitingForOptions || !page.feed.loading)) {
        _afterFrame(
          context,
          () => controller
              .loadFeed(instance, initialContentKey: page.contentKey)
              .ignore(),
        );
      }
      children = [
        ..._filters(context, page, instance, controller),
        ...nativeFeed(
          context,
          ref,
          id: id,
          sourceId: source.id,
          feed: page.feed,
          shape: page.definition.coverShape ?? _shape(source),
          width: width,
          onLoadMore: () => controller.loadFeed(instance).ignore(),
          onTap: tap,
          emptyMessage: context.l10n.noContent,
          list: page.definition.layout == AppFeedLayout.list,
        ),
      ];
    } else if (commonVerificationError(page.sections, context.l10n)
        case final error?) {
      children = [
        nativeSourceError(
          context,
          ref,
          error: error,
          sourceId: source.id,
          onRetry: () => controller.retryErrors(instance).ignore(),
        ),
      ];
    } else {
      if (active) {
        _afterFrame(context, () {
          for (final index in _visible.toList()) {
            if (index < page.sections.length) {
              controller.ensureSection(instance, index, page.contentKey);
            }
          }
        });
      }
      children = [
        for (final (index, section) in page.definition.sections.indexed)
          nativeOnVisible(
            id: '$id/$index',
            onVisible: () {
              _visible.add(index);
              controller.ensureSection(instance, index, page.contentKey);
            },
            onHidden: () => _visible.remove(index),
            child: _section(
              context,
              ref,
              section: section,
              view: page.sections[index],
              index: index,
              page: page,
              instance: instance,
              source: source,
              controller: controller,
              width: width,
              onLink: onLink,
              onTap: tap,
            ),
          ),
      ];
    }
    return BloomNativePresentation(
      isPresented: _filtering,
      onDismiss: () {
        _filtering = false;
        onChanged();
      },
      content: _filterSheet(context, page, instance, controller),
      child: BloomNativeRefreshable(
        isRefreshing: _refreshing,
        onRefreshingChanged: (value) {
          if (value && !_refreshing) refresh(controller, instance).ignore();
        },
        child: nativeScrollPage(children, top: 8),
      ),
    );
  }

  bool _refreshing = false;

  Future<void> refresh(SourceAppController controller, Object instance) async {
    _refreshing = true;
    onChanged();
    try {
      await controller.refresh(instance);
    } finally {
      _refreshing = false;
      onChanged();
    }
  }

  static void _afterFrame(BuildContext context, VoidCallback run) {
    final route = ModalRoute.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted && route?.isCurrent == true) run();
    });
  }

  static CoverShape _shape(InstalledSource source) =>
      source.manifest?.coverShape ?? CoverShape.portrait;

  BloomNativeNode _section(
    BuildContext context,
    WidgetRef ref, {
    required AppSection section,
    required AppSectionView view,
    required int index,
    required AppPageView page,
    required Object instance,
    required InstalledSource source,
    required SourceAppController controller,
    required double width,
    required ValueChanged<Link> onLink,
    required ValueChanged<SearchItem> onTap,
  }) {
    final config = section.switchConfig;
    final result = view.result;
    final loading = result == null || result.isLoading;
    final data = loading ? null : result.value;
    final empty = data != null && isEmptyAppData(data);
    // 高度不能为 0，否则系统不报告它是否可见。
    if (empty && config == null) {
      return BloomNativeSpacer().frame(width: width, height: 1);
    }
    final BloomNativeNode content;
    if (loading) {
      content = BloomNativeProgress().frame(width: width, height: 120);
    } else if (result.hasError) {
      content = nativeSourceError(
        context,
        ref,
        error: result.error!,
        sourceId: source.id,
        onRetry: () => controller.retrySection(instance, index).ignore(),
      );
    } else if (empty) {
      content = nativeInset(
        width,
        BloomNativeText(context.l10n.noContent, secondary: true),
      );
    } else {
      content = switch (data) {
        AppBannersResult(:final items) => _banner(
          context,
          ref,
          source,
          items,
          index,
          width,
          onLink,
        ),
        AppLinksResult(:final items) => nativeChips(context, [
          for (final item in items)
            (
              label: item.title,
              selected: false,
              onTap: () => onLink(item.link),
            ),
        ]),
        AppSearchItemsResult(:final items) => _items(
          context,
          ref,
          section: section,
          row: isCoverRowSection(page.definition.sections, section),
          source: source,
          items: items.take(section.displayLimit).toList(),
          width: width,
          onTap: onTap,
        ),
        _ => BloomNativeSpacer().frame(width: width, height: 1),
      };
    }
    return BloomNativeColumn(
      spacing: 10,
      alignment: BloomNativeAlignment.center,
      children: [
        if (section.title != null || section.more != null)
          nativeInset(
            width,
            nativeSectionHeader(
              title: section.title ?? '',
              actionLabel: section.more == null ? null : context.l10n.more,
              onAction: section.more == null
                  ? null
                  : () => onLink(section.more!),
            ),
          ),
        if (config != null)
          nativeChips(context, [
            for (final option in config.options)
              (
                label: option.name,
                selected: view.selected == option.value,
                onTap: () => controller
                    .switchSection(instance, index, option.value)
                    .ignore(),
              ),
          ]),
        content,
      ],
    );
  }

  BloomNativeNode _banner(
    BuildContext context,
    WidgetRef ref,
    InstalledSource source,
    List<BannerItem> items,
    int index,
    double width,
    ValueChanged<Link> onLink,
  ) {
    final current = (_banners[index] ?? 0).clamp(0, items.length - 1);
    return BloomNativePageView(
      selectedId: '$current',
      showsPageIndicator: items.length > 1,
      onSelected: (id) {
        _banners[index] = int.parse(id);
        onChanged();
      },
      pages: [
        for (final (i, item) in items.indexed)
          BloomNativePage(
            id: '$i',
            // 不能点的横幅不用按钮：系统会把停用的按钮画淡。
            child: _linked(
              context,
              item,
              onLink,
              BloomNativeStack(
                children: [
                  nativeCover(
                    context,
                    ref,
                    sourceId: source.id,
                    url: item.image,
                    headers: item.imageHeaders,
                    width: width,
                    height: _bannerHeight(context),
                    radius: 16,
                    shade: true,
                  ),
                  BloomNativeColumn(
                        spacing: 2,
                        children: [
                          BloomNativeSpacer(),
                          if (item.title case final title?)
                            BloomNativeText(
                              title,
                              style: BloomNativeTextStyle.headline,
                              color: CupertinoColors.white,
                              maxLines: 2,
                            ),
                          if (item.subtitle case final subtitle?)
                            BloomNativeText(
                              subtitle,
                              style: BloomNativeTextStyle.footnote,
                              color: CupertinoColors.white,
                              maxLines: 1,
                            ),
                          // 给系统的页点让出位置。
                          BloomNativeSpacer(minLength: 0)
                              .frame(height: items.length > 1 ? 36 : 16),
                        ],
                      )
                      .frame(
                        expandWidth: true,
                        alignment: BloomNativeAlignment.leading,
                      )
                      .frame(width: width - 32, height: _bannerHeight(context)),
                ],
              ),
            ),
          ),
      ],
      // 与图片同高，页点落在图片底部（ios.md §5.17）。
    ).frame(width: width, height: _bannerHeight(context));
  }

  static BloomNativeNode _linked(
    BuildContext context,
    BannerItem item,
    ValueChanged<Link> onLink,
    BloomNativeNode child,
  ) => switch (item.link) {
    null => child,
    final link => BloomNativeButton(
      label: item.title ?? context.l10n.openBanner,
      style: BloomNativeButtonStyle.plain,
      onPressed: () => onLink(link),
      child: child,
    ),
  };

  static double _bannerHeight(BuildContext context) =>
      WindowClass.of(context) == WindowClass.compact ? 180 : 220;

  BloomNativeNode _items(
    BuildContext context,
    WidgetRef ref, {
    required AppSection section,
    required bool row,
    required InstalledSource source,
    required List<SearchItem> items,
    required double width,
    required ValueChanged<SearchItem> onTap,
  }) {
    final shape = section.coverShape ?? _shape(source);
    final ranking = section.type == AppSectionType.ranking;
    if (row) {
      // iPad 上与下面的网格同宽，标题两行（ios.md §5.17）。
      final compact = WindowClass.of(context) == WindowClass.compact;
      final grid = cupertinoCoverGrid(context, width, shape: shape);
      final cell = compact
          ? (shape == CoverShape.landscape ? 200.0 : 104.0) *
                (cupertinoLargeText(context) ? 1.5 : 1)
          : gridColumnWidth(width, grid.crossAxisCount, grid.crossAxisSpacing);
      return nativeShelf(
        spacing: compact ? 12 : grid.crossAxisSpacing,
        children: [
          for (final (i, item) in items.indexed)
            nativeCoverCell(
              context,
              ref,
              key: '$i/${item.id}',
              sourceId: source.id,
              title: item.title,
              titleLines: compact ? 1 : 2,
              rank: ranking ? i + 1 : null,
              cover: item.cover,
              headers: item.coverHeaders,
              width: cell,
              ratio: shape.aspectRatio,
              onTap: () => onTap(item),
            ),
        ],
      );
    }
    return nativeInset(
      width,
      section.type == AppSectionType.grid
          ? nativeItemGrid(
              context,
              ref,
              sourceId: source.id,
              items: items,
              shape: shape,
              width: width,
              onTap: onTap,
            )
          : nativePlainList(context, inset: ranking ? 100 : 68, [
              for (final (i, item) in items.indexed)
                nativeItemRow(
                  context,
                  ref,
                  key: '$i/${item.id}',
                  sourceId: source.id,
                  item: item,
                  rank: ranking ? i + 1 : null,
                  onTap: () => onTap(item),
                ),
            ]),
    );
  }

  /// 第一组筛选，每级一行；下面写出表单里改过的条件。
  List<BloomNativeNode> _filters(
    BuildContext context,
    AppPageView page,
    Object instance,
    SourceAppController controller,
  ) {
    final first = page.filters.firstOrNull;
    final conditions = [
      for (final filter in page.filters.skip(1))
        if (filter.changed) ?filter.selected.lastOrNull?.name,
    ];
    final width = nativeContentWidth(context);
    return [
      if (first != null && first.error != null)
        nativeInset(width, _filterError(context, page, 0, instance, controller))
      else if (first != null)
        for (final (level, options) in _levels(first))
          nativeChips(context, [
            for (final option in options)
              (
                label: option.name,
                selected: first.selected.elementAtOrNull(level) == option,
                onTap: first.loading
                    ? null
                    : () => controller
                          .selectFilter(
                            instance,
                            page.contentKey,
                            0,
                            level,
                            option,
                          )
                          .ignore(),
              ),
          ]),
      if (conditions.isNotEmpty)
        nativeInset(
          width,
          BloomNativeText(
            conditions.join(' · '),
            style: BloomNativeTextStyle.footnote,
            secondary: true,
          ),
        ),
    ];
  }

  static List<(int, List<FilterOption>)> _levels(AppFilterView filter) => [
    if (filter.options.isNotEmpty) (0, filter.options),
    for (final (i, option) in filter.selected.indexed)
      if (option.children.isNotEmpty) (i + 1, option.children),
  ];

  BloomNativeNode _filterError(
    BuildContext context,
    AppPageView page,
    int index,
    Object instance,
    SourceAppController controller,
  ) => BloomNativeRow(
    children: [
      BloomNativeText(
        context.l10n.filterLoadFailed(page.filters[index].definition.name),
        secondary: true,
      ),
      BloomNativeSpacer(),
      BloomNativeButton(
        label: context.l10n.retry,
        style: BloomNativeButtonStyle.bordered,
        onPressed: page.waitingForOptions
            ? null
            : () => controller
                  .retryOptions(instance, index, page.contentKey)
                  .ignore(),
      ),
    ],
  );

  /// 其余筛选：系统表单，每级一个菜单。选择后立即生效。
  BloomNativeNode _filterSheet(
    BuildContext context,
    AppPageView page,
    Object instance,
    SourceAppController controller,
  ) => BloomNativeNavigation(
    title: context.l10n.filter,
    largeTitle: false,
    trailing: BloomNativeButton(
      label: context.l10n.done,
      style: BloomNativeButtonStyle.automatic,
      onPressed: () {
        _filtering = false;
        onChanged();
      },
    ),
    child: BloomNativeList(
      children: [
        for (final (index, filter) in page.filters.indexed.skip(1))
          if (_shown(filter))
            BloomNativeSection(
              key: '$index',
              children: [
                if (filter.error != null)
                  _filterError(context, page, index, instance, controller)
                else if (filter.options.isEmpty)
                  BloomNativeProgress()
                else
                  for (final (level, options) in _levels(filter))
                    BloomNativePicker(
                      key: '$level',
                      label: level == 0 ? filter.definition.name : '',
                      options: [for (final option in options) option.name],
                      selectedIndex: options
                          .indexOf(filter.selected[level])
                          .clamp(0, options.length - 1),
                      onSelected: filter.loading
                          ? null
                          : (i) => controller
                                .selectFilter(
                                  instance,
                                  page.contentKey,
                                  index,
                                  level,
                                  options[i],
                                )
                                .ignore(),
                    ),
              ],
            ),
      ],
    ),
  );
}

/// iPhone 的源应用根页：标签由系统标签栏切换，搜索在导航栏里。
class NativeSourceAppPage extends ConsumerStatefulWidget {
  const NativeSourceAppPage({
    super.key,
    required this.source,
    this.session,
    this.query = const {},
  });

  final InstalledSource source;
  final Object? session;
  final Map<String, String> query;

  @override
  ConsumerState<NativeSourceAppPage> createState() =>
      _NativeSourceAppPageState();
}

class _NativeSourceAppPageState extends ConsumerState<NativeSourceAppPage> {
  final _search = NativeSourceSearch();
  final _contents = <AppTabKey, _NativeAppContent>{};
  Timer? _banner;

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _banner = Timer.periodic(const Duration(seconds: 5), (_) {
      // 减弱动态效果或读屏时不自动翻页。
      if (ModalRoute.of(context)?.isCurrent != true ||
          MediaQuery.disableAnimationsOf(context) ||
          MediaQuery.accessibleNavigationOf(context)) {
        return;
      }
      final view = ref.read(_provider);
      final page = view.pages[view.tab];
      if (view.searching || page == null) return;
      if (_contents[view.tab]?.advance(page) ?? false) _changed();
    });
  }

  @override
  void dispose() {
    _banner?.cancel();
    super.dispose();
  }

  SourceAppControllerProvider get _provider => sourceAppControllerProvider((
    sourceId: widget.source.id,
    session: widget.session,
  ));

  @override
  Widget build(BuildContext context) {
    final source = widget.source;
    final view = ref.watch(_provider);
    final controller = ref.read(_provider.notifier);
    final settings = ref.watch(exploreSettingsProvider);
    if (settings.hasValue) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          controller.configureRoot(
            widget.query,
            settings.value?.tabOf(source.id),
          );
        }
      });
    }
    final structure = view.structure;
    final tab = view.tab;
    final current = ModalRoute.isCurrentOf(context) == true;
    if (tab != null) _reportVisibility(context, controller, tab, current);
    // 由链接打开搜索时，搜索框里也写上关键词。
    if (view.searching && view.keyword.isNotEmpty && _search.text.isEmpty) {
      _search.text = view.keyword;
    }
    final cleared = ref.watch(clearedSessionsProvider).contains(source.id);
    final canSearch = supportsSourceSearch(source.manifest!);

    void follow(Link link) => _followLink(
      context,
      source,
      view,
      controller,
      link,
      scope: (session: widget.session, hasRoot: true),
      subpage: false,
    );

    BloomNativeNode page(AppTabKey? key) {
      final selected = key == tab;
      final content = key == null ? null : view.pages[key];
      final state = key == null
          ? null
          : _contents[key] ??= _NativeAppContent(_changed);
      final searching = selected && view.searching;
      return _search.page(
        context,
        title: source.name,
        subtitle: cleared ? context.l10n.cookiesCleared : null,
        enabled: canSearch,
        searching: searching,
        keyword: view.keyword,
        onEnter: controller.enterSearch,
        onExit: () {
          _search.text = '';
          controller.exitSearch();
        },
        onSubmit: (keyword) {
          if (!view.searching) controller.enterSearch();
          controller.search(keyword).ignore();
        },
        onChanged: _changed,
        leadingItems: [
          if (!searching) ...?state?.filterButton(context, content),
        ],
        trailing: [
          nativeSourceMenu(
            context,
            ref,
            source,
            onRefresh: searching || key == null
                ? null
                : () => state!.refresh(controller, key).ignore(),
          ),
        ],
        child: searching
            ? nativeScrollPage(
                nativeSourceSearch(
                  context,
                  ref,
                  source: source,
                  keyword: view.keyword,
                  feed: view.searchFeed,
                  width: nativeContentWidth(context),
                  onLoadMore: () => controller.loadMoreSearch().ignore(),
                  onTap: (item) => openSearchItem(
                    context,
                    sourceId: source.id,
                    type: source.type,
                    item: item,
                  ),
                ),
              )
            : content == null
            ? BloomNativeProgress()
            : state!.build(
                context,
                ref,
                page: content,
                instance: key!,
                source: source,
                controller: controller,
                active: current && selected,
                onLink: follow,
              ),
      );
    }

    final keys = structure == null
        ? const <AppTabKey>[]
        : appTabKeys(structure);
    final selected = tab == null ? -1 : keys.indexOf(tab);
    return NativeRouteView(
      child: keys.length < 2 || selected < 0
          ? page(tab)
          : BloomNativeTabs(
              selectedId: '$selected',
              onSelected: (id) => controller.selectTab(keys[int.parse(id)]),
              tabs: [
                for (final (i, entry) in structure!.tabs.indexed)
                  BloomNativeTab(
                    id: '$i',
                    label: entry.title,
                    icon:
                        sfSymbolName(_tabIcon(entry.icon, selected: true)) ??
                        'square.grid.2x2',
                    child: page(keys[i]),
                  ),
              ],
            ),
    );
  }
}

/// iPhone 的源应用子页面，控制器与登记由 [_SourceAppSubpageState] 管理。
class _NativeSourceAppSubpage extends ConsumerStatefulWidget {
  const _NativeSourceAppSubpage({
    required this.title,
    required this.page,
    required this.instance,
    required this.source,
    required this.controller,
    required this.missing,
    required this.onLink,
  });

  final String title;
  final AppPageView? page;
  final Object instance;
  final InstalledSource? source;
  final SourceAppController controller;

  /// 已经登记过仍没有这一页。
  final bool missing;
  final ValueChanged<Link> onLink;

  @override
  ConsumerState<_NativeSourceAppSubpage> createState() =>
      _NativeSourceAppSubpageState();
}

class _NativeSourceAppSubpageState
    extends ConsumerState<_NativeSourceAppSubpage> {
  late final _content = _NativeAppContent(() {
    if (mounted) setState(() {});
  });

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final source = widget.source;
    return NativeRouteView(
      child: BloomNativeNavigation(
        title: widget.title,
        largeTitle: false,
        leading: nativeBackButton(context),
        toolbarItems: [
          if (_content.filterButton(context, page) case final items
              when items.isNotEmpty)
            BloomNativeToolbarGroup(
              placement: BloomNativeToolbarPlacement.trailing,
              children: items,
            ),
        ],
        child: page != null && source != null
            ? _content.build(
                context,
                ref,
                page: page,
                instance: widget.instance,
                source: source,
                controller: widget.controller,
                active: ModalRoute.isCurrentOf(context) == true,
                onLink: widget.onLink,
              )
            : widget.missing
            ? BloomNativeContentUnavailable(
                title: context.l10n.pageNotFound,
                systemImage: 'doc',
              )
            : BloomNativeProgress(),
      ),
    );
  }
}
