import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../features/comic/detail/comic_routes.dart';
import '../features/video/video_routes.dart';
import '../shared/ui/desktop_interaction.dart';

class _BackIntent extends Intent {
  const _BackIntent();
}

class _CloseReaderIntent extends Intent {
  const _CloseReaderIntent();
}

class AppShortcuts extends StatelessWidget {
  const AppShortcuts({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  void _back() {
    final focus = FocusManager.instance.primaryFocus;
    final context = focus?.context;
    if (context != null &&
        (context.widget is EditableText ||
            context.findAncestorStateOfType<EditableTextState>() != null)) {
      focus!.unfocus();
      return;
    }
    unawaited(router.routerDelegate.popRoute());
  }

  void _closeReader() {
    final matches = router.routerDelegate.currentConfiguration;
    if (matches.isEmpty) return;
    // 漫画与小说共用 read/:unitId 子路径。
    final path = matches.last.route.path;
    if ((path == ComicRoutes.readerPattern ||
            path == VideoRoutes.playerPattern) &&
        router.canPop()) {
      router.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!isDesktopPlatform(Theme.of(context).platform)) return child;
    // WidgetsApp already binds Tab, Enter and directional focus traversal.
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
            _BackIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyW,
          control: true,
          includeRepeats: false,
        ): _CloseReaderIntent(),
      },
      child: Actions(
        actions: {
          _BackIntent: CallbackAction<_BackIntent>(onInvoke: (_) => _back()),
          _CloseReaderIntent: CallbackAction<_CloseReaderIntent>(
            onInvoke: (_) => _closeReader(),
          ),
        },
        child: child,
      ),
    );
  }
}
