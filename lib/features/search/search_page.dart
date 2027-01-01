import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/history/providers.dart';
import '../../shared/image/source_image.dart';
import '../../shared/library/providers.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/cupertino_layout.dart';
import '../../shared/ui/cupertino_large_title.dart';
import '../../shared/ui/cupertino_scroll_edge.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/cupertino_search_bar.dart';
import '../../shared/ui/cupertino_search_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/material_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/app_route_page.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/fluent_selector_transition.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../../sources/registry/providers.dart';
import '../common/cover_action.dart';
import '../common/search_item_card.dart';
import '../common/search_item_grid.dart';
import '../library/history_page.dart'
    show fluentHistoryProgressLabel, progressLabel;
import '../library/open_item.dart';
import '../source_home/source_home_routes.dart';
import '../sources/labels.dart';
import '../sources/sources_page.dart';
import 'search_controller.dart';
import '../../l10n/l10n.dart';

/// 让已打开的搜索页把焦点移回搜索框（Ctrl+K 在搜索页上再按一次时）。
abstract final class SearchFieldFocus {
  static final _requests = ValueNotifier<int>(0);

  static void request() => _requests.value++;
}

/// 全局搜索（`/search?q=`，architecture §4.7）：根导航器上的页面，从各处搜索入口进入。
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initialQuery, this.tab = false});

  /// 从侧栏搜索框等入口带入的关键词；非空时打开即搜索。
  final String? initialQuery;

  /// iPhone 标签栏里的那一页：不自动弹出键盘（会盖住标签栏），也没有「关闭」。
  final bool tab;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final _text = TextEditingController(
    text: widget.initialQuery?.trim() ?? '',
  );

  late final bool _hasInitialQuery = _text.text.isNotEmpty;

  final _fieldFocus = FocusNode(debugLabel: 'search-field');

  void _focusField() {
    // 留在后面的搜索页（切走的标签）不抢焦点。
    if (!TickerMode.getValuesNotifier(context).value.enabled) return;
    _fieldFocus.requestFocus();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
  }

  @override
  void initState() {
    super.initState();
    SearchFieldFocus._requests.addListener(_focusField);
    if (_hasInitialQuery) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit();
      });
    }
  }

  /// 已打开的搜索页换关键词时可能沿用同一个页面，[initState] 不会再执行。
  @override
  void didUpdateWidget(SearchPage old) {
    super.didUpdateWidget(old);
    final query = widget.initialQuery?.trim() ?? '';
    if (query.isEmpty || query == old.initialQuery?.trim()) return;
    _text.text = query;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _submit();
    });
  }

  @override
  void dispose() {
    SearchFieldFocus._requests.removeListener(_focusField);
    _fieldFocus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _submit() =>
      ref.read(sourceSearchControllerProvider.notifier).search(_text.text);

  /// 有已启用源的类型。
  Set<MediaType> _enabledTypes() => {
    for (final s
        in ref.watch(installedSourcesProvider()).value ??
            const <InstalledSource>[])
      if (s.enabled) s.type,
  };

  Widget _materialView(SearchState state) {
    final enabled = _enabledTypes();
    final insets = materialPageInsets(context, besideRail: false);
    return AppSearchView(
      fieldKey: const ValueKey('search-field'),
      controller: _text,
      focusNode: _fieldFocus,
      autofocus: !_hasInitialQuery,
      hint: context.l10n.searchLibraryAndSources,
      onSubmitted: _submit,
      // 经 `go` 直接打开、没有可返回的页面时回到书架。
      onBack: () => context.canPop() ? context.pop() : context.go('/library'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 只列有已启用源的类型；只有一种时不用筛选。
          if (enabled.length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: insets.copyWith(top: 4),
              child: Row(
                spacing: 8,
                children: [
                  for (final t in [
                    null,
                    ...MediaType.values.where(enabled.contains),
                  ])
                    AppChoiceChip(
                      label: Text(t?.label(context.l10n) ?? context.l10n.all),
                      selected: state.type == t,
                      onSelected: (_) => ref
                          .read(sourceSearchControllerProvider.notifier)
                          .setType(t),
                    ),
                ],
              ),
            ),
          Expanded(child: _MaterialResults(state: state)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sourceSearchControllerProvider);
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _materialView(state);
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final query = widget.initialQuery?.trim() ?? '';
      return AppPage(
        title: query.isEmpty
            ? context.l10n.search
            : context.l10n.searchResultsFor(query),
        fluentTitleSelector: FluentSelectorBar(
          segments: [
            for (final type in MediaType.values)
              AppSegment(value: type, label: Text(type.label(context.l10n))),
          ],
          selected: state.type ?? MediaType.comic,
          onChanged: ref.read(sourceSearchControllerProvider.notifier).setType,
        ),
        body: Padding(
          padding: const EdgeInsets.only(top: 14),
          child: FluentSelectorTransition(
            index: (state.type ?? MediaType.comic).index,
            child: _Results(state: state),
          ),
        ),
      );
    }
    return _cupertinoView(state);
  }

  /// iOS（ios.md §5.2）。
  Widget _cupertinoView(SearchState state) {
    final enabled = _enabledTypes();
    final insets = cupertinoPageInsets(context);
    final search = ref.read(sourceSearchControllerProvider.notifier);
    // 只列有已启用源的类型；只有一种时不用筛选。
    final types = enabled.length > 1
        ? Padding(
            padding: insets.copyWith(top: 6),
            child: cupertinoSegmentedWidth(
              context,
              AppSegmented<Object>(
                segments: [
                  AppSegment(
                    value: context.l10n.all,
                    label: Text(context.l10n.all),
                  ),
                  for (final t in MediaType.values.where(enabled.contains))
                    AppSegment(value: t, label: Text(t.label(context.l10n))),
                ],
                selected: state.type ?? context.l10n.all,
                onChanged: (value) =>
                    search.setType(value is MediaType ? value : null),
              ),
            ),
          )
        : null;
    // 横屏手机没有大标题，用下面的普通页面。
    if (widget.tab &&
        CupertinoPadScope.of(context) == null &&
        CupertinoLargeTitlePage.fits(context)) {
      return CupertinoSearchScaffold(
        title: context.l10n.search,
        hintText: context.l10n.searchLibraryAndSources,
        controller: _text,
        focusNode: _fieldFocus,
        onSubmitted: _submit,
        onCancel: search.clear,
        canLeave: () =>
            _text.text.isEmpty &&
            !ref.read(sourceSearchControllerProvider).started,
        slivers: [
          if (types != null) SliverToBoxAdapter(child: types),
          _CupertinoResults(state: state, sliver: true),
        ],
      );
    }
    return AppPage(
      title: context.l10n.search,
      underBar: true,
      ownEdges: true,
      // 经 `go` 直接打开、没有可返回的页面时，关闭回到书架。
      // iPad 的侧边栏与标签栏一直都在，不用关闭。
      sidebarRoot: true,
      leading:
          widget.tab ||
              context.canPop() ||
              CupertinoPadScope.of(context) != null
          ? null
          : AppIconButton(
              label: context.l10n.close,
              icon: const Icon(Icons.close_rounded),
              onPressed: () => context.go('/library'),
            ),
      body: CupertinoBarHeader(
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: insets,
              child: CupertinoSearchBar(
                key: const ValueKey('search-field'),
                controller: _text,
                focusNode: _fieldFocus,
                autofocus: !_hasInitialQuery && !widget.tab,
                onSubmitted: (_) => _submit(),
                onCancel: search.clear,
                hintText: context.l10n.searchLibraryAndSources,
              ),
            ),
            ?types,
          ],
        ),
        body: _CupertinoResults(state: state),
      ),
    );
  }
}

