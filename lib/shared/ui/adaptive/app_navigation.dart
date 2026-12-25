part of 'adaptive.dart';

class AppNavigationDestination {
  const AppNavigationDestination({
    required this.icon,
    required this.label,
    this.selectedIcon,
  });

  final Widget icon;
  final Widget? selectedIcon;
  final String label;
}

class AppNavigationBar extends StatelessWidget {
  const AppNavigationBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
    this.onSearch,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AppNavigationDestination> destinations;

  /// iOS：标签栏里多一个「搜索」。
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) => _material(context)
      ? _MaterialNavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: onDestinationSelected,
          destinations: destinations,
        )
      : _CupertinoNavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: onDestinationSelected,
          destinations: destinations,
          onSearch: onSearch,
        );
}

class AppTabBar extends StatefulWidget {
  const AppTabBar({
    super.key,
    required this.controller,
    required this.onTap,
    required this.tabs,
    this.selectedTabs,
  });

  final TabController controller;
  final ValueChanged<int> onTap;
  final List<Widget> tabs;
  final List<Widget>? selectedTabs;

  @override
  State<AppTabBar> createState() => _AppTabBarState();
}

class _AppTabBarState extends State<AppTabBar> {
  final _tabKeys = <GlobalKey>[];
  int? _previousIndex;
  TabController? _previousController;

  void _revealSelection(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = key.currentContext;
      final renderObject = context?.findRenderObject();
      if (context != null && renderObject != null) {
        Scrollable.of(context).position.ensureVisible(
          renderObject,
          alignment: 0.5,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 150),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final selected = widget.controller.index;
      if (_material(context)) {
        return TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          controller: widget.controller,
          onTap: widget.onTap,
          tabs: [
            for (final (index, tab) in widget.tabs.indexed)
              Tab(
                child: index == selected
                    ? (widget.selectedTabs?[index] ?? tab)
                    : tab,
              ),
          ],
        );
      }
      while (_tabKeys.length < widget.tabs.length) {
        _tabKeys.add(GlobalKey());
      }
      if (selected != _previousIndex ||
          widget.controller != _previousController) {
        _previousIndex = selected;
        _previousController = widget.controller;
        if (selected < widget.tabs.length) _revealSelection(_tabKeys[selected]);
      }
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          spacing: 4,
          children: [
            for (final (index, tab) in widget.tabs.indexed)
              AppSelectionButton(
                key: _tabKeys[index],
                selected: index == selected,
                onPressed: () {
                  widget.controller.index = index;
                  widget.onTap(index);
                },
                child: index == selected
                    ? (widget.selectedTabs?[index] ?? tab)
                    : tab,
              ),
          ],
        ),
      );
    },
  );
}
