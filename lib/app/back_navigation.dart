import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/ui/platform_style.dart';
import '../shared/widgets/app_route_page.dart';
import 'window_back_history.dart';

/// 记录根与各分支导航器的顶层路由，涵盖同一导航器内的弹层。
class BackRouteObserver extends NavigatorObserver {
  final _topRoutes = Expando<Route<dynamic>>();

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    if (topRoute.navigator case final navigator?) {
      _topRoutes[navigator] = topRoute;
    }
  }

  AppPageRoute<dynamic>? activePage(GoRouter router) {
    final root = router.routerDelegate.navigatorKey.currentState;
    if (root == null) return null;
    return _descend(root, router.routerDelegate.currentConfiguration.matches);
  }

  AppPageRoute<dynamic>? _descend(
    NavigatorState navigator,
    List<RouteMatchBase> matches,
  ) {
    final top = _topRoutes[navigator];
    // iOS 的外壳自己也是一页，要先找它里面的导航器。
    if (matches.lastOrNull case final ShellRouteMatch shell) {
      final inner = shell.navigatorKey.currentState;
      // 外层导航器上的弹层打开时，手势不可返回其下方的页面。
      if (inner != null && ModalRoute.of(inner.context) == top) {
        return _descend(inner, shell.matches);
      }
    }
    return top is AppPageRoute ? top : null;
  }
}

class BackNavigation extends StatefulWidget {
  static KeyEventResult handleEscape(GoRouter router, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.findAncestorWidgetOfExactType<EditableText>() != null ||
        !router.canPop()) {
      return KeyEventResult.ignored;
    }
    unawaited(router.routerDelegate.popRoute());
    return KeyEventResult.handled;
  }

  const BackNavigation({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  State<BackNavigation> createState() => _BackNavigationState();
}

class _BackNavigationState extends State<BackNavigation> {
  static const _altBack = SingleActivator(
    LogicalKeyboardKey.arrowLeft,
    alt: true,
    includeRepeats: false,
  );
  AppPageRoute<dynamic>? _candidate;
  AppPageRoute<dynamic>? _dragging;

  late final _recognizer =
      HorizontalDragGestureRecognizer(
          supportedDevices: const {PointerDeviceKind.touch},
        )
        ..dragStartBehavior = DragStartBehavior.down
        ..onStart = (_) {
          final route = _candidate;
          if (route != null && route == _activePage && route.startEdgeBack()) {
            _dragging = route;
          }
        }
        ..onUpdate = (details) {
          _dragging?.updateEdgeBack(details.delta.dx / context.size!.width);
        }
        ..onEnd = (details) {
          _dragging?.endEdgeBack(
            velocity: details.velocity.pixelsPerSecond.dx / context.size!.width,
          );
          _dragging = _candidate = null;
        }
        ..onCancel = () {
          _dragging?.endEdgeBack(canceled: true);
          _dragging = _candidate = null;
        };

  AppPageRoute<dynamic>? get _activePage => widget.router.observers
      ?.whereType<BackRouteObserver>()
      .firstOrNull
      ?.activePage(widget.router);

  void _handleEdgeDown(PointerDownEvent event) {
    final route = _activePage;
    if (_candidate == null &&
        route != null &&
        route.popGestureEnabled &&
        event.kind == PointerDeviceKind.touch) {
      _candidate = route;
      _recognizer.addPointer(event);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 从启动就开始记，没有自定义标题栏时也一样。
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      WindowBackHistory.of(widget.router);
    }
  }

  void _back() => WindowBackHistory.of(widget.router).back();

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (_altBack.accepts(event, HardwareKeyboard.instance) &&
        (widget.router.canPop() ||
            WindowBackHistory.of(widget.router).canGoBack)) {
      _back();
      return KeyEventResult.handled;
    }
    return BackNavigation.handleEscape(widget.router, event);
  }

  @override
  void dispose() {
    _recognizer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (AppPlatformStyle.of(context)) {
    AppPlatformStyle.cupertino => Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: math.max(20, MediaQuery.paddingOf(context).left),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _handleEdgeDown,
          ),
        ),
      ],
    ),
    AppPlatformStyle.fluent => Focus(
      canRequestFocus: false,
      onKeyEvent: _handleKey,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (event.kind == PointerDeviceKind.mouse &&
              event.buttons == kBackMouseButton) {
            _back();
          }
        },
        child: widget.child,
      ),
    ),
    _ => widget.child,
  };
}
