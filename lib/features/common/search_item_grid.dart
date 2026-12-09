import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/shell.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../sources/model/common.dart';
import 'paged_feed.dart';
import 'search_item_card.dart';
import 'search_item_tile.dart';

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
    this.emptyMessage = '这个分类暂时没有内容',
    this.onItemTap,
    this.header,
    this.list = false,
  });

  final String sourceId;
  final MediaType type;
  final PagedFeed feed;
  final VoidCallback onLoadMore;
  final bool active;
  final String emptyMessage;
  final ValueChanged<SearchItem>? onItemTap;
  final bool list;
  final Widget? header;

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
    Widget? placeholder;
    if (feed.items.isEmpty) {
      if (feed.loading) {
        placeholder = const Center(child: CircularProgressIndicator());
      } else if (error != null) {
        placeholder = SourceErrorView(
          error: error,
          sourceId: widget.sourceId,
          onRetry: widget.onLoadMore,
        );
      } else if (!feed.hasMore) {
        placeholder = EmptyState(
          icon: Icons.inbox_outlined,
          message: widget.emptyMessage,
        );
      }
    }

    if (widget.header == null && placeholder != null) return placeholder;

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
          physics: widget.header == null
              ? null
              : const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (widget.header case final header?)
              SliverToBoxAdapter(child: header),
            if (placeholder != null)
              SliverFillRemaining(hasScrollBody: false, child: placeholder)
            else if (widget.list)
              SliverList.builder(
                itemCount: feed.items.length,
                itemBuilder: (context, i) => SearchItemTile(
                  sourceId: widget.sourceId,
                  type: widget.type,
                  item: feed.items[i],
                  onTap: tap(feed.items[i]),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.all(searchItemGridPadding),
                sliver: SliverGrid.builder(
                  gridDelegate: searchItemGridDelegate(
                    context,
                    constraints.maxWidth,
                  ),
                  itemCount: feed.items.length,
                  itemBuilder: (context, i) => SearchItemCard(
                    sourceId: widget.sourceId,
                    type: widget.type,
                    item: feed.items[i],
                    onTap: tap(feed.items[i]),
                  ),
                ),
              ),
            if (placeholder == null && feed.loading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: Center(child: CircularProgressIndicator()),
                ),
              )
            else if (placeholder == null && error != null)
              SliverToBoxAdapter(
                child: SourceErrorView(
                  error: error,
                  sourceId: widget.sourceId,
                  onRetry: widget.onLoadMore,
                  compact: true,
                ),
              ),
          ],
        );
      },
    );
  }
}

const searchItemGridPadding = 12.0;

SliverGridDelegateWithFixedCrossAxisCount searchItemGridDelegate(
  BuildContext context,
  double viewportWidth,
) {
  final minWidth = MediaQuery.sizeOf(context).width >= AppShell.wideBreakpoint
      ? 140
      : 104;
  const gap = 8.0;
  final width = math.max(0.0, viewportWidth - 2 * searchItemGridPadding);
  final columns = math.max(2, (width / minWidth).floor());
  final columnWidth = math.max(0.0, (width - (columns - 1) * gap) / columns);
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    crossAxisSpacing: gap,
    mainAxisSpacing: gap,
    mainAxisExtent:
        columnWidth / SearchItemCard.coverAspectRatio +
        SearchItemCard.titleGap +
        SearchItemCard.titleHeight(context),
  );
}
