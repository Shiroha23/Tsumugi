import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../shared/ui/adaptive/ios_page.dart';
import '../shared/widgets/window_class.dart';
import 'sidebar.dart';

/// 导航外壳之外、宽屏时仍带侧栏的页面（源应用、详情、搜索，architecture §4.7）。
///
/// 这些页面仍是根导航器上的路由；宽屏（≥ 840）时页面自身用 [SidebarFrame] 包一层，
/// 转场只淡入（侧栏不动），其他宽度为全屏页面与平台默认转场。
class FramedPage<T> extends Page<T> {
  const FramedPage({
    super.key,
    super.name,
    required this.location,
    required this.child,
  });

  /// 页面地址的路径，用于侧栏选中态。
  final String location;
  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) => _FramedRoute<T>(this);
}

class _FramedRoute<T> extends PageRoute<T>
    with MaterialRouteTransitionMixin<T> {
  _FramedRoute(FramedPage<T> page) : super(settings: page);

  FramedPage<T> get _page => settings as FramedPage<T>;

  @override
  Widget buildContent(BuildContext context) =>
      SidebarFrame(location: _page.location, child: _page.child);

  @override
  bool get maintainState => true;

  @override
  bool get fullscreenDialog => false;

  @override
  String get debugLabel => '${super.debugLabel}(${_page.name})';

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    if (WindowClass.of(context) != WindowClass.expanded) {
      return super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: child,
    );
  }
}

/// 宽屏时在 [child] 左侧加上侧栏，并让 `Ctrl+K` 聚焦侧栏搜索框；其他宽度原样显示 [child]。
class SidebarFrame extends StatefulWidget {
  const SidebarFrame({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  State<SidebarFrame> createState() => _SidebarFrameState();
}

class _SidebarFrameState extends State<SidebarFrame> {
  final _searchFocus = FocusNode(debugLabel: 'frame-sidebar-search');
  bool _sidebarExpanded = true;

  void _toggleSidebar() => setState(() => _sidebarExpanded = !_sidebarExpanded);

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 桌面调整窗口宽度时保持内容子树的位置。
    final expanded = WindowClass.of(context) == WindowClass.expanded;
    final ipad = expanded && usesIpadSidebar(context);
    void focusSearch() {
      if (ipad && !_sidebarExpanded) {
        _toggleSidebar();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _searchFocus.requestFocus();
        });
      } else {
        _searchFocus.requestFocus();
      }
    }

    return CallbackShortcuts(
      bindings: {
        if (expanded) ...{
          const SingleActivator(LogicalKeyboardKey.keyK, control: true):
              focusSearch,
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
              focusSearch,
        },
      },
      child: Focus(
        autofocus: true,
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            children: [
              if (expanded && (!ipad || _sidebarExpanded)) ...[
                AppSidebar(
                  location: widget.location,
                  searchFocus: _searchFocus,
                ),
                const VerticalDivider(width: 1),
              ],
              Expanded(
                key: const ValueKey('framed-content'),
                child: Material(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: ipad
                      ? IpadSidebarScope(
                          expanded: _sidebarExpanded,
                          toggle: _toggleSidebar,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SafeArea(
                                bottom: false,
                                child: IpadSidebarButton(),
                              ),
                              Expanded(
                                child: MediaQuery.removePadding(
                                  context: context,
                                  removeTop: true,
                                  child: widget.child,
                                ),
                              ),
                            ],
                          ),
                        )
                      : widget.child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
