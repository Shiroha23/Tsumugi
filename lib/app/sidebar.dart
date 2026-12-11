import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/explore/explore_controller.dart';
import '../features/explore/explore_preferences.dart';
import '../features/me/me_routes.dart';
import '../features/search/search_routes.dart';
import '../features/source_home/source_home_routes.dart';
import '../features/sources/sources_launcher_page.dart' show SourceMonogram;
import '../features/sources/sources_routes.dart';
import '../shared/ui/desktop_interaction.dart';
import 'windows_window.dart';

/// 侧栏（宽屏）中的固定项。
enum SidebarItem { library, history, downloads, sources, settings }

/// 侧栏「源」分组最多列出的源数（architecture §4.7）。
const sidebarSourceLimit = 8;

/// 侧栏按地址选中的固定项；不对应任何固定项时为 null。
SidebarItem? sidebarSelection(String path) {
  bool under(String root) => path == root || path.startsWith('$root/');
  if (under('/library')) return SidebarItem.library;
  if (under(MeRoutes.history)) return SidebarItem.history;
  if (under(MeRoutes.downloads)) return SidebarItem.downloads;
  if (under(SourcesRoutes.launcher)) return SidebarItem.sources;
  if (under(MeRoutes.root)) return SidebarItem.settings;
  return null;
}

/// 地址所在的源（`/source/:sourceId[/…]`），用于选中侧栏中的源；其他地址为 null。
String? sidebarSourceOf(String path) {
  final segments = Uri(path: path).pathSegments;
  if (segments.length < 2 || segments.first != 'source') return null;
  return segments[1];
}

/// 宽屏（≥ 840）的展开侧栏（architecture §4.7）：搜索框（回车进入搜索、`Esc` 清空）、
/// 书架、历史、下载；「源」分组列出源启动台中最近打开的前 [sidebarSourceLimit] 个源；底部为设置。
///
/// [onSelect] 处理固定项的跳转（导航外壳内用 `goBranch` 保留分支状态），缺省时用 `go`。
class AppSidebar extends ConsumerStatefulWidget {
  const AppSidebar({
    super.key,
    required this.location,
    this.searchFocus,
    this.onSelect,
  });

  /// 当前地址的路径。
  final String location;

  /// 搜索框的焦点（`Ctrl+K` 由持有者请求）；缺省时自建。
  final FocusNode? searchFocus;

  final ValueChanged<SidebarItem>? onSelect;

  static const width = 240.0;

  @override
  ConsumerState<AppSidebar> createState() => _AppSidebarState();
}

const _searchBorder = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(12)),
  borderSide: BorderSide.none,
);

class _AppSidebarState extends ConsumerState<AppSidebar> {
  final _search = TextEditingController();
  FocusNode? _ownFocus;

  FocusNode get _focus =>
      widget.searchFocus ?? (_ownFocus ??= FocusNode(debugLabel: 'sidebar'));

