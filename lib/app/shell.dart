import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/search/search_routes.dart';
import '../shared/ui/adaptive/adaptive.dart';
import '../shared/ui/app_icons.dart';
import '../shared/ui/platform_style.dart';
import '../shared/widgets/window_class.dart';
import 'sidebar.dart';

export 'sidebar.dart' show SidebarItem, sidebarSelection;

/// 顶层导航外壳（architecture §4.7）：书架 · 源 · 我的。
///
/// - 窄屏（< 600）：底部 [AppNavigationBar]。
/// - 中等（600–839）：[AppNavigationRail]，图标 + 文字。
/// - 宽屏（≥ 840）：展开的侧栏 [AppSidebar]。
///
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.shell, required this.location});

  final StatefulNavigationShell shell;

  /// 当前地址的路径，用于计算侧栏的选中项。
  final String location;

  static const _destinations = [
    (icon: Icons.bookmark_border, selected: Icons.bookmark, label: '收藏'),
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

  void _goBranch(int index, {bool reset = false}) => widget.shell.goBranch(
    index,
    initialLocation: reset || index == widget.shell.currentIndex,
  );

  void _openSearch() {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? MediaQuery.sizeOf(context).width >= 1008
        : WindowClass.of(context) == WindowClass.expanded) {
      _searchFocus.requestFocus();
    } else {
      context.push(SearchRoutes.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
              _openSearch,
        },
        child: Focus(
          autofocus: true,
          child: AppSidebar(
            location: widget.location,
            searchFocus: _searchFocus,
            content: widget.shell,
            onSelect: (item) => switch (item) {
              SidebarItem.library => _goBranch(0),
              SidebarItem.sources => _goBranch(1),
              SidebarItem.history => context.go('/me/history'),
              SidebarItem.downloads => context.go('/me/downloads'),
              SidebarItem.settings => _goBranch(2, reset: true),
            },
          ),
        ),
      );
    }
    final Widget body =
        AppPlatformStyle.of(context) == AppPlatformStyle.material
        ? MaterialShell(
            shell: widget.shell,
            location: widget.location,
            focus: _searchFocus,
            goBranch: _goBranch,
          )
        : switch (WindowClass.of(context)) {
            WindowClass.compact => Scaffold(
              body: widget.shell,
              bottomNavigationBar: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppDivider(height: 1),
                  AppNavigationBar(
                    selectedIndex: widget.shell.currentIndex,
                    onDestinationSelected: _goBranch,
                    destinations: [
                      for (final d in AppShell._destinations)
                        AppNavigationDestination(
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
                  AppNavigationRail(
                    selectedIndex: widget.shell.currentIndex,
                    onDestinationSelected: _goBranch,
                    destinations: [
                      for (final d in AppShell._destinations)
                        AppNavigationDestination(
                          icon: Icon(d.icon),
                          selectedIcon: Icon(d.selected),
                          label: d.label,
                        ),
                    ],
                  ),
                  const AppVerticalDivider(width: 1),
                  Expanded(child: widget.shell),
                ],
              ),
            ),
            WindowClass.expanded => Scaffold(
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
                      SidebarItem.settings => _goBranch(2, reset: true),
                    },
                  ),
                  const AppVerticalDivider(width: 1),
                  Expanded(child: widget.shell),
                ],
              ),
            ),
          };
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _openSearch,
      },
      child: Focus(autofocus: true, child: body),
    );
  }
}

class MaterialShell extends StatelessWidget {
  const MaterialShell({
    super.key,
    required this.shell,
    required this.location,
    required this.focus,
    required this.goBranch,
  });
  final StatefulNavigationShell shell;
  final String location;
  final FocusNode focus;
  final void Function(int, {bool reset}) goBranch;
  @override
  Widget build(BuildContext context) {
    final size = WindowClass.of(context);
    final destinations = [
      for (final d in AppIcons.destinations)
        AppNavigationDestination(
          icon: Icon(d.icon),
          selectedIcon: Icon(d.selected),
          label: d.label,
        ),
    ];
    return Scaffold(
      bottomNavigationBar: size == WindowClass.compact
          ? AppNavigationBar(
              selectedIndex: shell.currentIndex,
              onDestinationSelected: goBranch,
              destinations: destinations,
            )
          : null,
      body: Row(
        children: [
          if (size == WindowClass.medium)
            AppNavigationRail(
              selectedIndex: shell.currentIndex,
              onDestinationSelected: goBranch,
              destinations: destinations,
            ),
          if (size == WindowClass.expanded)
            AppSidebar(
              location: location,
              searchFocus: focus,
              onSelect: (item) => switch (item) {
                SidebarItem.library => goBranch(0),
                SidebarItem.sources => goBranch(1),
                SidebarItem.settings => goBranch(2, reset: true),
                SidebarItem.history => context.go('/me/history'),
                SidebarItem.downloads => context.go('/me/downloads'),
              },
            ),
          Expanded(key: const ValueKey('material-content'), child: shell),
        ],
      ),
    );
  }
}
