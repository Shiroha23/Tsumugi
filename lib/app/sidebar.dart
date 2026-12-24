import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/explore/explore_controller.dart';
import '../features/explore/explore_preferences.dart';
import '../features/me/me_routes.dart';
import '../features/search/search_page.dart' show SearchFieldFocus;
import '../features/search/search_routes.dart';
import '../features/source_home/source_home_routes.dart';
import '../features/sources/sources_launcher_page.dart' show SourceMonogram;
import '../features/sources/sources_routes.dart';
import '../shared/ui/adaptive/adaptive.dart';
import '../shared/ui/app_icons.dart';
import '../shared/ui/fluent_layout.dart';
import '../shared/ui/platform_style.dart';
import '../shared/widgets/window_class.dart';
import '../sources/registry/providers.dart';
import 'back_navigation.dart';
import 'fluent_sidebar_motion.dart';

/// 侧栏（宽屏）中的固定项。
enum SidebarItem { library, history, downloads, sources, settings }

/// 侧栏最多列出的源数（architecture §4.7）。
const sidebarSourceLimit = 8;

/// 按注册表的用户排序取出 Fluent 窗格中显示的可浏览源。
List<InstalledSource> fluentSidebarSources(
  Iterable<InstalledSource> sources,
  int limit,
) {
  final ordered = sources.toList()
    ..sort((a, b) {
      final byOrder = a.sortOrder.compareTo(b.sortOrder);
      return byOrder == 0 ? a.id.compareTo(b.id) : byOrder;
    });
  return ordered.take(limit).toList();
}

/// 侧栏按地址选中的固定项；不对应任何固定项时为 null。
SidebarItem? sidebarSelection(String path, {bool fluent = false}) {
  bool under(String root) => path == root || path.startsWith('$root/');
  if (under('/library')) return SidebarItem.library;
  if (under(MeRoutes.history)) return SidebarItem.history;
  if (under(MeRoutes.downloads)) return SidebarItem.downloads;
  if (under(fluent ? SourcesRoutes.manage : SourcesRoutes.launcher)) {
    return SidebarItem.sources;
  }
  if (under(MeRoutes.root)) return SidebarItem.settings;
  return null;
}

/// 地址所在的源（`/source/:sourceId[/…]`），用于选中侧栏中的源；其他地址为 null。
/// [details] 为真时也包括作品详情页（安卓，docs/design/android.md §3）。
String? sidebarSourceOf(String path, {bool details = false}) {
  final segments = Uri(path: path).pathSegments;
  if (segments.length < 2) return null;
  final root = segments.first;
  if (root != 'source' &&
      !(details && const {'comic', 'novel', 'video'}.contains(root))) {
    return null;
  }
  return segments[1];
}

List<InstalledSource> _recentlyOpenedSources(WidgetRef ref) =>
    orderExploreSources(
      ref.watch(exploreSourcesProvider).value ?? const [],
      ref.watch(exploreSettingsProvider).value?.recent ?? const [],
    );

/// 打开搜索页；已在搜索页时把焦点移回搜索框，不叠加多层搜索页。
void openSearchPage(BuildContext context, String location) {
  if (location == SearchRoutes.path) {
    SearchFieldFocus.request();
  } else {
    context.push(SearchRoutes.path);
  }
}

/// 安卓 ≥ 840 时用户是否收起了导航轨；只在本次运行内有效。
final railCollapsedProvider = NotifierProvider<RailCollapsed, bool>(
  RailCollapsed.new,
);

class RailCollapsed extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

const _railRoots = [
  SidebarItem.library,
  SidebarItem.sources,
  SidebarItem.settings,
];
const _railItems = [
  SidebarItem.library,
  SidebarItem.history,
  SidebarItem.downloads,
  SidebarItem.sources,
  SidebarItem.settings,
];

List<AppNavigationDestination> _railDestinations(List<SidebarItem> items) => [
  for (final item in items)
    if (switch (item) {
          SidebarItem.library => AppIcons.destinations[0],
          SidebarItem.sources => AppIcons.destinations[1],
          SidebarItem.settings => AppIcons.destinations[2],
          SidebarItem.history => (
            icon: Icons.history_rounded,
            selected: Icons.history_rounded,
            label: '历史',
          ),
          SidebarItem.downloads => (
            icon: Icons.download_outlined,
            selected: Icons.download_rounded,
            label: '下载',
          ),
        }
        case final d)
      AppNavigationDestination(
        icon: Icon(d.icon, key: ValueKey('sidebar-${item.name}')),
        selectedIcon: Icon(d.selected, key: ValueKey('sidebar-${item.name}')),
        label: d.label,
      ),
];

