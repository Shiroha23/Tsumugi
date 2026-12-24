import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/history/providers.dart';
import '../../shared/image/source_image.dart';
import '../../shared/library/providers.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/material_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/fluent_selector_transition.dart';
import '../../shared/widgets/skeleton.dart';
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
import 'search_controller.dart';

/// 让已打开的搜索页把焦点移回搜索框（Ctrl+K 在搜索页上再按一次时）。
abstract final class SearchFieldFocus {
  static final _requests = ValueNotifier<int>(0);

  static void request() => _requests.value++;
}

/// 全局搜索（`/search?q=`，architecture §4.7）：根导航器上的页面，从各处搜索入口进入。
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initialQuery});

  /// 从侧栏搜索框等入口带入的关键词；非空时打开即搜索。
  final String? initialQuery;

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

  @override
  void dispose() {
    SearchFieldFocus._requests.removeListener(_focusField);
    _fieldFocus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _submit() =>
      ref.read(sourceSearchControllerProvider.notifier).search(_text.text);

  Widget _materialView(SearchState state) {
    final enabled = {
      for (final s
          in ref.watch(installedSourcesProvider()).value ??
              const <InstalledSource>[])
        if (s.enabled) s.type,
    };
    final insets = materialPageInsets(context, besideRail: false);
    return AppSearchView(
      fieldKey: const ValueKey('search-field'),
      controller: _text,
      focusNode: _fieldFocus,
      autofocus: !_hasInitialQuery,
      hint: '搜索收藏和所有源',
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
                      label: Text(t?.label ?? '全部'),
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
        title: query.isEmpty ? '搜索' : '“$query”的搜索结果',
        fluentTitleSelector: FluentSelectorBar(
          segments: [
            for (final type in MediaType.values)
              AppSegment(value: type, label: Text(type.label)),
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
    return AppPage(
      title: '搜索',
      // 经 `go` 直接打开、没有可返回的页面时，关闭回到书架。
      leading: context.canPop()
          ? null
          : AppIconButton(
              label: '关闭',
              icon: const Icon(Icons.close),
              onPressed: () => context.go('/library'),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: AppTextField(
              key: const ValueKey('search-field'),
              controller: _text,
              focusNode: _fieldFocus,
              autofocus: !_hasInitialQuery,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _submit(),
              hintText: '输入关键词',
              prefix: const AppIcon(Icons.search),
              compact: true,
              suffix: AppIconButton(
                label: '搜索',
                icon: const Icon(Icons.arrow_forward),
                onPressed: _submit,
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final t in MediaType.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: AppChoiceChip(
                      label: Text(t.label),
                      selected: state.type == t,
                      onSelected: (_) => ref
                          .read(sourceSearchControllerProvider.notifier)
                          .setType(t),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(child: _Results(state: state)),
        ],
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
      return const MaterialStatusView(
        icon: Icons.search,
        title: '搜索收藏和所有源',
        description: '输入关键词后，各个源的结果会分别列出。',
        top: 96,
      );
    }
    bool empty(SourceSearchGroup g) =>
        !g.loading && g.error == null && g.page > 0 && g.items.isEmpty;
    final none = state.groups.where(empty).toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _ShelfMatches(keyword: state.keyword, type: state.type),
        if (state.groups.isEmpty)
          MaterialStatusView(
            icon: Icons.extension_off_outlined,
            title: '没有已启用的${state.type?.label ?? ''}源',
            description: '在「源」页的「源管理」里导入并启用。',
            top: 64,
          ),
        for (final group in state.groups)
          if (!empty(group))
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
              title: Text('${none.length} 个源没有结果'),
              children: [
                for (final g in none)
                  AppListTile(
                    key: ValueKey('search-group-${g.sourceId}'),
                    title: Text(g.sourceName),
                    trailing: const Text('没有结果'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.state});

  final SearchState state;

  @override
  Widget build(BuildContext context) {
    final insets = AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? fluentPageInsets(context).copyWith(top: 0)
        : EdgeInsets.zero;
    if (!state.started) {
      return Padding(
        padding: insets,
        child: const EmptyState(
          icon: Icons.search_outlined,
          message: '输入关键词，搜索收藏和所有已启用的源',
        ),
      );
    }
    // 有结果、出错或仍在加载的源在前；已加载完且没有结果的源折叠到末尾一行。
    bool empty(SourceSearchGroup g) =>
        !g.loading && g.error == null && g.page > 0 && g.items.isEmpty;
    final shown = [
      for (final g in state.groups)
        if (!empty(g)) g,
    ];
    final none = [
      for (final g in state.groups)
        if (empty(g)) g,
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
              message: '没有已启用的${state.type?.label ?? ''}源\n先在「源」›「管理」中导入并启用',
            ),
          ),
        for (final group in shown)
          _GroupSection(group: group, type: group.type, keyword: state.keyword),
        if (none.isNotEmpty)
          AppExpansionTile(
            key: const ValueKey('search-no-results'),
            title: Text('${none.length} 个源没有结果'),
            shape: const Border(),
            children: [
              for (final g in none)
                AppListTile(
                  key: ValueKey('search-group-${g.sourceId}'),
                  dense: true,
                  title: Text(g.sourceName),
                  trailing: const Text('没有结果'),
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
    final theme = Theme.of(context);
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return Column(
        key: const ValueKey('search-shelf'),
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          const FluentSectionHeading('收藏中'),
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
            const AppGroupTitle(
              '收藏中',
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
    return Column(
      key: const ValueKey('search-shelf'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            '收藏中（${matches.length}）',
            style: theme.textTheme.titleSmall,
          ),
        ),
        for (final entry in matches) _ShelfMatchTile(entry: entry),
        const AppDivider(height: 1),
      ],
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
          width: 42,
          child: CoverImage(
            sourceId: item.sourceId,
            url: item.cover,
            headers: item.coverHeaders,
          ),
        ),
        title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            item.mediaType.label,
            if (progress != null) progressLabel(progress),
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
                child: const Text('继续'),
              ),
        onPressed: () => openFromLibrary(context, ref, item),
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      final page = progress?.page;
      final count = progress?.pageCount;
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
        subtitle: [
          item.mediaType.label,
          if (progress != null)
            page != null && count != null && count > 0
                ? '${progress.unitTitle} · ${((page + 1) / count * 100).clamp(0, 100).round()}%'
                : fluentHistoryProgressLabel(progress),
        ].join(' · '),
        trailing: progress == null
            ? null
            : AppButton(
                variant: AppButtonVariant.secondary,
                onPressed: () =>
                    openFromLibrary(context, ref, item, progress: progress),
                child: const Text('继续'),
              ),
        onTap: () => openFromLibrary(context, ref, item),
      );
    }
    return AppListTile(
      key: ValueKey('search-shelf-${item.sourceId}-${item.itemId}'),
      leading: SizedBox(
        width: 36,
        child: CoverImage(
          sourceId: item.sourceId,
          url: item.cover,
          headers: item.coverHeaders,
        ),
      ),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: progress == null ? null : Text(progressLabel(progress)),
      onTap: () => openFromLibrary(context, ref, item),
      trailing: progress == null
          ? null
          : AppButton(
              variant: AppButtonVariant.text,
              onPressed: () =>
                  openFromLibrary(context, ref, item, progress: progress),
              child: const Text('继续'),
            ),
    );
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
    final theme = Theme.of(context);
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
                      child: const Text('查看全部'),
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
            actionLabel: group.items.isEmpty ? null : '全部',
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
    return Column(
      key: ValueKey('search-group-${group.sourceId}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  group.sourceName,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              if (error != null && group.items.isEmpty && !group.loading)
                AppIcon(
                  Icons.error_outline,
                  size: 18,
                  color: theme.colorScheme.error,
                ),
              if (group.loading && group.items.isEmpty)
                const AppButton(
                  variant: AppButtonVariant.text,
                  onPressed: null,
                  child: SkeletonLine(width: 40),
                )
              else if (group.items.isNotEmpty)
                AppButton(
                  variant: AppButtonVariant.text,
                  key: ValueKey('search-all-${group.sourceId}'),
                  onPressed: () => context.push(
                    SourceHomeRoutes.path(group.sourceId, search: keyword),
                  ),
                  child: const Text('全部 ›'),
                ),
            ],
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
        const SizedBox(height: 8),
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

  static const _gap = 8.0;
  static const _padding = 16.0;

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
          );
    if (compact) {
      final width = shape == CoverShape.landscape ? 200.0 : 104.0;
      return SizedBox(
        height:
            width / shape.aspectRatio +
            SearchItemCard.titleGapOf(context) +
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
                    ),
            ),
          );
        },
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _material(context);
    }
    final compact = WindowClass.of(context) == WindowClass.compact;
    final cardWidth = shape == CoverShape.landscape
        ? (compact ? 176.0 : 224.0)
        : (compact ? 104.0 : 132.0);
    final height =
        cardWidth / shape.aspectRatio +
        SearchItemCard.titleGap +
        SearchItemCard.titleHeight(context);
    final itemCount = items.isEmpty ? 8 : items.length;
    Widget card(int index) => SizedBox(
      width: cardWidth,
      child: items.isEmpty
          ? SearchItemCardSkeleton(shape: shape)
          : SearchItemCard(
              sourceId: sourceId,
              item: items[index],
              type: type,
              shape: shape,
            ),
    );

    if (compact) {
      return SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: _padding),
          itemCount: itemCount,
          separatorBuilder: (_, _) => const SizedBox(width: _gap),
          itemBuilder: (_, i) => card(i),
        ),
      );
    }
    // 一行网格：放得下几张就显示几张，其余经「全部 ›」查看。
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - 2 * _padding;
        final columns = ((width + _gap) / (cardWidth + _gap)).floor().clamp(
          1,
          itemCount,
        );
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: _padding),
          child: SizedBox(
            height: height,
            child: Row(
              spacing: _gap,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (var i = 0; i < columns; i++) card(i)],
            ),
          ),
        );
      },
    );
  }
}
