import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/download/providers.dart';
import '../../../shared/history/providers.dart';
import '../../../shared/library/providers.dart';
import '../../../sources/model/common.dart';
import '../../../sources/model/cover_shape.dart';
import '../../../sources/registry/providers.dart';
import '../../common/cover_action.dart' show watchCoverShape;
import '../../common/detail/detail_parts.dart';
import '../../common/detail/media_detail_provider.dart';
import '../../common/source_session.dart';
import '../../source_home/source_home_routes.dart';
import 'video_playlist.dart';

/// 视频页画面以外的内容：作品信息、选集与它们的操作。
/// [detail] 为 null 时详情还没取到，除 [title] 外都显示骨架。
@immutable
class VideoPageData {
  const VideoPageData({
    required this.sourceId,
    required this.itemId,
    this.title,
    this.detail,
    this.coverHeaders,
    this.coverShape = CoverShape.portrait,
    this.sourceName,
    this.playlist,
    this.current,
    this.read = const {},
    this.downloaded = const {},
    this.progress,
    this.inLibrary = false,
    this.onLibrary,
    this.onDownload,
    this.onSource,
    this.onLeave,
    this.onOpen,
    this.onSwitchLine,
  });

  final String sourceId;
  final String itemId;
  final String? title;
  final Detail? detail;
  final Headers? coverHeaders;

  /// 源声明的封面比例，图片到达前按它占位。
  final CoverShape coverShape;
  final String? sourceName;
  final VideoPlaylist? playlist;

  /// 正在播放的剧集；详情里找不到时为 null。
  final EpisodeLocation? current;
  final Set<String> read;
  final Set<String> downloaded;

  /// 这部作品最近的进度。
  final ItemProgress? progress;
  final bool inLibrary;

  /// 以下为 null 时对应的按钮不可用。
  final VoidCallback? onLibrary;
  final VoidCallback? onDownload;
  final VoidCallback? onSource;

  /// 打开别的页面之前执行。
  final VoidCallback? onLeave;
  final ValueChanged<EpisodeLocation>? onOpen;
  final ValueChanged<int>? onSwitchLine;

  int get unitCount => switch (playlist) {
    null => 0,
    final list when list.lines.isEmpty => 0,
    final list =>
      list
          .lines[(current?.line ?? 0).clamp(0, list.lines.length - 1)]
          .units
          .length,
  };

  /// 整部作品只有一集且只有一条线路：手机上不显示选集和「详情」。
  bool get single =>
      playlist != null && playlist!.lines.length <= 1 && unitCount <= 1;

  String? get author => _filled(detail?.author);
  String? get cover => _filled(detail?.cover);
  String? get description => _filled(detail?.description);

  static String? _filled(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// 取得并监听收藏、下载、已看与源名，组成 [VideoPageData]。只在 build 里调用。
VideoPageData watchVideoPageData(
  BuildContext context,
  WidgetRef ref, {
  required String sourceId,
  required String itemId,
  required String? title,
  required MediaDetailData? data,
  required SearchItem? preview,
  required VideoPlaylist? playlist,
  EpisodeLocation? current,
  VoidCallback? onLeave,
  ValueChanged<EpisodeLocation>? onOpen,
  ValueChanged<int>? onSwitchLine,
}) {
  final detail = data?.detail;
  final coverHeaders =
      preview != null &&
          preview.cover == detail?.cover &&
          preview.coverHeaders != null
      ? preview.coverHeaders
      : data?.sourceHeaders;
  final sourceName = ref.watch(
    installedSourcesProvider().select(
      (sources) =>
          findInstalledSource(sources.value ?? const [], sourceId)?.name,
    ),
  );
  final inLibrary = ref.watch(isInLibraryProvider(sourceId, itemId));
  final downloads =
      ref.watch(downloadUnitsProvider(sourceId, itemId)).value ?? const [];
  final item = detail == null
      ? null
      : LibraryItem(
          sourceId: sourceId,
          itemId: itemId,
          title: detail.title,
          mediaType: MediaType.video,
          cover: detail.cover,
          coverHeaders: coverHeaders,
        );
  return VideoPageData(
    coverShape: watchCoverShape(ref, sourceId),
    sourceId: sourceId,
    itemId: itemId,
    title: title,
    detail: detail,
    coverHeaders: coverHeaders,
    sourceName: sourceName,
    playlist: playlist,
    current: current,
    read: ref.watch(readUnitIdsProvider(sourceId, itemId)).value ?? const {},
    downloaded: {
      for (final unit in downloads)
        if (unit.status == DownloadStatus.done) unit.unitId,
    },
    progress: ref.watch(itemProgressProvider(sourceId, itemId)).value,
    inLibrary: inLibrary.value ?? false,
    onLibrary: item == null || !inLibrary.hasValue
        ? null
        : () => toggleLibrary(
            context,
            ref,
            item: item,
            inLibrary: inLibrary.value!,
          ),
    onDownload:
        item == null ||
            playlist == null ||
            playlist.lines.every((line) => line.units.isEmpty)
        ? null
        : () => addToDownloads(context, item: item, detail: detail!),
    onSource: sourceName == null
        ? null
        : () {
            onLeave?.call();
            context.push(SourceHomeRoutes.path(sourceId));
          },
    onLeave: onLeave,
    onOpen: onOpen,
    onSwitchLine: onSwitchLine,
  );
}
