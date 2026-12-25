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
    // 安卓的导航轨可以收起，这时没有搜索框可聚焦。
    if (WindowClass.of(context) == WindowClass.expanded &&
        (_searchFocus.context?.mounted ?? false)) {
      _searchFocus.requestFocus();
    } else {
      context.push(SearchRoutes.path);
    }
  }

  @override
  Widget build(BuildContext context) {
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
              // 内容从标签栏下面滚过，各页按安全区在末尾留白。
              extendBody: true,
              body: widget.shell,
              bottomNavigationBar: _RootTabBar(
                visible: const {
                  '/library',
                  '/sources',
                  '/me',
                }.contains(widget.location),
                child: AppNavigationBar(
                  selectedIndex: widget.shell.currentIndex,
                  onDestinationSelected: _goBranch,
                  onSearch: _openSearch,
                  destinations: [
                    for (final d in AppShell._destinations)
                      AppNavigationDestination(
                        icon: Icon(d.icon),
                        selectedIcon: Icon(d.selected),
                        label: d.label,
                      ),
                  ],
                ),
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

/// iPhone 的标签栏只在三个根页显示；进入下级页时向下移出（ios.md §3.1）。
class _RootTabBar extends StatelessWidget {
  const _RootTabBar({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // 移出后仍占底部安全区，下级页的末尾才不会压在主屏指示条上。
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: visible ? 1 : 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      builder: (context, shown, child) => ConstrainedBox(
        constraints: BoxConstraints(minHeight: inset),
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: shown,
          child: Offstage(
            offstage: shown == 0,
            child: IgnorePointer(
              ignoring: !visible,
              child: Transform.translate(
                offset: Offset(0, (1 - shown) * inset),
                child: child,
              ),
            ),
          ),
        ),
      ),
      child: child,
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
    return Scaffold(
      bottomNavigationBar: size == WindowClass.compact
          ? AppNavigationBar(
              selectedIndex: shell.currentIndex,
              onDestinationSelected: goBranch,
              destinations: [
                for (final d in AppIcons.destinations)
                  AppNavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selected),
                    label: d.label,
                  ),
              ],
            )
          : null,
      body: Row(
        children: [
          if (size != WindowClass.compact)
            AppSidebar(
              location: location,
              searchFocus: focus,
              onSelectRoot: goBranch,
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
