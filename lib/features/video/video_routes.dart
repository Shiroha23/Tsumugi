import 'package:go_router/go_router.dart';

import '../../sources/model/common.dart';
import 'video_page.dart';

/// 视频页的路由（architecture §5.2「视频详情与播放合并为一页」）。`itemId` 往往本身就是 URL 路径，
/// 作为单个路径段时一律经过 [Uri.encodeComponent]；go_router 解析时会还原。
abstract final class VideoRoutes {
  /// go_router 路由模板。
  static const pattern = '/video/:sourceId/:itemId';

  /// 打开作品：接着上次看的剧集播放，没有看过时从第一集开始。
  static String item(String sourceId, String itemId) =>
      '/video/${Uri.encodeComponent(sourceId)}/${Uri.encodeComponent(itemId)}';

  /// 打开指定的剧集；[position] 为起始位置（毫秒），省略时使用该剧集记录的进度。
  static String episode(
    String sourceId,
    String itemId,
    String unitId, {
    int? position,
  }) => [
    '${item(sourceId, itemId)}?ep=${Uri.encodeQueryComponent(unitId)}',
    if (position != null && position > 0) 'pos=$position',
  ].join('&');

  /// 旧的播放页地址 `/video/:sourceId/:itemId/play/:unitId?pos=` 对应的新地址；不是旧地址时为 null。
  static String? fromLegacy(Uri uri) => switch (uri.pathSegments) {
    ['video', final sourceId, final itemId, 'play', final unitId] => episode(
      sourceId,
      itemId,
      unitId,
      position: int.tryParse(uri.queryParameters['pos'] ?? ''),
    ),
    _ => null,
  };
}

/// 由路由状态构造视频页（`extra` 为打开它的条目）。
VideoPage videoPageFromState(GoRouterState state) {
  final query = state.uri.queryParameters;
  final position = int.tryParse(query['pos'] ?? '');
  return VideoPage(
    sourceId: state.pathParameters['sourceId']!,
    itemId: state.pathParameters['itemId']!,
    unitId: query['ep'],
    start: position != null && position > 0
        ? Duration(milliseconds: position)
        : null,
    preview: state.extra is SearchItem ? state.extra! as SearchItem : null,
  );
}
