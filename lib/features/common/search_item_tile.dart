import '../../shared/ui/adaptive/adaptive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/l10n.dart';
import '../../shared/image/source_image.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/skeleton.dart';
import '../../sources/model/common.dart';
import '../comic/detail/comic_routes.dart';
import '../novel/novel_routes.dart';
import '../sources/labels.dart';
import '../video/open_video.dart';

/// 按源的媒体类型打开列表条目的详情页；收藏过或看过的视频直接播放（搜索结果与发现页共用）。
void openSearchItem(
  BuildContext context, {
  required String sourceId,
  required MediaType type,
  required SearchItem item,
}) {
  switch (type) {
    case MediaType.comic:
      context.push(ComicRoutes.detail(sourceId, item.id), extra: item);
    case MediaType.novel:
      context.push(NovelRoutes.detail(sourceId, item.id), extra: item);
    case MediaType.video:
      openVideoItem(context, sourceId: sourceId, item: item).ignore();
    case MediaType.music:
      showAppProblem(
        context,
        title: context.l10n.typeUnsupported(type.label),
        message: context.l10n.typeDetailUnavailable(type.label),
      );
  }
}

/// 一个 [SearchItem] 的列表行：封面、标题、副标题与标签；点击进入详情。
class SearchItemTile extends StatelessWidget {
  const SearchItemTile({
    super.key,
    required this.sourceId,
    required this.item,
    required this.type,
    this.onTap,
    this.rank,
    this.wideRank = false,
  });

  static const coverWidth = 44.0;
  static const coverAspectRatio = coverWidth / 60;
  static const rowHeight = 72.0;
  static const coverAlignment = ListTileTitleAlignment.top;

  final String sourceId;
  final SearchItem item;
  final MediaType type;
  final VoidCallback? onTap;

  /// iOS 排行列表里的名次，其他平台忽略。
  final int? rank;

  /// 榜单有三位数的名次时加宽名次列。
  final bool wideRank;

  /// iOS 内容页列表里的一行（docs/design/ios.md §4.3、§5.19）。
  Widget _cupertino(BuildContext context, VoidCallback onTap) {
    final colors = AppColors.of(context);
    final cover = CoverImage(
      sourceId: sourceId,
      url: item.cover,
      headers: item.coverHeaders,
      width: 56,
      aspectRatio: 1,
      borderRadius: BorderRadius.circular(6),
    );
    final supporting = [?item.subtitle, ...item.tags].join(' · ');
    final rank = this.rank;
    return CupertinoGroupRow(
      minHeight: 72,
      fullDivider: rank != null,
      leading: rank == null
          ? cover
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                SizedBox(
                  width: MediaQuery.textScalerOf(context)
                      .scale(wideRank ? 32 : 20),
                  child: Text(
                    '$rank',
                    semanticsLabel: context.l10n.rankNumber(rank),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: TextStyle(
                      fontSize: 17,
                      height: 22 / 17,
                      fontWeight: FontWeight.w700,
                      color: rank <= 3 ? colors.accent : colors.textSecondary,
                    ),
                  ),
                ),
                cover,
              ],
            ),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: supporting.isEmpty
          ? null
          : Text(supporting, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final open =
        onTap ??
        () =>
            openSearchItem(context, sourceId: sourceId, type: type, item: item);
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return _cupertino(context, open);
    }
    final subtitle = [
      ?item.subtitle,
      if (item.tags.isNotEmpty) item.tags.join(' · '),
    ].join('\n');
    return AppListTile(
      minTileHeight: rowHeight,
      titleAlignment: coverAlignment,
      leading: CoverImage(
        sourceId: sourceId,
        url: item.cover,
        headers: item.coverHeaders,
        width: coverWidth,
        aspectRatio: coverAspectRatio,
        blurFill: false,
      ),
      title: TruncationTooltip(
        message: item.title,
        child: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      onTap: open,
    );
  }
}

/// iOS 内容页列表里一行的占位，尺寸与 [SearchItemTile] 相同。
class SearchItemRowSkeleton extends StatelessWidget {
  const SearchItemRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const CupertinoGroupRow(
    minHeight: 72,
    leading: SkeletonBox(width: 56, height: 56, radius: 6),
    title: SkeletonLine(),
    subtitle: SkeletonLine(width: 88),
  );
}

const searchItemTileSkeleton = SkeletonTile(
  minTileHeight: SearchItemTile.rowHeight,
  titleAlignment: SearchItemTile.coverAlignment,
  leading: SkeletonCover(
    width: SearchItemTile.coverWidth,
    aspectRatio: SearchItemTile.coverAspectRatio,
  ),
  subtitleLines: 1,
);
