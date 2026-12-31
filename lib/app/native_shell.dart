import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/library/native_library.dart';
import '../features/me/native_me.dart';
import '../features/search/native_search.dart';
import '../features/source_home/source_home_routes.dart';
import '../features/sources/native_sources.dart';
import '../features/sources/sources_routes.dart';
import '../l10n/l10n.dart';
import '../shared/ui/cupertino_pad.dart';
import '../shared/ui/cupertino_search_bar.dart';
import '../shared/ui/native/native_bar.dart';
import '../shared/ui/native/native_ui.dart';
import 'native_sidebar.dart';

/// iOS 26 起的外壳（docs/design/ios.md §13）：标签栏（iPad 为侧边栏）、四个标签页与
/// 它们里面的换页是同一棵 SwiftUI 树，占满窗口。路由里的分支只记住选中了哪个标签；
/// 其他页面由路由盖在上面打开。
class NativeShell extends ConsumerStatefulWidget {
  const NativeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<NativeShell> createState() => _NativeShellState();
}

class _NativeShellState extends ConsumerState<NativeShell> {
  final _search = NativeSearchPage();

  /// 与路由分支的顺序相同。
  late final List<({String id, String icon, NativePage page})> _tabs = [
    (id: 'library', icon: 'bookmark.fill', page: NativeLibraryPage()),
    (id: 'sources', icon: 'square.stack.3d.up.fill', page: NativeSourcesPage()),
    (id: 'me', icon: 'person.fill', page: NativeMePage()),
    (id: 'search', icon: 'magnifyingglass', page: _search),
  ];

  /// iPad 侧边栏的显示状态，由系统报告；为 null 时由系统按方向决定。
  BloomNativeNavigationSplitVisibility? _sidebar;

  /// 离开还开着下级页的标签时加一：系统不会撤下已推入的页面，要重建整个分栏。
  int _splits = 0;
  int? _tab;
  bool? _landscape;

  @override
  void initState() {
    super.initState();
    _search.onManageSources = () =>
        _open((tab: 'sources', route: SourcesRoutes.manage));
    for (final tab in _tabs) {
      tab.page.onChanged = () {
        if (mounted) setState(() {});
      };
    }
  }

  @override
  void dispose() {
    for (final tab in _tabs) {
      tab.page.dispose();
    }
    super.dispose();
  }

  /// 从侧边栏等处选中一项：历史、下载等直接打开标签里的那一页。
  void _open(NativeSidebarEntry entry) {
    final page = _tabs.firstWhere((tab) => tab.id == entry.tab).page;
    if (page is NativeStackPage) {
      page.go([?entry.route]);
    }
    _select(entry.tab);
  }

