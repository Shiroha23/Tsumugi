import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_ui/material_ui.dart';

import '../../shared/image/source_image.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../common/search_item_card.dart';
import '../common/search_item_grid.dart';

/// 源应用内容的左右边距（android.md §2）：手机 16，更宽 24。
double materialSourceGutter(BuildContext context) =>
    WindowClass.of(context) == WindowClass.compact ? 16 : 24;

/// 可横向滑动的一行封面（android.md §5.7）。手机为定宽卡片、标题一行；
/// 宽屏的列宽与列距同封面网格，右侧页边距里露出下一张。
class MaterialCoverRow extends StatefulWidget {
  const MaterialCoverRow({
    super.key,
    required this.limit,
    required this.itemCount,
    required this.selection,
    required this.shape,
    required this.itemBuilder,
  });

  final int limit;

  /// null 表示正在加载，画出一屏骨架。
  final int? itemCount;

  /// 切换行的选中值，变化后回到起点。
  final String? selection;
  final CoverShape shape;
  final Widget Function(BuildContext context, int index, int titleLines)
  itemBuilder;

  @override
  State<MaterialCoverRow> createState() => _MaterialCoverRowState();
}

class _MaterialCoverRowState extends State<MaterialCoverRow>
    with AutomaticKeepAliveClientMixin {
  final _scroll = ScrollController();

  @override
  bool get wantKeepAlive => true;

  @override
  void didUpdateWidget(MaterialCoverRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection != widget.selection) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final compact = WindowClass.of(context) == WindowClass.compact;
    final gutter = materialSourceGutter(context);
    final shape = widget.shape;
    return LayoutBuilder(
      builder: (context, constraints) {
        final double cardWidth;
        final double gap;
        if (compact) {
          cardWidth = shape == CoverShape.landscape ? 200 : 104;
          gap = 10;
        } else {
          final width = constraints.maxWidth - 2 * gutter;
          final grid = materialCoverGrid(context, width, shape: shape);
          gap = grid.crossAxisSpacing;
          cardWidth = gridColumnWidth(width, grid.crossAxisCount, gap);
        }
        final lines = compact ? 1 : 2;
        final step = cardWidth + gap;
        final loading = widget.itemCount == null;
        final count = widget.itemCount ?? (constraints.maxWidth / step).ceil();
        return SizedBox(
          height:
              cardWidth / shape.aspectRatio +
              SearchItemCard.titleGapOf(context) +
              SearchItemCard.titleHeight(context, lines: lines),
          child: ListView.builder(
            controller: _scroll,
            primary: false,
            scrollDirection: Axis.horizontal,
            physics: loading ? const NeverScrollableScrollPhysics() : null,
            // 多建一屏，让焦点可以移到视口之外的下一张。
            scrollCacheExtent: const ScrollCacheExtent.viewport(1),
            // 固定步长，尾端内边距扣除末张自带的列距。
            padding: EdgeInsetsDirectional.only(
              start: gutter,
              end: gutter - gap,
            ),
            itemExtent: step,
            itemCount: count.clamp(0, widget.limit),
            itemBuilder: (context, index) => Padding(
              padding: EdgeInsetsDirectional.only(end: gap),
              child: widget.itemBuilder(context, index, lines),
            ),
          ),
        );
      },
    );
  }
}

/// 排行列表的一行（android.md §4.2）：内容高 64、行距 12。[item] 为 null 时画骨架。
class MaterialRankTile extends StatelessWidget {
  const MaterialRankTile({
    super.key,
    required this.sourceId,
    required this.rank,
    required this.item,
    this.onTap,
    this.wideRank = false,
  });

  final String sourceId;
  final int rank;
  final SearchItem? item;
  final VoidCallback? onTap;

  /// 榜单有三位数的名次时加宽名次列。
  final bool wideRank;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final item = this.item;
    final scaler = MediaQuery.textScalerOf(context);
    return AppFocusRing(
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: materialSourceGutter(context),
              vertical: 6,
            ),
            child: Row(
              spacing: 12,
              children: [
                SizedBox(
                  width: scaler.scale(wideRank ? 34 : 22),
                  child: item == null
                      ? const Center(child: SkeletonBox(width: 14, height: 14))
                      : Text(
                          '$rank',
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: rank <= 3
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                ),
                if (item == null)
                  const SizedBox(
                    width: 39,
                    height: 52,
                    child: SkeletonBox(radius: 8),
                  )
                else
                  CoverImage(
                    sourceId: sourceId,
                    url: item.cover,
                    headers: item.coverHeaders,
                    width: 39,
                    borderRadius: BorderRadius.circular(8),
                  ),
                Expanded(
                  child: item == null
                      ? const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 10,
                          children: [
                            SkeletonBox(width: 120, height: 10, radius: 5),
                            SkeletonBox(width: 90, height: 10, radius: 5),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge,
                            ),
                            if (item.subtitle case final subtitle?
                                when subtitle.isNotEmpty)
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 宽屏顶栏里的「在此源中搜索」（画板 A4-4）：300×48、全圆角，点击进入搜索。
class MaterialSourceSearchEntry extends StatelessWidget {
  const MaterialSourceSearchEntry({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      child: AppFocusRing(
        shape: const StadiumBorder(),
        child: Material(
          color: scheme.surfaceContainerHigh,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: SizedBox(
                width: 300,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    spacing: 10,
                    children: [
                      Icon(
                        Icons.search_rounded,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                      Expanded(
                        child: Text(
                          '在此源中搜索',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