/// 已加载完且没有结果的源折叠到末尾一行。
bool _isEmptyGroup(SourceSearchGroup g) =>
    !g.loading && g.error == null && g.page > 0 && g.items.isEmpty;

class _CupertinoResults extends StatefulWidget {
  const _CupertinoResults({required this.state, this.sliver = false});

  final SearchState state;

  /// 放在外面的滚动视图里，不自带滚动。
  final bool sliver;

  @override
  State<_CupertinoResults> createState() => _CupertinoResultsState();
}

class _CupertinoResultsState extends State<_CupertinoResults> {
  bool _expanded = false;

  @override
  void didUpdateWidget(_CupertinoResults old) {
    super.didUpdateWidget(old);
    if (old.state.keyword != widget.state.keyword) _expanded = false;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final insets = cupertinoPageInsets(context);
    if (!state.started) {
      final empty = CupertinoStatusView(
        icon: Icons.search_rounded,
        title: context.l10n.searchLibraryAndSources,
        description: context.l10n.searchHintLong,
        top: 96,
      );
      return widget.sliver
          ? SliverToBoxAdapter(child: empty)
          : CupertinoBelowBar(child: empty);
    }
    final none = state.groups.where(_isEmptyGroup).toList();
    final padding = EdgeInsets.only(
      top: 4,
      bottom: 24 + MediaQuery.paddingOf(context).bottom,
    );
    final children = [
      _ShelfMatches(keyword: state.keyword, type: state.type),
      if (state.groups.isEmpty)
        CupertinoStatusView(
          icon: Icons.extension_off_outlined,
          title: switch (state.type) {
            null => context.l10n.noEnabledSourcesAny,
            final type => context.l10n.noEnabledSourcesOfType(
              type.label(context.l10n),
            ),
          },
          description: context.l10n.noEnabledSourcesHint,
          primary: CupertinoActionButton(
            style: CupertinoActionStyle.prominent,
            label: context.l10n.openSourceManager,
            // 在搜索里推入，不切换到「源」标签。
            onPressed: () => Navigator.of(context).push(
              AppPageRoute<void>.imperative(
                builder: (_) => const SourcesPage(),
              ),
            ),
          ),
          inline: true,
          top: 64,
        ),
      for (final group in state.groups)
        if (!_isEmptyGroup(group))
          _GroupSection(group: group, type: group.type, keyword: state.keyword),
      if (none.isNotEmpty) ...[
        Padding(
          padding: insets.copyWith(top: 4),
          child: _NoResultsToggle(
            key: const ValueKey('search-no-results'),
            count: none.length,
            expanded: _expanded,
            onTap: () => setState(() => _expanded = !_expanded),
          ),
        ),
        if (_expanded)
          Padding(
            padding: insets,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                for (final g in none)
                  Text(
                    g.sourceName,
                    key: ValueKey('search-group-${g.sourceId}'),
                    style: AppTypography.of(context).body,
                  ),
              ],
            ),
          ),
      ],
    ];
    if (widget.sliver) {
      return SliverPadding(
        padding: padding,
        sliver: SliverList.list(children: children),
      );
    }
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: padding + EdgeInsets.only(top: CupertinoBarInset.of(context)),
      children: children,
    );
  }
}

