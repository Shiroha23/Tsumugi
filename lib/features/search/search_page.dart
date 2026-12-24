import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/history/providers.dart';
import '../../shared/image/source_image.dart';
import '../../shared/library/providers.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/fluent_selector_transition.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../common/cover_action.dart';
import '../common/search_item_card.dart';
import '../common/search_item_grid.dart';
import '../library/history_page.dart' show progressLabel;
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sourceSearchControllerProvider);
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final query = widget.initialQuery?.trim() ?? '';
      return AppPage(
        title: query.isEmpty ? '搜索' : '“$query”的搜索结果',
        fluentTitleSelector: FluentSelectorBar(
          segments: [
            for (final type in MediaType.values)
              AppSegment(value: type, label: Text(type.label)),
          ],
          selected: state.type,
          onChanged: ref.read(sourceSearchControllerProvider.notifier).setType,
        ),
        body: Padding(
          padding: const EdgeInsets.only(top: 14),
          child: FluentSelectorTransition(
            index: state.type.index,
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
              label: material ? '返回' : '关闭',
              icon: Icon(material ? Icons.arrow_back_rounded : Icons.close),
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
              message: '没有已启用的${state.type.label}源\n先在「源」›「管理」中导入并启用',
            ),
          ),
        for (final group in shown)
          _GroupSection(group: group, type: state.type, keyword: state.keyword),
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
  final MediaType type;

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
