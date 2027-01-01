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
import '../features/sources/source_monogram.dart';
import '../features/sources/sources_routes.dart';
import '../shared/ui/adaptive/adaptive.dart';
import '../shared/ui/app_icons.dart';
import '../shared/ui/fluent_layout.dart';
import '../shared/ui/platform_style.dart';
import '../shared/widgets/window_class.dart';
import '../sources/registry/providers.dart';
import 'back_navigation.dart';
import 'fluent_global_search_box.dart';
import 'fluent_sidebar_motion.dart';
import '../l10n/l10n.dart';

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

/// Windows ≥ 1008 时用户是否把导航窗格收成了图标条；只在本次运行内有效。
final fluentPaneCollapsedProvider = NotifierProvider<RailCollapsed, bool>(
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

List<AppNavigationDestination> _railDestinations(
  BuildContext context,
  List<SidebarItem> items,
) => [
  for (final item in items)
    if (switch (item) {
          SidebarItem.library => AppDestinations(context.l10n).all[0],
          SidebarItem.sources => AppDestinations(context.l10n).all[1],
          SidebarItem.settings => AppDestinations(context.l10n).all[2],
          SidebarItem.history => (
            icon: Icons.history_rounded,
            selected: Icons.history_rounded,
            label: context.l10n.history,
          ),
          SidebarItem.downloads => (
            icon: Icons.download_outlined,
            selected: Icons.download_rounded,
            label: context.l10n.downloads,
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

  static const fluentWidth = 320.0;
  static const fluentCompactWidth = 48.0;

  @override
  ConsumerState<AppSidebar> createState() => _AppSidebarState();
}

class _AppSidebarState extends ConsumerState<AppSidebar>
    with SingleTickerProviderStateMixin {
  final _nativeView = GlobalKey<f.NavigationViewState>();
  final _fadeView = GlobalKey<f.NavigationViewState>();
  bool _useReducedPane = false;
  GlobalKey<f.NavigationViewState> get _view =>
      _useReducedPane ? _fadeView : _nativeView;
  final _paneScroll = ScrollController();
  final _indicatorAnchors = <Key, GlobalKey>{};
  late final _headerMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: 1,
  );
  void _togglePane() {
    if (fluentPaneMode(context) == f.PaneDisplayMode.expanded) {
      ref.read(fluentPaneCollapsedProvider.notifier).toggle();
    } else {
      _view.currentState?.togglePane();
    }
  }

  bool _dismissPane() {
    final view = _view.currentState;
    if (view == null ||
        view.displayMode == f.PaneDisplayMode.expanded ||
        !view.isPaneOpen) {
      return false;
    }
    view.closePane();
    return true;
  }

  WindowPaneActions _captionActions(bool enabled) =>
      (toggle: _togglePane, dismiss: _dismissPane, enabled: enabled);
  WindowPaneToggleController? _captionToggle;
  WindowSearchController? _captionSearch;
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
    _headerMotion.dispose();
    final captionToggle = _captionToggle;
    final captionSearch = _captionSearch;
    final search = _search;
    final ownFocus = _ownFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (captionToggle?.attached == true &&
          captionToggle!.value?.toggle == _togglePane) {
        captionToggle.value = null;
      }
      if (captionSearch?.attached == true &&
          captionSearch!.value?.controller == search) {
        captionSearch.value = null;
      }
      // 标题栏这一帧还在用它们，等它放手后再释放。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        search.dispose();
        ownFocus?.dispose();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
    _paneScroll.dispose();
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
    if (_captionSearch != null) _leaveCaptionSearch();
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

  /// 标题栏在页面之外，离开搜索框时把焦点还给页面。
  void _leaveCaptionSearch() =>
      _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);

  void _escapeCaptionSearch() {
    _search.clear();
    _leaveCaptionSearch();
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
    if (_captionSearch != null) {
      _view.currentState?.closePane();
      if (_focus.context != null) {
        _focus.requestFocus();
      } else {
        openSearchPage(context, widget.location);
      }
      return;
    }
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
    sections: [
      (title: null, destinations: _railDestinations(context, _railRoots)),
    ],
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
          hintText: context.l10n.searchLibraryAndSources,
          onSubmitted: (query) {
            if (query.trim().isEmpty) return;
            close?.call();
            _submit(query);
          },
        ),
      ),
      sections: [
        (title: null, destinations: _railDestinations(context, _railItems)),
        if (shown.isNotEmpty)
          (
            title: context.l10n.frequentSources,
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
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _materialRail(context, _recentlyOpenedSources(ref));
    }
    final location = _fluentSelectionLocation();
    final selected = sidebarSelection(location, fluent: true);
    final selectedSource = sidebarSourceOf(location);
    final sources = ref.watch(exploreSourcesProvider).value ?? const [];

    final wide = fluentPaneMode(context) == f.PaneDisplayMode.expanded;
    final captionScope = WindowCaptionScope.maybeOf(context);
    final captionToggle = captionScope?.paneToggle;
    final toggleInCaption = captionToggle != null;
    // 没有自定义标题栏时窗格里不放切换按钮，宽窗口始终展开。
    final mode =
        wide && toggleInCaption && ref.watch(fluentPaneCollapsedProvider)
        ? f.PaneDisplayMode.compact
        : fluentPaneMode(context);
    final fluent = f.FluentTheme.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    _useReducedPane = reduce && !wide;
    final indicatorColor = fluent.accentColor.defaultBrushFor(
      fluent.brightness,
    );
    final captionSearch = _captionSearch = captionScope?.search;
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (captionToggle != null) {
      _captionToggle = captionToggle;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !captionToggle.attached) return;
        // 对话框打开时按钮停用但仍显示；被别的页面盖住时由那个页面的侧栏接手。
        if (current || captionToggle.value?.toggle == _togglePane) {
          captionToggle.value = _captionActions(current);
        }
      });
    }
    if (captionSearch != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !captionSearch.attached) return;
        captionSearch.value = (
          controller: _search,
          focusNode: _focus,
          onSubmitted: _submit,
          onEscape: _escapeCaptionSearch,
          // 对话框或菜单打开时与页面一起停用。
          enabled: current,
        );
      });
    }
    final entries = fluentSidebarSources(sources, sidebarSourceLimit);
    int? index;
    Key? selection;
    final anchorKeys = <Key>{};
    const iconColumnInset = 4.0;
    const iconColumnWidth = AppSidebar.fluentCompactWidth - 2 * iconColumnInset;
    const titleStart = iconColumnInset + iconColumnWidth + 4;
    // NavigationViewItemButtonMargin 4,2: the item background starts at the icon
    // column, so the icon keeps its 40 px slot in both pane states.
    const itemMargin = iconColumnInset;
    const iconSlotWidth = iconColumnWidth;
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
          style: fluent.typography.body,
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
      fixed(
        SidebarItem.library,
        'L',
        context.l10n.library,
        Icons.bookmark_border,
      ),
      fixed(SidebarItem.history, 'H', context.l10n.history, Icons.history),
      fixed(
        SidebarItem.downloads,
        'D',
        context.l10n.downloads,
        Icons.download_outlined,
      ),
      if (entries.isNotEmpty)
        f.PaneItemWidgetAdapter(
          applyPadding: false,
          child: FluentSidebarHeader(
            context.l10n.sources,
            key: const ValueKey('sidebar-source-header'),
            compact: mode == f.PaneDisplayMode.compact && !_useReducedPane,
            motion: _headerMotion,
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
      fixed(
        SidebarItem.sources,
        'S',
        context.l10n.manageSources,
        Icons.apps_outlined,
      ),
      fixed(
        SidebarItem.settings,
        'G',
        context.l10n.settings,
        Icons.settings_outlined,
      ),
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
            header: _headerMotion,
            color: indicatorColor,
            child: f.NavigationView(
              key: _view,
              compactPaneUsesOverlay: !wide,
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
                toggleable: !wide,
                toggleButton: toggleInCaption || wide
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
                // 有自定义标题栏时搜索框在标题栏（windows.md §3）。
                autoSuggestBoxReplacement: captionSearch != null
                    ? null
                    : f.Tooltip(
                        message: context.l10n.searchWithShortcut,
                        child: Icon(
                          f.WindowsIcons.search,
                          size: 16,
                          semanticLabel: context.l10n.search,
                        ),
                      ),
                autoSuggestBox: captionSearch != null
                    ? null
                    : FluentGlobalSearchBox(
                        data: (
                          controller: _search,
                          focusNode: _focus,
                          onSubmitted: _submit,
                          onEscape: _clear,
                          enabled: true,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
