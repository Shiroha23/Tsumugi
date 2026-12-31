import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/library/native_library.dart';
import '../features/me/native_me.dart';
import '../features/search/native_search.dart';
import '../features/sources/native_sources.dart';
import '../l10n/l10n.dart';
import '../shared/ui/native/native_ui.dart';

/// iPhone 的外壳（docs/design/ios.md §13）：标签栏、四个标签页与它们里面的换页
/// 是同一棵 SwiftUI 树，占满窗口。路由里的分支只记住选中了哪个标签；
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
    (
      id: 'sources',
      icon: 'puzzlepiece.extension.fill',
      page: NativeSourcesPage(),
    ),
    (id: 'me', icon: 'person.fill', page: NativeMePage()),
    (id: 'search', icon: 'magnifyingglass', page: _search),
  ];

  @override
  void initState() {
    super.initState();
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
    final l10n = context.l10n;
    final labels = [l10n.library, l10n.sources, l10n.me, l10n.search];
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 路由要求分支的导航器在树里；里面是空页面。
          Offstage(child: widget.shell),
          BloomNativeView(
            child:
                BloomNativeTabs(
                  selectedId: _tabs[widget.shell.currentIndex].id,
                  onSelected: _select,
                  tabs: [
                    for (final (i, tab) in _tabs.indexed)
                      BloomNativeTab(
                        id: tab.id,
                        label: labels[i],
                        icon: tab.icon,
                        child: tab.page.build(context, ref),
                      ),
                  ],
                ).colorScheme(
                  Theme.of(context).brightness == Brightness.dark
                      ? BloomNativeColorScheme.dark
                      : BloomNativeColorScheme.light,
                ),
          ),
        ],
      ),
    );
  }
}