/// 显示搜索、应用导航与最多 [sidebarSourceLimit] 个常用源的平台侧栏。
///
/// [onSelect] 处理固定项的跳转（导航外壳内用 `goBranch` 保留分支状态），缺省时用 `go`。
class AppSidebar extends ConsumerStatefulWidget {
  const AppSidebar({
    super.key,
    required this.location,
    this.searchFocus,
    this.onSelect,
    this.onSelectRoot,
    this.content = const SizedBox.shrink(),
  });

  /// 当前地址的路径。
  final String location;
  final Widget content;

  /// 搜索框的焦点（`Ctrl+K` 由持有者请求）；缺省时自建。
  final FocusNode? searchFocus;

  final ValueChanged<SidebarItem>? onSelect;

  /// 安卓收起的导航轨选中第几个顶层分支；缺省时按 [onSelect] 处理。
  final ValueChanged<int>? onSelectRoot;

  static const width = 240.0;
  static const fluentWidth = 280.0;
  static const fluentCompactWidth = 48.0;

  @override
  ConsumerState<AppSidebar> createState() => _AppSidebarState();
}

class _AppSidebarState extends ConsumerState<AppSidebar> {
  final _nativeView = GlobalKey<f.NavigationViewState>();
  final _fadeView = GlobalKey<f.NavigationViewState>();
  bool _useReducedPane = false;
  GlobalKey<f.NavigationViewState> get _view =>
      _useReducedPane ? _fadeView : _nativeView;
  final _paneScroll = ScrollController();
  final _indicatorAnchors = <Key, GlobalKey>{};
  void _togglePane() => _view.currentState?.togglePane();
  bool _dismissPane() {
    final view = _view.currentState;
    if (view == null || !view.isPaneOpen) return false;
    view.closePane();
    return true;
  }

  late final _captionActions = (toggle: _togglePane, dismiss: _dismissPane);
  WindowPaneToggleController? _captionToggle;
  late final _search = TextEditingController(
    text:
        widget.location == SearchRoutes.path &&
            AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? GoRouter.maybeOf(context)?.state.uri.queryParameters['q']
        : null,
  );
  FocusNode? _ownFocus;

  FocusNode get _focus =>
      widget.searchFocus ?? (_ownFocus ??= FocusNode(debugLabel: 'sidebar'));

