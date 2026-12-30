import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../features/comic/detail/comic_routes.dart';
import '../features/novel/novel_routes.dart';
import '../features/search/search_page.dart' show SearchFieldFocus;
import '../features/search/search_routes.dart';
import '../features/video/video_routes.dart';
import '../shared/ui/page_refresh.dart';
import '../shared/ui/window_pip.dart';
import '../shared/widgets/app_route_page.dart';
import 'back_navigation.dart';

class AppShortcuts extends StatelessWidget {
  const AppShortcuts({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  static const _search = SingleActivator(
    LogicalKeyboardKey.keyK,
    control: true,
    includeRepeats: false,
  );
  static const _close = SingleActivator(
    LogicalKeyboardKey.keyW,
    control: true,
    includeRepeats: false,
  );

  static const _refresh = SingleActivator(
    LogicalKeyboardKey.f5,
    includeRepeats: false,
  );

  AppPageRoute<dynamic>? get _activePage => router.observers
      ?.whereType<BackRouteObserver>()
      .firstOrNull
      ?.activePage(router);

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    final configuration = router.routerDelegate.currentConfiguration;
    if (_search.accepts(event, keyboard)) {
      // 画中画小窗里不打开别的页面。
      if (windowPip.value) return KeyEventResult.handled;
      if (router.state.uri.path != SearchRoutes.path) {
        unawaited(router.push<void>(SearchRoutes.path));
      } else {
        // 搜索页已打开但焦点在结果、筛选或侧栏上时，把焦点移回搜索框。
        SearchFieldFocus.request();
      }
      return KeyEventResult.handled;
    }
    if (_close.accepts(event, keyboard) && configuration.isNotEmpty) {
      final path = configuration.last.route.path;
      if (_activePage != null &&
          router.canPop() &&
          (path == ComicRoutes.readerPattern ||
              path == NovelRoutes.readerPattern ||
              path == VideoRoutes.playPattern)) {
        router.pop();
        return KeyEventResult.handled;
      }
    }
    if (_refresh.accepts(event, keyboard) && !windowPip.value) {
      if (_activePage case final page? when PageRefresh.run(page)) {
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) =>
      Focus(canRequestFocus: false, onKeyEvent: _handleKey, child: child);
}
