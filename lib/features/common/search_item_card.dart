import 'package:flutter/material.dart';

import '../../shared/image/source_image.dart';
import '../../sources/model/common.dart';
import 'search_item_tile.dart';

/// 一个条目的封面和标题；点击进入详情。
class SearchItemCard extends StatelessWidget {
  const SearchItemCard({
    super.key,
    required this.sourceId,
    required this.item,
    required this.type,
    this.onTap,
  });

  static const coverAspectRatio = 3 / 4;
  static const titleGap = 4.0;

  static double titleHeight(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        text: '标题\n标题',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  final String sourceId;
  final SearchItem item;
  final MediaType type;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap:
        onTap ??
        () =>
            openSearchItem(context, sourceId: sourceId, type: type, item: item),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CoverImage(
          sourceId: sourceId,
          url: item.cover,
          headers: item.coverHeaders,
          aspectRatio: coverAspectRatio,
        ),
        const SizedBox(height: titleGap),
        Flexible(
          child: Text(
            item.title,
            style: Theme.of(context).textTheme.bodyMedium,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}
