import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/history/providers.dart';
import '../../shared/library/providers.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';
import '../../sources/model/common.dart';
import '../comic/detail/comic_routes.dart';
import '../comic/reader/reader_route.dart';
import '../novel/novel_routes.dart';
import '../sources/labels.dart';
import '../video/video_routes.dart';
import '../../l10n/l10n.dart';

/// 打开收藏或历史条目；有 [progress] 时从记录的位置续看。
typedef OpenLibraryItem = void Function(
  BuildContext context,
  LibraryItem item, {
  ItemProgress? progress,
});

/// 书架页点击条目时的跳转（测试中可覆盖）；为 null 时书架页提示“暂不可用”。
///
/// - 从书架打开：进入详情页。
/// - 续看：进入阅读器；Windows 视频进入播放页。
/// - 尚未实现的媒体类型：提示。
final openItemProvider = Provider<OpenLibraryItem?>((ref) => openLibraryItem);

void openLibraryItem(
  BuildContext context,
  LibraryItem item, {
  ItemProgress? progress,
}) {
  switch (item.mediaType) {
    case MediaType.comic:
      context.push(
        progress == null
            ? ComicRoutes.detail(item.sourceId, item.itemId)
            : comicReaderLocation(
                item.sourceId,
                item.itemId,
                progress.unitId,
                page: progress.page,
              ),
      );
    case MediaType.novel:
      context.push(
        progress == null
            ? NovelRoutes.detail(item.sourceId, item.itemId)
            : NovelRoutes.reader(
                item.sourceId,
                item.itemId,
                progress.unitId,
                position: progress.position,
              ),
      );
    case MediaType.video:
      final resume =
          progress != null &&
          AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
      context.push(
        resume
            ? VideoRoutes.player(
                item.sourceId,
                item.itemId,
                progress.unitId,
                position: progress.position,
                resume: true,
              )
            : VideoRoutes.detail(item.sourceId, item.itemId),
        extra: resume ? progress.unitTitle : null,
      );
    case MediaType.music:
      showAppProblem(
        context,
        replace: true,
        title: context.l10n.typeUnsupported(item.mediaType.label),
        message: context.l10n.typeNotSupported(item.mediaType.label),
      );
  }
}

/// 按 [openItemProvider] 打开条目；未接入时提示“详情页暂不可用”。
void openFromLibrary(
  BuildContext context,
  WidgetRef ref,
  LibraryItem item, {
  ItemProgress? progress,
}) {
  final open = ref.read(openItemProvider);
  if (open == null) {
    showAppProblem(
      context,
      replace: true,
      title: context.l10n.detailUnavailable,
      message: context.l10n.detailUnavailable,
    );
    return;
  }
  open(context, item, progress: progress);
}