  @override
  void dispose() {
    _search.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  void _select(SidebarItem item) {
    final onSelect = widget.onSelect;
    if (onSelect != null) return onSelect(item);
    context.go(switch (item) {
      SidebarItem.library => '/library',
      SidebarItem.history => MeRoutes.history,
      SidebarItem.downloads => MeRoutes.downloads,
      SidebarItem.sources => SourcesRoutes.launcher,
      SidebarItem.settings => MeRoutes.root,
    });
  }

  /// 外壳内（书架、启动台、我的）压栈打开，返回回到原处；在外壳之外的页面（源应用、详情、搜索）上
  /// 用 `go`，离开当前页面栈（architecture §4.7）。
  void _openSource(String sourceId) {
    final location = SourceHomeRoutes.path(sourceId);
    if (sidebarSelection(widget.location) != null) {
      context.push(location);
    } else {
      context.go(location);
    }
  }

  void _submit(String query) {
    if (query.trim().isEmpty) return;
    final location = SearchRoutes.location(query);
    // 已在搜索页时替换它，不叠加多层搜索页。
    if (widget.location == SearchRoutes.path) {
      context.pushReplacement(location);
    } else {
      context.push(location);
    }
  }

  void _clear() {
    _search.clear();
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = sidebarSelection(widget.location);
    final selectedSource = sidebarSourceOf(widget.location);
    final window = ref.watch(windowsWindowProvider);
    final sources = ref.watch(exploreSourcesProvider).value ?? const [];
    final recent = ref.watch(exploreSettingsProvider).value?.recent ?? const [];
    final ordered = orderExploreSources(sources, recent);

    Widget item(
      SidebarItem value,
      IconData icon,
      IconData selectedIcon,
      String label,
    ) => _SidebarTile(
      key: ValueKey('sidebar-${value.name}'),
      leading: Icon(selected == value ? selectedIcon : icon),
      label: label,
      selected: selected == value,
      onTap: () => _select(value),
    );

    return Material(
      color: window?.usesMica == true
          ? Colors.transparent
          : scheme.surfaceContainerLow,
      child: SizedBox(
        width: AppSidebar.width,
        child: SafeArea(
          right: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 有自绘标题栏时，顶部 32px 已由 WindowsChrome 经 SafeArea 让出（可拖动）。
              Padding(
                padding: EdgeInsets.fromLTRB(
                  12,
                  window == null ? 12 : 4,
                  12,
                  8,
                ),
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(
                      LogicalKeyboardKey.escape,
                    ): isDesktopPlatform(theme.platform)
                        ? _focus.unfocus
                        : _clear,
                  },
                  child: TextField(
                    key: const ValueKey('sidebar-search'),
                    controller: _search,
                    focusNode: _focus,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _submit,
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
                      // 主题的输入框边框是 UnderlineInputBorder（为浮动标签留位置）；
                      // 侧栏搜索框没有标签，各状态都用无边的圆角框，提示文字垂直居中。
                      border: _searchBorder,
                      enabledBorder: _searchBorder,
                      focusedBorder: isDesktopPlatform(theme.platform)
                          ? _searchBorder.copyWith(
                              borderSide: BorderSide(
                                color: scheme.primary,
                                width: 2,
                              ),
                            )
                          : _searchBorder,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    item(
                      SidebarItem.library,
                      Icons.collections_bookmark_outlined,
                      Icons.collections_bookmark,
                      '书架',
                    ),
                    item(
                      SidebarItem.history,
                      Icons.history,
                      Icons.history,
                      '历史',
                    ),
                    item(
                      SidebarItem.downloads,
                      Icons.download_outlined,
                      Icons.download,
                      '下载',
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 16, 16, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '源',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          TextButton(
                            key: const ValueKey('sidebar-manage'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              textStyle: theme.textTheme.labelMedium,
                            ),
                            onPressed: () => context.go(SourcesRoutes.manage),
                            child: const Text('管理'),
                          ),
                        ],
                      ),
                    ),
                    for (final source in ordered.take(sidebarSourceLimit))
                      _SidebarTile(
                        key: ValueKey('sidebar-source-${source.id}'),
                        leading: SourceMonogram(name: source.name, size: 24),
                        label: source.name,
                        selected: selectedSource == source.id,
                        onTap: () => _openSource(source.id),
                      ),
                    _SidebarTile(
                      key: const ValueKey('sidebar-sources'),
                      leading: Icon(
                        selected == SidebarItem.sources
                            ? Icons.apps
                            : Icons.apps_outlined,
                      ),
                      label: ordered.isEmpty ? '全部源' : '全部源（${ordered.length}）',
                      selected: selected == SidebarItem.sources,
                      onTap: () => _select(SidebarItem.sources),
                    ),
                  ],
                ),
              ),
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
    required this.leading,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Widget leading;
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
        child: DesktopInkWell(
          onTap: onTap,
          child: Semantics(
            selected: selected,
            button: true,
            child: SizedBox(
              height: isDesktopPlatform(theme.platform) ? 36 : 48,
              child: Row(
                children: [
                  const SizedBox(width: 16),
                  IconTheme.merge(
                    data: IconThemeData(color: color),
                    child: SizedBox(width: 24, child: Center(child: leading)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: color,
                        fontWeight: selected ? FontWeight.w700 : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
