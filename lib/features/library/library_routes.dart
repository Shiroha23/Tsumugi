import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../shared/ui/platform_style.dart';
import '../me/me_routes.dart';

/// 「收藏」分支的路由（architecture §4.7）。
abstract final class LibraryRoutes {
  static const root = '/library';

  /// 从「全部历史」进入的历史记录：在收藏标签内推入，不切换到「我的」。
  static const history = '/library/history';
  static const historyPattern = 'history';

  /// Windows 的历史是导航窗格里的独立一项，直接切换过去。
  static void openHistory(BuildContext context) => context.go(
    AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? MeRoutes.history
        : history,
  );
}
