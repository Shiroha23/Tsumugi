import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../features/me/me_routes.dart';
import '../features/search/search_routes.dart';
import '../features/sources/sources_routes.dart';
import '../shared/widgets/window_class.dart';

/// 侧栏（宽屏）中的一项。
enum SidebarItem { library, history, downloads, sources, settings }

/// 顶层导航外壳（architecture §4.7）：书架 · 源 · 我的。
///
/// - 窄屏（< 600）：底部 [NavigationBar]。
/// - 中等（600–839）：[NavigationRail]，图标 + 文字。
/// - 宽屏（≥ 840）：展开的侧栏，顶部是搜索框（`Ctrl+K` 聚焦），历史、下载单独成项，底部为设置。
///
/// 任意宽度下 `Ctrl+K` 都进入搜索：宽屏聚焦侧栏搜索框，其他宽度打开搜索页。
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.shell, required this.location});

  final StatefulNavigationShell shell;

  /// 当前地址的路径，用于计算侧栏的选中项。
  final String location;

  /// 源应用、源主页等外壳之外页面仍在使用的宽屏断点；按 §4.7 第 3 步改为 [WindowClass]。
  static const wideBreakpoint = 640.0;

  static const _destinations = [
    (
      icon: Icons.collections_bookmark_outlined,
      selected: Icons.collections_bookmark,
      label: '书架',
    ),
    (icon: Icons.extension_outlined, selected: Icons.extension, label: '源'),
    (icon: Icons.person_outline, selected: Icons.person, label: '我的'),
  ];

  /// 侧栏按地址选中的项；不对应任何项时为 null。
  static SidebarItem? sidebarSelection(String path) {
    bool under(String root) => path == root || path.startsWith('$root/');
    if (under('/library')) return SidebarItem.library;
    if (under(MeRoutes.history)) return SidebarItem.history;
    if (under(MeRoutes.downloads)) return SidebarItem.downloads;
    if (under(SourcesRoutes.launcher)) return SidebarItem.sources;
    if (under(MeRoutes.root)) return SidebarItem.settings;
    return null;
  }

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'sidebar-search');

  @override
  void dispose() {
    _search.dispose();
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
      _search.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _search.text.length,
      );
    } else {
      context.push(SearchRoutes.path);
    }
  }

  void _submitSearch(String query) {
    if (query.trim().isEmpty) return;
    context.push(SearchRoutes.location(query));
  }

  void _clearSearch() {
    _search.clear();
    _searchFocus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (WindowClass.of(context)) {
      WindowClass.compact => Scaffold(
        body: widget.shell,
        bottomNavigationBar: NavigationBar(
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
        body: Row(
          children: [
            _Sidebar(
              selected: AppShell.sidebarSelection(widget.location),
              search: _search,
              searchFocus: _searchFocus,
              onSubmitSearch: _submitSearch,
              onClearSearch: _clearSearch,
              onSelect: (item) => switch (item) {
                SidebarItem.library => _goBranch(0),
                SidebarItem.sources => _goBranch(1),
                SidebarItem.history => context.go(MeRoutes.history),
                SidebarItem.downloads => context.go(MeRoutes.downloads),
                SidebarItem.settings => context.go(MeRoutes.root),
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

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.selected,
    required this.search,
    required this.searchFocus,
    required this.onSubmitSearch,
    required this.onClearSearch,
    required this.onSelect,
  });

  final SidebarItem? selected;
  final TextEditingController search;
  final FocusNode searchFocus;
  final ValueChanged<String> onSubmitSearch;
  final VoidCallback onClearSearch;
  final ValueChanged<SidebarItem> onSelect;

  static const width = 240.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Widget item(
      SidebarItem value,
      IconData icon,
      IconData selectedIcon,
      String label,
    ) => _SidebarTile(
      key: ValueKey('sidebar-${value.name}'),
      icon: icon,
      selectedIcon: selectedIcon,
      label: label,
      selected: selected == value,
      onTap: () => onSelect(value),
    );

    return Material(
      color: scheme.surfaceContainerLow,
      child: SizedBox(
        width: width,
        child: SafeArea(
          right: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.escape):
                        onClearSearch,
                  },
                  child: TextField(
                    key: const ValueKey('sidebar-search'),
                    controller: search,
                    focusNode: searchFocus,
                    textInputAction: TextInputAction.search,
                    onSubmitted: onSubmitSearch,
                    decoration: InputDecoration(
                      hintText: '搜索',
                      isDense: true,
                      filled: true,
                      fillColor: scheme.surfaceContainerHighest,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Center(
                          widthFactor: 1,
                          child: Text(
                            'Ctrl K',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
              item(
                SidebarItem.library,
                Icons.collections_bookmark_outlined,
                Icons.collections_bookmark,
                '书架',
              ),
              item(SidebarItem.history, Icons.history, Icons.history, '历史'),
              item(
                SidebarItem.downloads,
                Icons.download_outlined,
                Icons.download,
                '下载',
              ),
              item(
                SidebarItem.sources,
                Icons.extension_outlined,
                Icons.extension,
                '源',
              ),
              const Spacer(),
              item(
                SidebarItem.settings,
                Icons.settings_outlined,
                Icons.settings,
                '设置',
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarTile extends StatelessWidget {
  const _SidebarTile({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = selected ? scheme.onSecondaryContainer : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Semantics(
            selected: selected,
            button: true,
            child: SizedBox(
              height: 48,
              child: Row(
                children: [
                  const SizedBox(width: 16),
                  Icon(selected ? selectedIcon : icon, color: color),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: color,
                        fontWeight: selected ? FontWeight.w700 : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