/// 「N 个源没有结果」：点开列出源名。
class _NoResultsToggle extends StatelessWidget {
  const _NoResultsToggle({
    super.key,
    required this.count,
    required this.expanded,
    required this.onTap,
  });

  final int count;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.of(context).textSecondary;
    return Semantics(
      button: true,
      expanded: expanded,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.sourcesNoResult(count),
                  style: AppTypography.of(context).body.copyWith(color: color),
                ),
              ),
              Icon(
                expanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 20,
                color: color,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 安卓的结果列表（android.md §5.2、画板 A1-2）。没有分组的源不显示类型芯片以外的内容。
class _MaterialResults extends StatelessWidget {
  const _MaterialResults({required this.state});

  final SearchState state;

  @override
  Widget build(BuildContext context) {
    final insets = materialPageInsets(context, besideRail: false);
    if (!state.started) {
      return MaterialStatusView(
        icon: Icons.search,
        title: context.l10n.searchLibraryAndSources,
        description: context.l10n.searchHintLong,
        top: 96,
      );
    }
    final none = state.groups.where(_isEmptyGroup).toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _ShelfMatches(keyword: state.keyword, type: state.type),
        if (state.groups.isEmpty)
          MaterialStatusView(
            icon: Icons.extension_off_outlined,
            title: switch (state.type) {
              null => context.l10n.noEnabledSourcesAny,
              final type => context.l10n.noEnabledSourcesOfType(
                type.label(context.l10n),
              ),
            },
            description: context.l10n.noEnabledSourcesHintManage,
            top: 64,
          ),
        for (final group in state.groups)
          if (!_isEmptyGroup(group))
            _GroupSection(
              group: group,
              type: group.type,
              keyword: state.keyword,
            ),
        if (none.isNotEmpty)
          Padding(
            padding: insets.copyWith(top: 16),
            child: AppExpansionTile(
              key: const ValueKey('search-no-results'),
              card: true,
              title: Text(context.l10n.sourcesNoResult(none.length)),
              children: [
                for (final g in none)
                  AppListTile(
                    key: ValueKey('search-group-${g.sourceId}'),
                    title: Text(g.sourceName),
                    trailing: Text(context.l10n.noResults),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Windows 的结果列表。
class _Results extends StatelessWidget {
  const _Results({required this.state});

  final SearchState state;

  @override
  Widget build(BuildContext context) {
    final insets = fluentPageInsets(context).copyWith(top: 0);
    if (!state.started) {
      return Padding(
        padding: insets,
        child: EmptyState(
          icon: Icons.search_outlined,
          message: context.l10n.searchHintAll,
        ),
      );
    }
    // 有结果、出错或仍在加载的源在前；已加载完且没有结果的源折叠到末尾一行。
    final shown = [
      for (final g in state.groups)
        if (!_isEmptyGroup(g)) g,
    ];
    final none = [
      for (final g in state.groups)
        if (_isEmptyGroup(g)) g,
    ];
    return ListView(
      padding: insets.copyWith(bottom: 24),
      children: [
        _ShelfMatches(keyword: state.keyword, type: state.type),
        if (state.groups.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: EmptyState(
              icon: Icons.extension_off_outlined,
              message: switch (state.type) {
                null => context.l10n.noEnabledSourcesAnyHint,
                final type => context.l10n.noEnabledSourcesOfTypeHint(
                  type.label(context.l10n),
                ),
              },
            ),
          ),
        for (final group in shown)
          _GroupSection(group: group, type: group.type, keyword: state.keyword),
        if (none.isNotEmpty)
          AppExpansionTile(
            key: const ValueKey('search-no-results'),
            title: Text(context.l10n.sourcesNoResult(none.length)),
            shape: const Border(),
            children: [
              for (final g in none)
                AppListTile(
                  key: ValueKey('search-group-${g.sourceId}'),
                  dense: true,
                  title: Text(g.sourceName),
                  trailing: Text(context.l10n.noResults),
                ),
            ],
          ),
      ],
    );
  }
}

/// 「书架中」：书架里标题包含关键词的条目（本地匹配，不发请求），每项可从进度继续。
class _ShelfMatches extends ConsumerWidget {
  const _ShelfMatches({required this.keyword, required this.type});

  final String keyword;
  final MediaType? type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needle = keyword.toLowerCase();
    final matches = [
      for (final e
          in ref.watch(libraryEntriesProvider(type: type)).value ??
              const <LibraryEntry>[])
        if (e.item.title.toLowerCase().contains(needle)) e,
    ];
    if (matches.isEmpty) return const SizedBox.shrink();
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return Column(
        key: const ValueKey('search-shelf'),
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          FluentSectionHeading(context.l10n.inLibrarySection),
          for (final entry in matches)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: _ShelfMatchTile(entry: entry),
            ),
          const SizedBox(height: 12),
        ],
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return Padding(
        key: const ValueKey('search-shelf'),
        padding: materialPageInsets(context, besideRail: false),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppGroupTitle(
              context.l10n.inLibrarySection,
              padding: EdgeInsets.fromLTRB(4, 8, 4, 10),
            ),
            for (final (i, entry) in matches.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              _ShelfMatchTile(entry: entry),
            ],
          ],
        ),
      );
    }
    return Padding(
      key: const ValueKey('search-shelf'),
      padding: cupertinoPageInsets(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CupertinoSectionHeader(title: context.l10n.inLibrarySection),
          for (final (i, entry) in matches.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            _ShelfMatchTile(entry: entry),
          ],
        ],
      ),
    );
  }
}

class _ShelfMatchTile extends ConsumerWidget {
  const _ShelfMatchTile({required this.entry});

  final LibraryEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = entry.item;
    final progress = ref
        .watch(itemProgressProvider(item.sourceId, item.itemId))
        .value;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return FluentCardRow(
        key: ValueKey('search-shelf-${item.sourceId}-${item.itemId}'),
        height: 78,
        radius: 8,
        contentCard: true,
        leading: SizedBox(
          width: 56,
          child: CoverImage(
            aspectRatio: 1,
            sourceId: item.sourceId,
            url: item.cover,
            headers: item.coverHeaders,
          ),
        ),
        title: TruncationTooltip(
          message: item.title,
          child: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        subtitle: Text(
          [
            item.mediaType.label(context.l10n),
            if (progress != null) progressLabel(progress, context.l10n),
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: progress == null
            ? null
            : AppButton(
                variant: AppButtonVariant.secondary,
                onPressed: () =>
                    openFromLibrary(context, ref, item, progress: progress),
                child: Text(context.l10n.resume),
              ),
        onPressed: () => openFromLibrary(context, ref, item),
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return AppCardRow(
        key: ValueKey('search-shelf-${item.sourceId}-${item.itemId}'),
        leading: CoverImage(
          width: 40,
          borderRadius: BorderRadius.circular(8),
          sourceId: item.sourceId,
          url: item.cover,
          headers: item.coverHeaders,
        ),
        title: item.title,
        subtitle: _mobileSubtitle(context, progress),
        trailing: progress == null
            ? null
            : AppButton(
                variant: AppButtonVariant.secondary,
                onPressed: () =>
                    openFromLibrary(context, ref, item, progress: progress),
                child: Text(context.l10n.resume),
              ),
        onTap: () => openFromLibrary(context, ref, item),
      );
    }
    return CupertinoCard(
      child: CupertinoGroupRow(
        key: ValueKey('search-shelf-${item.sourceId}-${item.itemId}'),
        minHeight: 76,
        inset: 10,
        trailingInset: 10,
        leading: CoverImage(
          width: 56,
          aspectRatio: 1,
          borderRadius: BorderRadius.circular(6),
          sourceId: item.sourceId,
          url: item.cover,
          headers: item.coverHeaders,
        ),
        title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          _mobileSubtitle(context, progress),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: progress == null
            ? null
            : CupertinoActionButton(
                style: CupertinoActionStyle.tinted,
                label: context.l10n.resume,
                onPressed: () =>
                    openFromLibrary(context, ref, item, progress: progress),
              ),
        onTap: () => openFromLibrary(context, ref, item),
      ),
    );
  }

  /// 「小说 · 第 3 章 · 72%」。
  String _mobileSubtitle(BuildContext context, ItemProgress? progress) {
    final page = progress?.page;
    final count = progress?.pageCount;
    return [
      entry.item.mediaType.label(context.l10n),
      if (progress != null)
        page != null && count != null && count > 0
            ? '${progress.unitTitle} · ${((page + 1) / count * 100).clamp(0, 100).round()}%'
            : fluentHistoryProgressLabel(progress, context.l10n),
    ].join(' · ');
  }
}

/// 一个源的结果：封面卡片，窄屏横向一行、其他宽度为一行网格；「全部 ›」进入该源的源内搜索继续翻页。
class _GroupSection extends ConsumerWidget {
  const _GroupSection({
    required this.group,
    required this.type,
    required this.keyword,
  });

  final SourceSearchGroup group;
  final MediaType type;
  final String keyword;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = group.error;
    final shape = watchCoverShape(ref, group.sourceId);
    void retry() => ref
        .read(sourceSearchControllerProvider.notifier)
        .loadMore(group.sourceId);

    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return Padding(
        key: ValueKey('search-group-${group.sourceId}'),
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            FluentSectionHeading(
              group.sourceName,
              action: group.items.isEmpty
                  ? null
                  : AppButton(
                      variant: AppButtonVariant.text,
                      key: ValueKey('search-all-${group.sourceId}'),
                      onPressed: () => context.push(
                        SourceHomeRoutes.path(group.sourceId, search: keyword),
                      ),
                      child: Text(context.l10n.viewAll),
                    ),
            ),
            if (group.loading || group.items.isNotEmpty)
              _CardRow(
                sourceId: group.sourceId,
                items: group.items,
                type: type,
                shape: shape,
              ),
            if (error != null)
              SourceErrorView(
                error: error,
                sourceId: group.sourceId,
                onRetry: retry,
                compact: true,
              ),
          ],
        ),
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      final insets = materialPageInsets(context, besideRail: false);
      return Column(
        key: ValueKey('search-group-${group.sourceId}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 6),
          AppSectionHeader(
            title: group.sourceName,
            insets: insets + const EdgeInsets.symmetric(horizontal: 4),
            actionKey: ValueKey('search-all-${group.sourceId}'),
            actionLabel: group.items.isEmpty ? null : context.l10n.all,
            onAction: () => context.push(
              SourceHomeRoutes.path(group.sourceId, search: keyword),
            ),
          ),
          if (group.loading || group.items.isNotEmpty)
            _CardRow(
              sourceId: group.sourceId,
              items: group.items,
              type: type,
              shape: shape,
            ),
          if (error != null)
            Padding(
              padding: EdgeInsets.only(
                top: group.items.isEmpty ? 0 : 10,
                left: insets.left - 16,
                right: insets.right - 16,
              ),
              child: SourceErrorView(
                error: error,
                sourceId: group.sourceId,
                onRetry: retry,
                compact: true,
              ),
            ),
        ],
      );
    }
    final insets = cupertinoPageInsets(context);
    return Column(
      key: ValueKey('search-group-${group.sourceId}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Padding(
          padding: insets,
          child: CupertinoSectionHeader(
            title: group.sourceName,
            actionKey: ValueKey('search-all-${group.sourceId}'),
            actionLabel: group.items.isEmpty ? null : context.l10n.all,
            onAction: () => context.push(
              SourceHomeRoutes.path(group.sourceId, search: keyword),
            ),
          ),
        ),
        if (group.loading || group.items.isNotEmpty)
          _CardRow(
            sourceId: group.sourceId,
            items: group.items,
            type: type,
            shape: shape,
          ),
        if (error != null)
          Padding(
            padding: insets.copyWith(top: group.items.isEmpty ? 0 : 12),
            child: SourceErrorView(
              error: error,
              sourceId: group.sourceId,
              onRetry: retry,
              compact: true,
            ),
          ),
      ],
    );
  }
}

