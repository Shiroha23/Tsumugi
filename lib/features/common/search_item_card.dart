import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/image/source_image.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/skeleton.dart';
import '../../sources/model/common.dart';
import 'cover_action.dart';
import 'search_item_tile.dart';

/// 一个条目的封面和标题；点击进入详情。
class SearchItemCard extends ConsumerWidget {
  const SearchItemCard({
    super.key,
    required this.sourceId,
    required this.item,
    required this.type,
    this.onTap,
  });

  static const coverAspectRatio = 3 / 4;
  static const titleGap = 4.0;
  static const fluentTitleGap = 6.0;

  static double titleGapOf(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.fluent
      ? fluentTitleGap
      : titleGap;

  static double titleHeight(BuildContext context) {
    var style = DefaultTextStyle.of(context).style
        .merge(AppTypography.of(context).coverTitle);
    if (MediaQuery.boldTextOf(context)) {
      style = style.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    final painter = TextPainter(
      text: TextSpan(text: '标题\n标题', style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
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
  Widget build(BuildContext context, WidgetRef ref) => CoverAction(
    label: '${item.title}，${watchCoverSourceName(ref, sourceId)}',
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
        SizedBox(height: titleGapOf(context)),
        Flexible(
          child: Semantics(
            excludeSemantics: true,
            child: Text(
              item.title,
              style: AppTypography.of(context).coverTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    ),
  );
}

class SearchItemCardSkeleton extends StatelessWidget {
  const SearchItemCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SkeletonCover(aspectRatio: SearchItemCard.coverAspectRatio),
      SizedBox(height: SearchItemCard.titleGapOf(context)),
      const Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: SkeletonBox(width: 92, height: 8),
              ),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: SkeletonBox(width: 60, height: 8),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
