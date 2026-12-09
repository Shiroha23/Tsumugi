import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/shell.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../sources/model/common.dart';
import 'paged_feed.dart';
import 'search_item_card.dart';

/// 可自动翻页的封面网格。隐藏时保留滚动位置，暂停自动翻页。
class SearchItemGrid extends StatefulWidget {
  const SearchItemGrid({
    super.key,
    required this.sourceId,
    required this.type,
    required this.feed,
    required this.onLoadMore,
    this.active = true,
    this.emptyMessage = '这个分类暂时没有内容',
  });

  final String sourceId;
  final MediaType type;
  final PagedFeed feed;
  final VoidCallback onLoadMore;
  final bool active;
  final String emptyMessage;

  @override
  State<SearchItemGrid> createState() => _SearchItemGridState();
}

class _SearchItemGridState extends State<SearchItemGrid> {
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
    if (feed.items.isEmpty) {
      if (feed.loading) {
        return const Center(child: CircularProgressIndicator());
      }
      if (error != null) {
        return SourceErrorView(
          error: error,
          sourceId: widget.sourceId,
          onRetry: widget.onLoadMore,
        );
      }
      if (!feed.hasMore) {
        return EmptyState(
          icon: Icons.inbox_outlined,
          message: widget.emptyMessage,
        );
      }
    }

    final minWidth = MediaQuery.sizeOf(context).width >= AppShell.wideBreakpoint
        ? 140
        : 104;
    const padding = 12.0;
    const gap = 8.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(0.0, constraints.maxWidth - 2 * padding);
        final columns = math.max(2, (width / minWidth).floor());
        final columnWidth = math.max(
          0.0,
          (width - (columns - 1) * gap) / columns,
        );
        // 内容不足一屏、追加新页或窗口缩放时，即使没有滚动也要检查。
        _checkExtent();
        return CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(padding),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: gap,
                  mainAxisSpacing: gap,
                  mainAxisExtent:
                      columnWidth / SearchItemCard.coverAspectRatio +
                      SearchItemCard.titleGap +
                      SearchItemCard.titleHeight(context),
                ),
                itemCount: feed.items.length,
                itemBuilder: (context, i) => SearchItemCard(
                  sourceId: widget.sourceId,
                  type: widget.type,
                  item: feed.items[i],
                ),
              ),
            ),
            if (feed.loading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: Center(child: CircularProgressIndicator()),
                ),
              )
            else if (error != null)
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
