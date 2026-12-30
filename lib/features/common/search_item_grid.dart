import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoActivityIndicator, CupertinoSliverRefreshControl;
import 'package:material_ui/material_ui.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/cupertino_layout.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/material_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/ui/cupertino_scroll_edge.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import 'paged_feed.dart';
import 'search_item_card.dart';
import 'search_item_tile.dart';
import '../../l10n/l10n.dart';

/// 可自动翻页的封面网格。隐藏时保留滚动位置，暂停自动翻页。
class SearchItemGrid extends SearchItemFeed {
  const SearchItemGrid({
    super.key,
    required super.sourceId,
    required super.type,
    required super.feed,
    required super.onLoadMore,
    super.active,
    super.emptyMessage,
    super.onItemTap,
    super.header,
    super.waiting,
    super.contentInsets,
    super.shape,
    super.onRefresh,
  });
}

class SearchItemList extends SearchItemFeed {
  const SearchItemList({
    super.key,
    required super.sourceId,
    required super.type,
    required super.feed,
    required super.onLoadMore,
    super.active,
    super.emptyMessage,
    super.onItemTap,
    super.header,
    super.waiting,
    super.contentInsets,
    super.onRefresh,
  }) : super(list: true);
}

abstract class SearchItemFeed extends StatefulWidget {
  const SearchItemFeed({
    super.key,
    required this.sourceId,
    required this.type,
    required this.feed,
    required this.onLoadMore,
    this.active = true,
    this.emptyMessage,
    this.onItemTap,
    this.header,
    this.list = false,
    this.waiting = false,
    this.contentInsets = EdgeInsets.zero,
    this.shape = CoverShape.portrait,
    this.onRefresh,
  });

  final String sourceId;
  final MediaType type;
  final PagedFeed feed;
  final VoidCallback onLoadMore;
  final bool active;

  /// 没有条目时的说明，缺省为「这个分类暂时没有内容」。
  final String? emptyMessage;
  final ValueChanged<SearchItem>? onItemTap;
  final bool list;
  final Widget? header;
  final bool waiting;

  /// 放在滚动区域里面的左右内边距，滚动条仍贴视口边缘（docs/design/windows.md §7「滚动」）。
  final EdgeInsets contentInsets;

  /// 网格的封面比例；列表不用。
  final CoverShape shape;

  /// iOS 的下拉刷新；其他平台由外层的 [AppRefreshIndicator] 处理。
  final RefreshCallback? onRefresh;

  @override
  State<SearchItemFeed> createState() => _SearchItemFeedState();
}