class _CardRow extends StatelessWidget {
  const _CardRow({
    required this.sourceId,
    required this.items,
    required this.type,
    required this.shape,
  });

  final String sourceId;
  final List<SearchItem> items;
  final MediaType type;
  final CoverShape shape;

  /// 手机：封面宽 104（横版 200）、间距 10 的横滑一行；更宽时为一行网格，
  /// 列宽与封面网格相同，其余经「全部」查看。
  Widget _material(BuildContext context) {
    final compact = WindowClass.of(context) == WindowClass.compact;
    final insets = materialPageInsets(context, besideRail: false);
    Widget card(int i) => items.isEmpty
        ? SearchItemCardSkeleton(shape: shape)
        : SearchItemCard(
            sourceId: sourceId,
            item: items[i],
            type: type,
            shape: shape,
            blurFill: true,
          );
    if (compact) {
      final width = shape == CoverShape.landscape ? 200.0 : 104.0;
      return SizedBox(
        height:
            width / shape.aspectRatio +
            SearchItemCard.titleGap +
            SearchItemCard.titleHeight(context),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: insets,
          itemCount: items.isEmpty ? 4 : items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, i) => SizedBox(width: width, child: card(i)),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final grid = materialCoverGrid(
          context,
          constraints.maxWidth - insets.horizontal,
          shape: shape,
        );
        final columns = grid.crossAxisCount;
        return SizedBox(
          height: grid.mainAxisExtent,
          child: GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            padding: insets,
            gridDelegate: grid,
            itemCount: items.isEmpty ? columns : items.length.clamp(0, columns),
            itemBuilder: (_, i) => card(i),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final grid = fluentCoverGrid(
            context,
            constraints.maxWidth,
            shape: shape,
          );
          final count = items.isEmpty
              ? grid.crossAxisCount
              : items.length.clamp(0, grid.crossAxisCount);
          return SizedBox(
            height: grid.mainAxisExtent,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: grid,
              itemCount: count,
              itemBuilder: (context, index) => items.isEmpty
                  ? SearchItemCardSkeleton(shape: shape)
                  : SearchItemCard(
                      sourceId: sourceId,
                      item: items[index],
                      type: type,
                      shape: shape,
                      blurFill: true,
                    ),
            ),
          );
        },
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _material(context);
    }
    return _cupertino(context);
  }

  /// 手机：封面宽 104（横版 200）、间距 12；iPad 的列宽与封面网格相同。
  /// 都是横滑一行，全部条目都能滑到。
  Widget _cupertino(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final insets = cupertinoPageInsets(context);
      final compact = WindowClass.of(context) == WindowClass.compact;
      final double cardWidth;
      final double gap;
      if (compact) {
        cardWidth = shape == CoverShape.landscape ? 200 : 104;
        gap = 12;
      } else {
        final width = constraints.maxWidth - insets.horizontal;
        final grid = cupertinoCoverGrid(context, width, shape: shape);
        gap = grid.crossAxisSpacing;
        cardWidth = gridColumnWidth(width, grid.crossAxisCount, gap);
      }
      return SizedBox(
        height:
            cardWidth / shape.aspectRatio +
            SearchItemCard.titleGap +
            SearchItemCard.titleHeight(context),
        child: CupertinoPadBleed(
          builder: (context, bleed) => ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: insets.copyWith(left: insets.left + bleed),
            itemCount: items.isEmpty ? (compact ? 3 : 8) : items.length,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (_, i) => SizedBox(
              width: cardWidth,
              child: items.isEmpty
                  ? SearchItemCardSkeleton(shape: shape)
                  : SearchItemCard(
                      sourceId: sourceId,
                      item: items[i],
                      type: type,
                      shape: shape,
                      blurFill: true,
                    ),
            ),
          ),
        ),
      );
    },
  );
}
