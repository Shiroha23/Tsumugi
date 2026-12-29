import 'package:material_ui/material_ui.dart';

import '../../../sources/model/common.dart';
import '../../common/detail/media_detail_page.dart';
import '../player/video_playlist.dart' show formatPlaybackPosition;
import '../video_routes.dart';
import '../../../l10n/l10n.dart';

/// 视频详情：通用详情页，点「开始观看」或剧集进入播放页。没收藏也没看过的作品先到这里（architecture §5.2）。
class VideoDetailPage extends StatelessWidget {
  const VideoDetailPage({
    super.key,
    required this.sourceId,
    required this.itemId,
    this.preview,
  });

  final String sourceId;
  final String itemId;
  final SearchItem? preview;

  @override
  Widget build(BuildContext context) => MediaDetailPage(
    sourceId: sourceId,
    itemId: itemId,
    preview: preview,
    mediaType: MediaType.video,
    readerLocation: (unitId, resume) => VideoRoutes.episode(
      sourceId,
      itemId,
      unitId,
      position: resume?.position,
    ),
    progressLabel: (p) => switch (p.position) {
      final ms? when ms > 0 => context.l10n.lastWatchedUnitAt(
        p.unitTitle,
        formatPlaybackPosition(Duration(milliseconds: ms)),
      ),
      _ => context.l10n.lastWatchedUnit(p.unitTitle),
    },
  );
}
