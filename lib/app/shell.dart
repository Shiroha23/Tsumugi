import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../features/search/search_routes.dart';
import '../shared/widgets/window_class.dart';
import 'sidebar.dart';

export 'sidebar.dart' show SidebarItem, sidebarSelection;

/// 顶层导航外壳（architecture §4.7）：书架 · 源 · 我的。
///
/// - 窄屏（< 600）：底部 [NavigationBar]。
/// - 中等（600–839）：[NavigationRail]，图标 + 文字。
/// - 宽屏（≥ 840）：展开的侧栏 [AppSidebar]。
///
/// 任意宽度下 `Ctrl+K` 都进入搜索：宽屏聚焦侧栏搜索框，其他宽度打开搜索页。
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.shell, required this.location});

  final StatefulNavigationShell shell;

  /// 当前地址的路径，用于计算侧栏的选中项。
  final String location;

  static const _destinations = [
    (
      icon: Icons.collections_bookmark_outlined,
      selected: Icons.collections_bookmark,
      label: '书架',
    ),
    (icon: Icons.extension_outlined, selected: Icons.extension, label: '源'),
    (icon: Icons.person_outline, selected: Icons.person, label: '我的'),
  ];

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _searchFocus = FocusNode(debugLabel: 'sidebar-search');

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  void _goBranch(int index) => widget.shell.goBranch(
    index,
    initialLocation: index == widget.shell.currentIndex,
  );

  void _openSearch() {
    if (WindowClass.of(context) == WindowClass.expanded) {
      _searchFocus.requestFocus();
    } else {
      context.push(SearchRoutes.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (WindowClass.of(context)) {
      WindowClass.compact => Scaffold(
        body: widget.shell,
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Divider(height: 1),
            NavigationBar(
              selectedIndex: widget.shell.currentIndex,
              onDestinationSelected: _goBranch,
              destinations: [
                for (final d in AppShell._destinations)
                  NavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selected),
                    label: d.label,
                  ),
              ],
            ),
          ],
        ),
      ),
      WindowClass.medium => Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: widget.shell.currentIndex,
              onDestinationSelected: _goBranch,
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final d in AppShell._destinations)
                  NavigationRailDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selected),
                    label: Text(d.label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: widget.shell),
          ],
        ),
      ),
      WindowClass.expanded => Scaffold(
        backgroundColor: Colors.transparent,
        body: Row(
          children: [
            AppSidebar(
              location: widget.location,
              searchFocus: _searchFocus,
              onSelect: (item) => switch (item) {
                SidebarItem.library => _goBranch(0),
                SidebarItem.sources => _goBranch(1),
                SidebarItem.history => context.go('/me/history'),
                SidebarItem.downloads => context.go('/me/downloads'),
                SidebarItem.settings => context.go('/me'),
              },
            ),
            const VerticalDivider(width: 1),
            Expanded(child: widget.shell),
          ],
        ),
      ),
    };
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _openSearch,
      },
      child: Focus(autofocus: true, child: body),
    );
  }
}
