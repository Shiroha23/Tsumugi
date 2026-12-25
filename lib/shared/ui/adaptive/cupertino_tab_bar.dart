part of 'adaptive.dart';

/// 底部标签栏（ios.md §3.1）。[onSearch] 非空时右侧多一个独立的搜索。
class _CupertinoNavigationBar extends StatelessWidget {
  const _CupertinoNavigationBar({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
    this.onSearch,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AppNavigationDestination> destinations;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) {
    // UITabBar 最少两个标签、最多五个。
    if (AppNativeControls.of(context) &&
        destinations.length >= 2 &&
        destinations.length <= 5) {
      return _NativeTabBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onDestinationSelected,
        destinations: destinations,
        onSearch: onSearch,
      );
    }
    final colors = AppColors.of(context);
    final bar = c.CupertinoTabBar(
      currentIndex: selectedIndex,
      iconSize: 26,
      inactiveColor: colors.highContrast
          ? colors.textSecondary
          : c.CupertinoColors.inactiveGray,
      activeColor: AppleColors.blue.resolveFrom(context),
      onTap: (index) => index == destinations.length
          ? onSearch!()
          : onDestinationSelected(index),
      items: [
        for (final destination in destinations)
          BottomNavigationBarItem(
            icon: destination.icon,
            activeIcon: destination.selectedIcon,
            label: destination.label,
          ),
        if (onSearch != null)
          const BottomNavigationBarItem(
            icon: Icon(Icons.search_rounded),
            label: '搜索',
          ),
      ],
    );
    // 高度固定，文字不随字号放大，与 UITabBar 相同（§8）。
    return MediaQuery.withNoTextScaling(child: bar);
  }
}

class _NativeTabBar extends StatefulWidget {
  const _NativeTabBar({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
    this.onSearch,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AppNavigationDestination> destinations;
  final VoidCallback? onSearch;

  @override
  State<_NativeTabBar> createState() => _NativeTabBarState();
}

class _NativeTabBarState extends State<_NativeTabBar> {
  final _search = n.CNTabBarSearchController();

  // iOS 26.5、390 宽的模拟器上量得（ios.md §3.1）。
  static const _margin = 21.0;
  static const _height = 62.0;
  static const _gap = 8.0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _onSearch(bool active) {
    if (!active) return;
    widget.onSearch!();
    // 搜索是单独的页面，标签栏的选中项回到原来的标签。
    _search.deactivateSearch();
  }

  @override
  Widget build(BuildContext context) {
    final destinations = widget.destinations;
    final searchable = widget.onSearch != null;
    final count = destinations.length + (searchable ? 1 : 0);
    Widget node({
      required String label,
      required int index,
      required bool selected,
      required VoidCallback onTap,
    }) => Semantics(
      container: true,
      button: true,
      selected: selected,
      label: '$label，第 ${index + 1} 个标签，共 $count 个',
      onTap: onTap,
      // 不接触摸，点按落到下面的系统标签栏。
      child: const SizedBox.expand(),
    );
    return Stack(
      children: [
        // 引擎的读屏命中测试先返回下面的滚动列表，系统标签栏的元素摸不到，
        // 改由下面这组语义节点代替（ios.md §8「原生控件的读屏」）。
        ExcludeSemantics(
          child: n.CNTabBar(
            currentIndex: widget.selectedIndex,
            onTap: widget.onDestinationSelected,
            tint: AppleColors.blue.resolveFrom(context),
            iconSize: 18,
            searchController: _search,
            searchItem: searchable
                ? n.CNTabBarSearchItem(
                    label: '搜索',
                    placeholder: '搜索',
                    automaticallyActivatesSearch: false,
                    onSearchActiveChanged: _onSearch,
                  )
                : null,
            items: [
              for (final destination in destinations)
                n.CNTabBarItem(
                  label: destination.label,
                  icon: _symbol(_iconOf(destination.icon), size: 18),
                  customIcon: _glyph(_iconOf(destination.icon)),
                  activeIcon: _symbol(
                    _iconOf(destination.selectedIcon),
                    size: 18,
                  ),
                  activeCustomIcon: _glyph(_iconOf(destination.selectedIcon)),
                ),
            ],
          ),
        ),
        Positioned(
          left: _margin,
          right: _margin,
          top: 0,
          height: _height,
          child: Row(
            children: [
              for (final (index, destination) in destinations.indexed)
                Expanded(
                  child: node(
                    label: destination.label,
                    index: index,
                    selected: index == widget.selectedIndex,
                    onTap: () => widget.onDestinationSelected(index),
                  ),
                ),
              if (searchable) ...[
                const SizedBox(width: _gap),
                SizedBox(
                  width: _height,
                  child: node(
                    label: '搜索',
                    index: count - 1,
                    selected: false,
                    onTap: widget.onSearch!,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