  @override
  void dispose() {
    final captionToggle = _captionToggle;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (captionToggle?.attached == true &&
          captionToggle!.value == _captionActions) {
        captionToggle.value = null;
      }
    });
    _search.dispose();
    _paneScroll.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  void _select(SidebarItem item) {
    if (item == SidebarItem.sources &&
        AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      context.go(SourcesRoutes.manage);
      return;
    }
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
    _view.currentState?.closePane();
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

  String _fluentSelectionLocation() {
    if (!RegExp(r'^/(comic|novel|video)/').hasMatch(widget.location)) {
      return widget.location;
    }
    final rootMatches = GoRouter.maybeOf(context)
        ?.routerDelegate
        .currentConfiguration
        .matches;
    final matches = switch (rootMatches?.firstOrNull) {
      ShellRouteMatch(:final route, :final matches) when route is ShellRoute =>
        matches,
      _ => rootMatches,
    };
    if (matches == null || matches.length < 2) return widget.location;
    final origin = matches[matches.length - 2];
    return switch (origin) {
      ImperativeRouteMatch() => origin.matches.uri.path,
      ShellRouteMatch() => origin.matches.last.matchedLocation,
      _ => origin.matchedLocation,
    };
  }

  void _openSearch() {
    _view.currentState?.openPane();
    if (_focus.context != null) {
      _focus.requestFocus();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  /// 安卓导航轨（docs/design/android.md §3）：600–839 收起，点「展开导航」临时盖在页面上；
  /// ≥ 840 展开，可以原地收起。
  Widget _materialRail(BuildContext context, List<InstalledSource> sources) {
    final wide = WindowClass.of(context) == WindowClass.expanded;
    final collapsed = ref.watch(railCollapsedProvider);
    return AppAdaptiveRail(
      expanded: wide && !collapsed,
      onToggle: wide
          ? ref.read(railCollapsedProvider.notifier).toggle
          : _openModalRail,
      collapsedContent: _collapsedRail(),
      expandedContent: _expandedRail(sources, _focus),
    );
  }

  AppRailContent _collapsedRail() => (
    search: AppRailSearchButton(
      onPressed: () => openSearchPage(context, widget.location),
    ),
    sections: [(title: null, destinations: _railDestinations(_railRoots))],
    selectedIndex: switch (sidebarSelection(widget.location)) {
      SidebarItem.library => 0,
      SidebarItem.sources => 1,
      // 历史与下载在「我的」之下。
      SidebarItem.settings || SidebarItem.history || SidebarItem.downloads => 2,
      null => null,
    },
    // 与底部导航栏一样切换分支，保留各分支打开的页面。
    onDestinationSelected: (i) => switch (widget.onSelectRoot) {
      final select? => select(i),
      null => _select(_railRoots[i]),
    },
  );

  AppRailContent _expandedRail(
    List<InstalledSource> sources,
    FocusNode? focus, {
    VoidCallback? close,
  }) {
    final shown = sources.take(sidebarSourceLimit).toList();
    final fixed = _railItems.indexWhere(
      (item) => item == sidebarSelection(widget.location),
    );
    final sourceId = sidebarSourceOf(widget.location, details: true);
    final source = shown.indexWhere((s) => s.id == sourceId);
    return (
      search: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _clear},
        child: AppRailSearchField(
          key: const ValueKey('sidebar-search'),
          controller: _search,
          focusNode: focus,
          hintText: '搜索收藏和所有源',
          onSubmitted: (query) {
            if (query.trim().isEmpty) return;
            close?.call();
            _submit(query);
          },
        ),
      ),
      sections: [
        (title: null, destinations: _railDestinations(_railItems)),
        if (shown.isNotEmpty)
          (
            title: '常用源',
            destinations: [
              for (final s in shown)
                AppNavigationDestination(
                  icon: SourceMonogram(
                    key: ValueKey('sidebar-source-${s.id}'),
                    name: s.name,
                    size: 24,
                  ),
                  label: s.name,
                ),
            ],
          ),
      ],
      selectedIndex: fixed >= 0
          ? fixed
          : source >= 0
          ? _railItems.length + source
          : null,
      onDestinationSelected: (i) {
        close?.call();
        if (i < _railItems.length) {
          _select(_railItems[i]);
        } else {
          _openSource(shown[i - _railItems.length].id);
        }
      },
    );
  }

  void _openModalRail() => showAppModalRail(
    context: context,
    builder: (context) {
      // 窗口变宽或变窄后不再需要临时展开；变窄时本侧栏已经移除，不能再使用它的状态。
      if (WindowClass.of(context) != WindowClass.medium) {
        final route = ModalRoute.of(context)!;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (route.isActive) route.navigator?.removeRoute(route);
        });
        return const SizedBox.shrink();
      }
      void close() => Navigator.of(context).pop();
      return Consumer(
        builder: (context, ref, _) => AppAdaptiveRail(
          expanded: true,
          onToggle: close,
          collapsedContent: _collapsedRail(),
          expandedContent: _expandedRail(
            _recentlyOpenedSources(ref),
            null,
            close: close,
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isFluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final location = isFluent ? _fluentSelectionLocation() : widget.location;
    final selected = sidebarSelection(location, fluent: isFluent);
    final selectedSource = sidebarSourceOf(location);
    final sources = ref.watch(exploreSourcesProvider).value ?? const [];

    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _materialRail(context, _recentlyOpenedSources(ref));
    }
    if (isFluent) {
      final mode = fluentPaneMode(context);
      final fluent = f.FluentTheme.of(context);
      final reduce = MediaQuery.disableAnimationsOf(context);
      _useReducedPane = reduce && mode != f.PaneDisplayMode.expanded;
      final indicatorColor = fluent.accentColor.defaultBrushFor(
        fluent.brightness,
      );
      final captionToggle = WindowCaptionScope.maybeOf(context)?.paneToggle;
      final toggleInCaption =
          captionToggle != null && mode != f.PaneDisplayMode.expanded;
      final current = ModalRoute.isCurrentOf(context) ?? true;
      if (captionToggle != null) {
        _captionToggle = captionToggle;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !captionToggle.attached) return;
          if (current && toggleInCaption) {
            captionToggle.value = _captionActions;
          } else if (captionToggle.value == _captionActions) {
            captionToggle.value = null;
          }
        });
      }
      final entries = fluentSidebarSources(sources, sidebarSourceLimit);
      int? index;
      Key? selection;
      final anchorKeys = <Key>{};
      const iconColumnInset = 4.0;
      const iconColumnWidth =
          AppSidebar.fluentCompactWidth - 2 * iconColumnInset;
      const titleStart = iconColumnInset + iconColumnWidth + 4;
      // Fluent's 6 px item margins leave a 36 px slot with the same center
      // as the 40 px icon column. Use that slot in both pane states.
      const itemMargin = 6.0;
      const iconSlotWidth =
          iconColumnWidth - 2 * (itemMargin - iconColumnInset);
      var count = 0;
      f.PaneItem paneItem(
        String id,
        String letter,
        String label,
        Widget icon,
        bool active,
        VoidCallback invoke,
      ) {
        final key = ValueKey('sidebar-$id');
        if (active) {
          index = count;
          selection = key;
        }
        anchorKeys.add(key);
        _indicatorAnchors.putIfAbsent(key, GlobalKey.new);
        count++;
        void activate() {
          _view.currentState?.closePane();
          invoke();
        }

        return f.PaneItem(
          key: key,
          body: const SizedBox.shrink(),
          title: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: active
                ? fluent.typography.bodyStrong
                : fluent.typography.body,
          ),
          icon: KeyTipScope.wrap(context, letter, activate, icon),
          contentBuilder: (_, data) => ConstrainedBox(
            key: key,
            constraints: const BoxConstraints(minHeight: 36),
            child: Row(
              children: [
                SizedBox(
                  width: iconSlotWidth,
                  child: Center(child: data.icon),
                ),
                if (data.displayMode != f.PaneDisplayMode.compact)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: titleStart - itemMargin - iconSlotWidth,
                      ),
                      child: data.title!,
                    ),
                  ),
              ],
            ),
          ),
          onTap: activate,
        );
      }

      f.PaneItem fixed(
        SidebarItem value,
        String letter,
        String label,
        IconData icon,
      ) => paneItem(
        value.name,
        letter,
        label,
        Icon(AppIcons.of(context, icon), size: 16, semanticLabel: label),
        value == selected,
        () => _select(value),
      );
      final items = <f.NavigationPaneItem>[
        fixed(SidebarItem.library, 'L', '收藏', Icons.bookmark_border),
        fixed(SidebarItem.history, 'H', '历史', Icons.history),
        fixed(SidebarItem.downloads, 'D', '下载', Icons.download_outlined),
        f.PaneItemWidgetAdapter(
          applyPadding: false,
          child: f.Divider(
            key: const ValueKey('sidebar-source-separator'),
            style: f.DividerThemeData(
              thickness: 1,
              horizontalMargin: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: fluent.resources.dividerStrokeColorDefault,
              ),
            ),
          ),
        ),
        for (final (i, source) in entries.indexed)
          paneItem(
            'source-${source.id}',
            'QWERTYUI'[i],
            source.name,
            FluentSourceIcon(
              source.name,
              size: 20,
              backgroundColor: fluent.resources.subtleFillColorSecondary,
            ),
            selectedSource == source.id,
            () => _openSource(source.id),
          ),
      ];
      final footer = [
        fixed(SidebarItem.sources, 'S', '源管理', Icons.apps_outlined),
        fixed(SidebarItem.settings, 'G', '设置', Icons.settings_outlined),
      ];
      _indicatorAnchors.removeWhere((key, _) => !anchorKeys.contains(key));
      final base = WindowCaptionScope.maybeOf(context)?.mica == true
          ? Colors.transparent
          : fluent.resources.solidBackgroundFillColorBase;
      return f.FluentTheme(
        data: fluent.copyWith(
          scaffoldBackgroundColor: base,
          visualDensity: const f.VisualDensity(vertical: -1),
        ),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyK, control: true):
                _openSearch,
          },
          child: f.NavigationPaneTheme(
            data: FluentSidebarPaneTheme(
              backgroundColor: base,
              view: _view,
              reduce: reduce,
            ),
            child: FluentSidebarIndicator(
              anchors: _indicatorAnchors,
              selection: reduce ? null : selection,
              scroll: _paneScroll,
              color: indicatorColor,
              child: f.NavigationView(
                key: _view,
                compactPaneUsesOverlay: true,
                contentShape: const RoundedRectangleBorder(),
                onOpenSearch: _openSearch,
                paneBodyBuilder: (_, _) => Focus(
                  autofocus: true,
                  onKeyEvent: (_, event) {
                    // NavigationView consumes Escape even when no pane is open.
                    if (_view.currentState?.isMinimalPaneOpen == true ||
                        _view.currentState?.compactOverlayOpen == true) {
                      return KeyEventResult.ignored;
                    }
                    final router = GoRouter.maybeOf(context);
                    return router == null
                        ? KeyEventResult.ignored
                        : BackNavigation.handleEscape(router, event);
                  },
                  child: f.FluentTheme(data: fluent, child: widget.content),
                ),
                pane: f.NavigationPane(
                  displayMode: mode,
                  customPane: _useReducedPane
                      ? FluentReducedMotionPane(onOpenSearch: _openSearch)
                      : null,
                  scrollController: _paneScroll,
                  indicator: FluentSidebarIndicatorAnchor(
                    anchors: _indicatorAnchors,
                    reduce: reduce,
                    color: indicatorColor,
                  ),
                  selected: index,
                  items: items,
                  footerItems: footer,
                  toggleable: mode != f.PaneDisplayMode.expanded,
                  toggleButton:
                      toggleInCaption || mode == f.PaneDisplayMode.expanded
                      ? null
                      : KeyTipScope.wrap(
                          context,
                          'Z',
                          _togglePane,
                          const f.PaneToggleButton(),
                        ),
                  size: const f.NavigationPaneSize(
                    openWidth: AppSidebar.fluentWidth,
                    compactWidth: AppSidebar.fluentCompactWidth,
                  ),
                  autoSuggestBoxReplacement: const f.Tooltip(
                    message: '搜索（Ctrl+K）',
                    child: Icon(
                      f.WindowsIcons.search,
                      size: 16,
                      semanticLabel: '搜索',
                    ),
                  ),
                  autoSuggestBox: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.escape): _clear,
                      const SingleActivator(LogicalKeyboardKey.enter): () =>
                          _submit(_search.text),
                      const SingleActivator(
                        LogicalKeyboardKey.numpadEnter,
                      ): () =>
                          _submit(_search.text),
                    },
                    child: f.TextBox(
                      key: const ValueKey('sidebar-search'),
                      controller: _search,
                      focusNode: _focus,
                      placeholder: '搜索收藏和所有源',
                      textInputAction: TextInputAction.search,
                      onSubmitted: _submit,
                      suffix: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ValueListenableBuilder(
                            valueListenable: _search,
                            builder: (context, value, _) => value.text.isEmpty
                                ? const SizedBox.shrink()
                                : f.IconButton(
                                    icon: const Icon(
                                      f.WindowsIcons.chrome_close,
                                      size: 10,
                                      semanticLabel: '清除搜索',
                                    ),
                                    onPressed: () {
                                      _search.clear();
                                      _focus.requestFocus();
                                    },
                                  ),
                          ),
                          f.Tooltip(
                            message: '搜索（Ctrl+K）',
                            child: f.IconButton(
                              icon: const Icon(
                                f.WindowsIcons.search,
                                size: 16,
                                semanticLabel: '搜索',
                              ),
                              onPressed: () => _submit(_search.text),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final ordered = _recentlyOpenedSources(ref);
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
      color: WindowCaptionScope.maybeOf(context) == null
          ? scheme.surfaceContainerLow
          : Colors.transparent,
      child: SizedBox(
        width: AppSidebar.width,
        child: SafeArea(
          right: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.escape): _clear,
                  },
                  child: AppTextField(
                    key: const ValueKey('sidebar-search'),
                    controller: _search,
                    focusNode: _focus,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _submit,
                    hintText: '搜索',
                    compact: true,
                    prefix: const Icon(Icons.search, size: 20),
                    suffix: Padding(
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
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    item(
                      SidebarItem.library,
                      Icons.bookmark_border,
                      Icons.bookmark,
                      '收藏',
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
                          AppButton(
                            variant: AppButtonVariant.text,
                            key: const ValueKey('sidebar-manage'),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: AppSelectionButton(
        selected: selected,
        onPressed: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: 24,
              child: Center(child: AppIcons.widget(context, leading)),
            ),
            Expanded(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}
