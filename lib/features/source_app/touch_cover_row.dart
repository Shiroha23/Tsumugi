import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_ui/material_ui.dart';

import '../../shared/ui/cupertino_layout.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/cover_shape.dart';
import '../common/search_item_card.dart';
import '../common/search_item_grid.dart';

/// 安卓与 iOS 可横向滑动的一行封面（android.md §5.7、ios.md §5.17 与 §5.24）。
/// 手机为定宽卡片、标题一行；宽屏的列宽与列距同封面网格，右侧页边距里露出下一张。
class TouchCoverRow extends StatefulWidget {
  const TouchCoverRow({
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
  State<TouchCoverRow> createState() => _TouchCoverRowState();
}

class _TouchCoverRowState extends State<TouchCoverRow>
    with AutomaticKeepAliveClientMixin {
  final _scroll = ScrollController();

  @override
  bool get wantKeepAlive => true;

  @override
  void didUpdateWidget(TouchCoverRow oldWidget) {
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
    final gutter = searchItemGridInsets(context).left;
    final shape = widget.shape;
    return LayoutBuilder(
      builder: (context, constraints) {
        final double cardWidth;
        final double gap;
        if (compact) {
          final cupertino =
              AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
          final width = shape == CoverShape.landscape ? 200.0 : 104.0;
          // iOS 的辅助功能字号下加宽，标题才放得下（ios.md §8）。
          cardWidth = cupertino && cupertinoLargeText(context)
              ? width * 1.5
              : width;
          gap = cupertino ? 12 : 10;
        } else {
          final grid = searchItemGridDelegate(
            context,
            constraints.maxWidth,
            shape: shape,
          );
          gap = grid.crossAxisSpacing;
          cardWidth = gridColumnWidth(
            constraints.maxWidth - 2 * gutter,
            grid.crossAxisCount,
            gap,
          );
        }
        final lines = compact ? 1 : 2;
        final step = cardWidth + gap;
        final loading = widget.itemCount == null;
        final count = widget.itemCount ?? (constraints.maxWidth / step).ceil();
        return SizedBox(
          height:
              cardWidth / shape.aspectRatio +
              SearchItemCard.titleGap +
              SearchItemCard.titleHeight(context, lines: lines),
          child: CupertinoPadBleed(
            builder: (context, bleed) => ListView.builder(
              controller: _scroll,
              primary: false,
              scrollDirection: Axis.horizontal,
              physics: loading ? const NeverScrollableScrollPhysics() : null,
              // 多建一屏，让焦点可以移到视口之外的下一张。
              scrollCacheExtent: const ScrollCacheExtent.viewport(1),
              // 固定步长，尾端内边距扣除末张自带的列距。
              padding: EdgeInsetsDirectional.only(
                start: gutter + bleed,
                end: gutter - gap,
              ),
              itemExtent: step,
              itemCount: count.clamp(0, widget.limit),
              itemBuilder: (context, index) => Padding(
                padding: EdgeInsetsDirectional.only(end: gap),
                child: widget.itemBuilder(context, index, lines),
              ),
            ),
          ),
        );
      },
    );
  }
}