class _SearchItemFeedState extends State<SearchItemFeed> {
  late final _scroll = ScrollController(keepScrollOffset: false)
    ..addListener(_checkExtent);
  bool _checkScheduled = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _checkExtent() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted || !widget.active || !_scroll.hasClients) return;
      final feed = widget.feed;
      final position = _scroll.position;
      if (feed.hasMore &&
          !feed.loading &&
          !widget.waiting &&
          feed.error == null &&
          position.hasContentDimensions &&
          position.extentAfter < position.viewportDimension) {
        widget.onLoadMore();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final feed = widget.feed;
    final error = feed.error;
    final loading = feed.loading || widget.waiting;
    final initialLoading = feed.items.isEmpty && loading;
    Widget? placeholder;
    if (feed.items.isEmpty && !initialLoading) {
      if (error != null) {
        placeholder = SourceErrorView(
          error: error,
          sourceId: widget.sourceId,
          onRetry: widget.onLoadMore,
        );
      } else if (!feed.hasMore) {
        placeholder = EmptyState(
          icon: Icons.inbox_outlined,
          message: widget.emptyMessage ?? context.l10n.categoryEmpty,
        );
      }
    }

    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    final insets = widget.contentInsets;
    if (!material && widget.header == null && placeholder != null) {
      return CupertinoBelowBar(
        child: Padding(padding: insets, child: placeholder),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // 内容不足一屏、追加新页或窗口缩放时，即使没有滚动也要检查。
        _checkExtent();
        VoidCallback? tap(SearchItem item) {
          final onItemTap = widget.onItemTap;
          return onItemTap == null ? null : () => onItemTap(item);
        }

        return CustomScrollView(
          controller: _scroll,
          physics: widget.onRefresh != null
              ? cupertinoRefreshPhysics
              : !material && widget.header == null
              ? null
              : const AlwaysScrollableScrollPhysics(),
          slivers: [
            const SliverBarInset(),
            if (widget.onRefresh case final onRefresh?)
              CupertinoSliverRefreshControl(onRefresh: onRefresh),
            for (final sliver in <Widget>[
              if (widget.header case final header?)
                SliverToBoxAdapter(child: header),
              if (placeholder != null)
                SliverFillRemaining(hasScrollBody: false, child: placeholder)
              else if (widget.list && cupertino)
                SliverPadding(
                  padding: EdgeInsets.only(
                    bottom: loading || error != null
                        ? 0
                        : searchItemGridInsets(context).bottom,
                  ),
                  sliver: initialLoading
                      ? CupertinoSliverPlainList(
                          itemCount: 8,
                          itemBuilder: (_, _) => const SearchItemRowSkeleton(),
                        )
                      : CupertinoSliverPlainList(
                          itemCount: feed.items.length,
                          itemBuilder: (_, i) => SearchItemTile(
                            sourceId: widget.sourceId,
                            type: widget.type,
                            item: feed.items[i],
                            onTap: tap(feed.items[i]),
                          ),
                        ),
                )
              else if (widget.list)
                SliverList.builder(
                  itemCount:
                      feed.items.length +
                      (loading ? (initialLoading ? 8 : 1) : 0),
                  itemBuilder: (context, i) => i >= feed.items.length
                      ? searchItemTileSkeleton
                      : SearchItemTile(
                          sourceId: widget.sourceId,
                          type: widget.type,
                          item: feed.items[i],
                          onTap: tap(feed.items[i]),
                        ),
                )
              else
                SliverPadding(
                  padding: searchItemGridInsets(context),
                  sliver: _gridSliver(
                    context,
                    constraints.maxWidth - insets.horizontal,
                    loading,
                    tap,
                  ),
                ),
              if (cupertino && widget.list && loading && !initialLoading)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: CupertinoActivityIndicator(),
                  ),
                ),
              if (placeholder == null && !loading && error != null)
                SliverPadding(
                  padding: cupertino
                      ? searchItemGridInsets(context)
                            .copyWith(top: widget.list ? 12 : 0)
                      : EdgeInsets.zero,
                  sliver: SliverToBoxAdapter(
                    child: SourceErrorView(
                      error: error,
                      sourceId: widget.sourceId,
                      onRetry: widget.onLoadMore,
                      compact: true,
                    ),
                  ),
                ),
            ])
              insets == EdgeInsets.zero
                  ? sliver
                  : SliverPadding(padding: insets, sliver: sliver),
          ],
        );
      },
    );
  }

  Widget _gridSliver(
    BuildContext context,
    double width,
    bool loading,
    VoidCallback? Function(SearchItem) tap,
  ) {
    final shape = widget.shape;
    final delegate = searchItemGridDelegate(context, width, shape: shape);
    final items = widget.feed.items;
    return SliverGrid.builder(
      gridDelegate: delegate,
      itemCount:
          items.length +
          (loading ? delegate.crossAxisCount * (items.isEmpty ? 3 : 1) : 0),
      itemBuilder: (context, i) => i >= items.length
          ? SearchItemCardSkeleton(shape: shape)
          : SearchItemCard(
              sourceId: widget.sourceId,
              type: widget.type,
              item: items[i],
              onTap: tap(items[i]),
              shape: shape,
            ),
    );
  }
}

/// First-page placeholder when there is not yet a source or feed to display.
class SearchItemGridSkeleton extends StatelessWidget {
  const SearchItemGridSkeleton({super.key, this.shape = CoverShape.portrait});

  final CoverShape shape;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final delegate = searchItemGridDelegate(
        context,
        constraints.maxWidth,
        shape: shape,
      );
      return GridView.builder(
        padding:
            searchItemGridInsets(context) +
            EdgeInsets.only(top: CupertinoBarInset.of(context)),
        gridDelegate: delegate,
        itemCount: delegate.crossAxisCount * 3,
        itemBuilder: (_, _) => SearchItemCardSkeleton(shape: shape),
      );
    },
  );
}

const _gridPadding = 12.0;

/// 封面网格四周的留白；安卓与 iOS 的左右与页面边距一致。
EdgeInsets searchItemGridInsets(BuildContext context) =>
    switch (AppPlatformStyle.of(context)) {
      AppPlatformStyle.material => materialPageInsets(
        context,
        besideRail: false,
      ).copyWith(top: _gridPadding, bottom: 24),
      AppPlatformStyle.cupertino => cupertinoPageInsets(context).copyWith(
        top: _gridPadding,
        bottom: 30 + MediaQuery.paddingOf(context).bottom,
      ),
      AppPlatformStyle.fluent => const EdgeInsets.all(_gridPadding),
    };

