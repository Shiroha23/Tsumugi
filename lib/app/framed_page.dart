import '../shared/ui/adaptive/adaptive.dart';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/search/search_routes.dart';
import '../shared/theme/app_tokens.dart';
import '../shared/ui/platform_style.dart';
import '../shared/widgets/app_route_page.dart';
import '../shared/widgets/window_class.dart';
import 'page_transition.dart';
import 'sidebar.dart';
import 'window_chrome.dart';

/// 导航外壳之外、宽屏时仍带侧栏的页面（源应用、详情、搜索，architecture §4.7）。
///
/// 这些页面仍是根导航器上的路由；宽屏（≥ 840）时页面自身用 [SidebarFrame] 包一层，
/// 只对内容区做转场，其他宽度使用全屏转场。
class FramedPage<T> extends AppRoutePage<T> {
  const FramedPage({
    super.key,
    super.name,
    required this.location,
    required super.child,
  });

  /// 页面地址的路径，用于侧栏选中态。
  final String location;

  @override
  Route<T> createRoute(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.fluent
      ? AppPageRoute<T>(this)
      : _FramedRoute<T>(this);

  @override
  bool get fluentDrillIn =>
      RegExp(r'^/(comic|novel|video)/').hasMatch(location) ||
      location.startsWith('/source/') && location.split('/').length > 3;
}

class _FramedRoute<T> extends AppPageRoute<T> {
  _FramedRoute(FramedPage<T> super.page);

  FramedPage<T> get _page => settings as FramedPage<T>;
  @override
  Widget buildContent(BuildContext context) =>
      SidebarFrame(location: _page.location, route: this, child: _page.child);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material ||
        WindowClass.of(context) != WindowClass.expanded) {
      return super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    return child;
  }
}

/// Fluent uses one stationary pane and Layer around its content navigator.
class FluentNavigationFrame extends StatefulWidget {
  const FluentNavigationFrame({
    super.key,
    required this.location,
    required this.child,
  });

  final String location;
  final Widget child;

  @override
  State<FluentNavigationFrame> createState() => _FluentNavigationFrameState();
}

class _FluentNavigationFrameState extends State<FluentNavigationFrame> {
  final _searchFocus = FocusNode(debugLabel: 'frame-sidebar-search');

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expanded = MediaQuery.sizeOf(context).width >= 1008;
    return CallbackShortcuts(
      bindings: {
        if (expanded || sidebarSelection(widget.location) != null)
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () {
            if (expanded) {
              _searchFocus.requestFocus();
            } else {
              context.push(SearchRoutes.path);
            }
          },
      },
      child: AppSidebar(
        location: widget.location,
        searchFocus: _searchFocus,
        content: WindowLayer(child: widget.child),
      ),
    );
  }
}

/// 宽屏时在 [child] 左侧加上侧栏，并让 `Command+K` 聚焦侧栏搜索框；其他宽度原样显示 [child]。
class SidebarFrame extends StatefulWidget {
  const SidebarFrame({
    super.key,
    required this.location,
    required this.route,
    required this.child,
  });

  final String location;
  final PageRoute<dynamic> route;
  final Widget child;

  @override
  State<SidebarFrame> createState() => _SidebarFrameState();
}

class _SidebarFrameState extends State<SidebarFrame> {
  final _searchFocus = FocusNode(debugLabel: 'frame-sidebar-search');

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 子树结构在各宽度下保持一致（child 始终在同一位置），改变窗口宽度不重建页面状态。
    final expanded = WindowClass.of(context) == WindowClass.expanded;
    final background = WindowCaptionScope.maybeOf(context) == null
        ? AppColors.of(context).background
        : Colors.transparent;
    // 安卓的导航轨可以收起，这时没有搜索框可聚焦。
    void focusSearch() => _searchFocus.context?.mounted ?? false
        ? _searchFocus.requestFocus()
        : openSearchPage(context, widget.location);
    return CallbackShortcuts(
      bindings: {
        if (expanded) ...{
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
              focusSearch,
        },
      },
      child: Focus(
        autofocus: widget.location != SearchRoutes.path,
        child: Material(
          color: background,
          child: Row(
            children: [
              if (expanded) ...[
                AppSidebar(
                  location: widget.location,
                  searchFocus: _searchFocus,
                ),
                if (AppPlatformStyle.of(context) != AppPlatformStyle.material)
                  const AppVerticalDivider(width: 1),
              ],
              Expanded(
                key: const ValueKey('framed-content'),
                child: WindowLayer(
                  child: Material(
                    color: background,
                    child: _FramedContent(
                      expanded: expanded,
                      route: widget.route,
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FramedContent extends StatelessWidget {
  const _FramedContent({
    required this.expanded,
    required this.route,
    required this.child,
  });

  final bool expanded;
  final PageRoute<dynamic> route;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.material
      ? child
      : AppPageTransitionsBuilder.buildContentTransition(
          context,
          route,
          expanded ? route.animation! : kAlwaysCompleteAnimation,
          child,
        );
}
