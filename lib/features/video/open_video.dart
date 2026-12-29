import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/history/providers.dart';
import '../../shared/library/providers.dart';
import '../../sources/model/common.dart';
import 'video_routes.dart';

// 查记录期间、新页面画出来之前再点一次，不重复打开。
final _opening = Expando<bool>();

/// 打开视频作品：收藏过或看过的直接播放，其余先到详情页（architecture §5.2）。
Future<void> openVideoItem(
  BuildContext context, {
  required String sourceId,
  required SearchItem item,
}) async {
  final router = GoRouter.of(context);
  if (_opening[router] ?? false) return;
  _opening[router] = true;
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    var known = false;
    try {
      known =
          await container
              .read(libraryRepositoryProvider)
              .contains(sourceId, item.id) ||
          await container
                  .read(historyRepositoryProvider)
                  .latestProgress(sourceId, item.id) !=
              null;
    } on Object {
      // 读不到时先到详情页。
    }
    if (!context.mounted) return;
    router
        .push<void>(
          known
              ? VideoRoutes.play(sourceId, item.id)
              : VideoRoutes.detail(sourceId, item.id),
          extra: item,
        )
        .ignore();
  } finally {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _opening[router] = null)
      ..ensureVisualUpdate();
  }
}