double gridColumnWidth(double width, int columns, double gap) =>
    math.max(0.0, (width - (columns - 1) * gap) / columns);

SliverGridDelegateWithFixedCrossAxisCount fluentCoverGrid(
  BuildContext context,
  double width, {
  CoverShape shape = CoverShape.portrait,
}) {
  final minWidth = shape == CoverShape.landscape ? 184 : 120;
  const gap = 16.0;
  final titleScale = MediaQuery.textScalerOf(context).scale(13) / 13;
  final columns = math.max(
    2,
    ((width + gap) / (minWidth * titleScale + gap)).floor(),
  );
  final columnWidth = gridColumnWidth(width, columns, gap);
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    crossAxisSpacing: gap,
    mainAxisSpacing: 18,
    mainAxisExtent:
        columnWidth / shape.aspectRatio +
        SearchItemCard.titleGap +
        SearchItemCard.titleHeight(context),
  );
}

/// 安卓的封面网格（android.md §2），[width] 为去掉左右边距后的宽度。
SliverGridDelegateWithFixedCrossAxisCount materialCoverGrid(
  BuildContext context,
  double width, {
  CoverShape shape = CoverShape.portrait,
}) {
  final window = MediaQuery.sizeOf(context).width;
  final compact = window < WindowClass.mediumMinWidth;
  final landscape = shape == CoverShape.landscape;
  final minWidth = landscape ? (compact ? 160 : 220) : (compact ? 104 : 120);
  final gap = compact ? 10.0 : 12.0;
  // 360 宽的手机按最小列宽只放得下 2 列，仍保持 3 列。
  final minColumns = !landscape && compact && window >= 360 ? 3 : 2;
  final columns = math.max(
    minColumns,
    ((width + gap) / (minWidth + gap)).floor(),
  );
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    crossAxisSpacing: gap,
    mainAxisSpacing: compact ? 14 : 16,
    mainAxisExtent:
        gridColumnWidth(width, columns, gap) / shape.aspectRatio +
        SearchItemCard.titleGap +
        SearchItemCard.titleHeight(context),
  );
}

/// iOS 的封面网格（ios.md §2），[width] 为去掉左右边距后的宽度。
SliverGridDelegateWithFixedCrossAxisCount cupertinoCoverGrid(
  BuildContext context,
  double width, {
  CoverShape shape = CoverShape.portrait,
}) {
  final window = WindowClass.of(context);
  final compact = window == WindowClass.compact;
  final pad = CupertinoPadScope.of(context);
  final landscape = shape == CoverShape.landscape;
  final gap = compact ? 12.0 : 16.0;
  // 每列占用的宽度，已含列距。
  final step = switch (window) {
    WindowClass.compact => landscape ? 160 + gap : 110.0,
    _ when landscape => 236.0,
    // iPad 按有没有侧边栏，不按宽度；切换途中逐帧过渡，列数不会先减后增。
    _ when pad != null => 176 - 44 * pad.inset / CupertinoPadScope.contentStart,
    WindowClass.medium => 176.0,
    WindowClass.expanded => 132.0,
  };
  // 字号放大后减少列数（§8）。
  final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(13) / 13);
  final columns = math.max(
    compact || landscape ? 2 : 3,
    ((width + gap) / (step * scale)).floor(),
  );
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    crossAxisSpacing: gap,
    mainAxisSpacing: compact ? 16 : 20,
    mainAxisExtent:
        gridColumnWidth(width, columns, gap) / shape.aspectRatio +
        SearchItemCard.titleGap +
        SearchItemCard.titleHeight(context),
  );
}

SliverGridDelegateWithFixedCrossAxisCount searchItemGridDelegate(
  BuildContext context,
  double viewportWidth, {
  CoverShape shape = CoverShape.portrait,
}) {
  final width = math.max(
    0.0,
    viewportWidth - searchItemGridInsets(context).horizontal,
  );
  return switch (AppPlatformStyle.of(context)) {
    AppPlatformStyle.fluent => fluentCoverGrid(context, width, shape: shape),
    AppPlatformStyle.material => materialCoverGrid(
      context,
      width,
      shape: shape,
    ),
    AppPlatformStyle.cupertino => cupertinoCoverGrid(
      context,
      width,
      shape: shape,
    ),
  };
}
