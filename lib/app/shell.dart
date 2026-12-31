import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/search/search_page.dart';
import '../features/search/search_routes.dart';
import '../shared/ui/adaptive/adaptive.dart';
import '../shared/ui/app_icons.dart';
import '../shared/ui/cupertino_pad.dart';
import '../shared/ui/cupertino_tab_bar_visibility.dart';
import '../shared/ui/platform_style.dart';
import '../shared/ui/scroll_to_top.dart';
import '../shared/widgets/window_class.dart';
import 'sidebar.dart';
import '../l10n/l10n.dart';

export 'sidebar.dart' show SidebarItem, sidebarSelection;

/// 顶层导航外壳（architecture §4.7）：书架 · 源 · 我的，iPhone 另有搜索。
///
/// - 安卓：[MaterialShell]，窄屏为底部导航栏，更宽时为导航轨。
/// - iOS：手机为底部标签栏；iPad 的侧边栏与标签栏在外层的 `CupertinoPadFrame`。
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.shell, required this.location});

  final StatefulNavigationShell shell;

  /// 当前地址的路径，用于计算侧栏的选中项。
  final String location;

  static List<({IconData icon, IconData selected, String label})> _destinations(
    AppLocalizations l10n,
  ) => [
    (
      icon: Icons.bookmark_border,
      selected: Icons.bookmark,
      label: l10n.library,
    ),
    (
      icon: Icons.extension_outlined,
      selected: Icons.extension,
      label: l10n.sources,
    ),
    (icon: Icons.person_outline, selected: Icons.person, label: l10n.me),
    (icon: Icons.search, selected: Icons.search, label: l10n.search),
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

  void _goBranch(int index, {bool reset = false}) {
    final again = index == widget.shell.currentIndex;
    if (again) {
      // 规则仓库等页没有自己的地址，换地址收不掉它们。
      widget.shell.route.branches[index].navigatorKey.currentState?.popUntil(
        (route) => route.settings is Page,
      );
    }
    widget.shell.goBranch(index, initialLocation: reset || again);
  }

  static const _searchTab = 3;

  /// 点标签栏；停在搜索页时再点「搜索」，把焦点移到输入框。
  void _selectTab(int index) {
    if (index == _searchTab && index == widget.shell.currentIndex) {
      SearchFieldFocus.request();
      return;
    }
    // 离开的页仍留在后面，不收起键盘会盖住新的页。
    FocusManager.instance.primaryFocus?.unfocus();
    final top = index == widget.shell.currentIndex && _scrollToTop(index);
    if (!top) _goBranch(index);
  }

  /// 停在根页时再点当前标签：滚到顶部（ios.md §3.1）。不在根页时返回 false。
  bool _scrollToTop(int index) {
    final navigator =
        widget.shell.route.branches[index].navigatorKey.currentState;
    if (navigator == null || navigator.canPop()) return false;
    scrollVisibleToTop(navigator.context);
    return true;
  }

  void _openSearch() {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino &&
        CupertinoPadScope.of(context) == null) {
      _selectTab(_searchTab);
      return;
    }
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
        // iPad 的导航在外层（ios.md §3.3）。这里没有共用的 Scaffold，提示条在
        // 每个分支里各有一份、Hero 标签相同，打开下一页时会报错，所以不参与飞行。
        : CupertinoPadScope.of(context) != null
        ? HeroMode(enabled: false, child: widget.shell)
        : Scaffold(
            // 内容从标签栏下面滚过，各页按安全区在末尾留白。
            extendBody: true,
            body: widget.shell,
            // 标签里的下级页也保留标签栏（ios.md §3.1）。
            bottomNavigationBar: CupertinoTabBarSlot(
              child: AppNavigationBar(
                selectedIndex: widget.shell.currentIndex,
                onDestinationSelected: _selectTab,
                destinations: [
                  for (final d in AppShell._destinations(context.l10n))
                    AppNavigationDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selected),
                      label: d.label,
                    ),
                ],
              ),
            ),
          );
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
    return Scaffold(
      bottomNavigationBar: size == WindowClass.compact
          ? AppNavigationBar(
              selectedIndex: shell.currentIndex,
              onDestinationSelected: goBranch,
              destinations: [
                for (final d in AppDestinations(context.l10n).all)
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