  void _select(String id) {
    final index = _tabs.indexWhere((tab) => tab.id == id);
    if (index != widget.shell.currentIndex) {
      widget.shell.goBranch(index);
    } else if (_tabs[index].page == _search) {
      _search.focus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final pad = CupertinoPadScope.fits(media.size);
    final sidebar = pad ? _sidebarWidth(media.size) : 0.0;
    final view = MediaQuery(
      // 页面按窗口宽度排版，侧边栏在旁边时换成剩下的宽度。
      data: media.copyWith(
        size: Size(media.size.width - sidebar, media.size.height),
      ),
      child: CupertinoPadScope(
        sidebar: sidebar > 0,
        inset: 0,
        tabsWidth: 0,
        child: Consumer(
          builder: (context, ref, _) => BloomNativeView(
            child:
                (pad && _beside(media.size)
                        ? _split(context, ref)
                        : _tabBar(context, ref, pad: pad))
                    .colorScheme(
                      Theme.of(context).brightness == Brightness.dark
                          ? BloomNativeColorScheme.dark
                          : BloomNativeColorScheme.light,
                    ),
          ),
        ),
      ),
    );
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 路由要求分支的导航器在树里；里面是空页面。
          Offstage(child: widget.shell),
          if (pad)
            CallbackShortcuts(
              bindings: {
                for (final key in [
                  LogicalKeyboardKey.keyK,
                  LogicalKeyboardKey.keyF,
                ])
                  SingleActivator(key, meta: true): () => _select('search'),
              },
              child: Focus(autofocus: true, child: view),
            )
          else
            view,
          Consumer(
            builder: (context, ref, _) => NativeBarActions.overlay(
              context,
              page: _pageId,
              groups: _tabs[widget.shell.currentIndex].page.bar(context, ref),
            ),
          ),
          NativeBarTitle(
            _tabs[widget.shell.currentIndex].page.barTitle(context),
          ),
          Consumer(
            builder: (context, ref, _) => _listSearch(
              context,
              _tabs[widget.shell.currentIndex].page.search(context, ref),
              start: sidebar,
              tabBar: !pad,
            ),
          ),
        ],
      ),
    );
  }

  /// 当前标签与其中打开的页面。
  String get _pageId {
    final tab = _tabs[widget.shell.currentIndex];
    return [
      tab.id,
      if (tab.page case final NativeStackPage page) ...page.path,
    ].join(' ');
  }

  /// 列表底部的搜索框（ios.md §4.5）：在标签栏上方，键盘弹出时在键盘上方。
  /// 系统的搜索框不能加到标签内的下级页，这里用应用的玻璃搜索框叠上去。
  Widget _listSearch(
    BuildContext context,
    NativeListSearch? search, {
    required double start,
    required bool tabBar,
  }) {
    final media = MediaQuery.of(context);
    final rest = media.padding.bottom + (tabBar ? _tabBarHeight : 8);
    // iPad 上与列表的卡片同宽。
    final free = media.size.width - start - media.padding.horizontal - 648;
    final inset = math.max(nativePageInset, free / 2);
    return Positioned(
      left: start + media.padding.left + inset,
      right: media.padding.right + inset,
      bottom: math.max(rest, media.viewInsets.bottom + 8),
      height: cupertinoSearchHeight(context, bottom: true),
      child: AnimatedSwitcher(
        duration: media.disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 200),
        child: search == null
            ? const SizedBox.shrink()
            : CupertinoListSearch(
                key: ValueKey(_pageId),
                controller: search.controller,
                hintText: search.placeholder,
                onChanged: search.onChanged,
              ),
      ),
    );
  }

  /// iOS 26 浮动标签栏从安全区往上占的高度（胶囊 48，加上与搜索框的间距 14）。
  static const _tabBarHeight = 62.0;

  /// 横屏且放得下时用分栏；iPad 竖屏是顶部标签栏，侧边栏由系统盖在内容上（ios.md §3.3）。
  static bool _beside(Size window) =>
      window.width > window.height && CupertinoPadScope.tiles(window);

  BloomNativeNode _tabBar(
    BuildContext context,
    WidgetRef ref, {
    required bool pad,
  }) {
    final l10n = context.l10n;
    final labels = [l10n.library, l10n.sources, l10n.me, l10n.search];
    return BloomNativeTabs(
      selectedId: _tabs[widget.shell.currentIndex].id,
      onSelected: _select,
      sidebarAdaptable: pad,
      // 系统的侧边栏只列标签，各个源、历史与下载接在下面。
      sidebarFooter: !pad
          ? null
          : nativeSidebarFooter(
              context,
              ref,
              onSelected: _open,
              onSource: (id) => context.push(SourceHomeRoutes.path(id)),
            ),
      tabs: [
        for (final (i, tab) in _tabs.indexed)
          BloomNativeTab(
            id: tab.id,
            label: labels[i],
            customizable: false,
            icon: tab.icon,
            child: tab.page.build(context, ref),
          ),
      ],
    );
  }

  /// 侧边栏与内容并排时占的宽度；窗口不够宽时由系统盖在内容上，不占。
  double _sidebarWidth(Size window) {
    final landscape = window.width > window.height;
    // 转动后侧边栏重新由系统决定。
    if (landscape != _landscape) _sidebar = null;
    _landscape = landscape;
    final beside =
        _beside(window) &&
        switch (_sidebar) {
          null || BloomNativeNavigationSplitVisibility.automatic => true,
          BloomNativeNavigationSplitVisibility.detailOnly => false,
          _ => true,
        };
    return beside ? CupertinoPadScope.contentStart : 0;
  }

  BloomNativeNode _split(BuildContext context, WidgetRef ref) {
    final index = widget.shell.currentIndex;
    if (_tab case final last? when last != index) {
      if (_tabs[last].page case final NativeStackPage page
          when page.path.isNotEmpty) {
        _splits++;
      }
    }
    _tab = index;
    final tab = _tabs[index];
    final page = tab.page;
    final path = page is NativeStackPage ? page.path : const <String>[];
    return BloomNativeNavigationSplitView(
      sidebarWidth: CupertinoPadScope.contentStart,
      visibility: _sidebar ?? BloomNativeNavigationSplitVisibility.automatic,
      onVisibilityChanged: (value) => setState(
        () => _sidebar = BloomNativeNavigationSplitVisibility.values
            .where((v) => v.name == value)
            .firstOrNull,
      ),
      sidebar: nativeSidebar(
        context,
        ref,
        selected: (tab: tab.id, route: path.firstOrNull),
        onSelected: _open,
        onSource: (id) => context.push(SourceHomeRoutes.path(id)),
      ),
      detail: BloomNativeStack(
        children: [
          // 各标签的标识不同，换标签时系统不会沿用上一个的换页记录。
          page.build(context, ref).padding(0, key: tab.id),
        ],
      ),
    ).padding(0, key: 'split-$_splits');
  }
}
