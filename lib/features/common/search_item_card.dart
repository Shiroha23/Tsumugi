import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/image/source_image.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/skeleton.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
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
    this.rank,
    this.shape = CoverShape.portrait,
    this.titleLines = 2,
  });

  static const titleGap = 4.0;
  static const fluentTitleGap = 6.0;

  static double titleGapOf(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
      ? titleGap
      : fluentTitleGap;

  static double titleHeight(BuildContext context, {int lines = 2}) {
    var style = DefaultTextStyle.of(context).style
        .merge(AppTypography.of(context).coverTitle);
    if (MediaQuery.boldTextOf(context)) {
      style = style.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    final painter = TextPainter(
      text: TextSpan(text: List.filled(lines, '标题').join('\n'), style: style),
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
  final int? rank;
  final CoverShape shape;
  final int titleLines;

  Widget _title(BuildContext context) {
    final titleStyle = AppTypography.of(context).coverTitle;
    final title = Text(
      item.title,
      style: titleStyle,
      maxLines: titleLines,
      overflow: TextOverflow.ellipsis,
    );
    final number = rank;
    if (number == null) return title;
    final theme = f.FluentTheme.maybeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        spacing: 6,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
            child: Baseline(
              // 名次跟随标题首行基线，基线以上的部分不撑开标题区。
              baseline: 0,
              baselineType: TextBaseline.alphabetic,
              child: Text(
                '$number',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: titleStyle.copyWith(
                  fontSize: 16,
                  height:
                      (titleStyle.height ?? 1) *
                      (titleStyle.fontSize ?? 13) /
                      16,
                  fontWeight: FontWeight.w700,
                  color: theme == null
                      ? (number <= 3
                            ? AppColors.of(context).accent
                            : AppColors.of(context).textSecondary)
                      : number <= 3
                      ? theme.accentColor.defaultBrushFor(theme.brightness)
                      : theme.resources.textFillColorSecondary,
                ),
              ),
            ),
          ),
          Expanded(child: title),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => CoverAction(
    label:
        '${rank == null ? '' : '第 $rank 名，'}'
        '${item.title}，${watchCoverSourceName(ref, sourceId)}',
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
          aspectRatio: shape.aspectRatio,
        ),
        SizedBox(height: titleGapOf(context)),
        Flexible(
          child: Semantics(excludeSemantics: true, child: _title(context)),
        ),
      ],
    ),
  );
}

class SearchItemCardSkeleton extends StatelessWidget {
  const SearchItemCardSkeleton({
    super.key,
    this.ranked = false,
    this.shape = CoverShape.portrait,
    this.titleLines = 2,
  });

  final bool ranked;
  final int titleLines;
  final CoverShape shape;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SkeletonCover(aspectRatio: shape.aspectRatio),
      SizedBox(height: SearchItemCard.titleGapOf(context)),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ranked
                    ? const Row(
                        spacing: 6,
                        children: [
                          SkeletonBox(width: 10, height: 8),
                          Flexible(child: SkeletonBox(width: 92, height: 8)),
                        ],
                      )
                    : const SkeletonBox(width: 92, height: 8),
              ),
            ),
            if (titleLines > 1)
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ranked
                      ? const Padding(
                          padding: EdgeInsetsDirectional.only(start: 16),
                          child: SkeletonBox(width: 60, height: 8),
                        )
                      : const SkeletonBox(width: 60, height: 8),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}
