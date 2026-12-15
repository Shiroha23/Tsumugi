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
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AppNavigationDestination> destinations;

  @override
  Widget build(BuildContext context) => _material(context)
      ? NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: onDestinationSelected,
          destinations: [
            for (final d in destinations)
              NavigationDestination(
                icon: AppIcons.widget(context, d.icon),
                selectedIcon: d.selectedIcon == null
                    ? null
                    : AppIcons.widget(context, d.selectedIcon!),
                label: d.label,
              ),
          ],
        )
      : Material(
          color: WindowCaptionScope.maybeOf(context) == null
              ? AppColors.of(context).sidebar
              : Colors.transparent,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                spacing: 4,
                children: [
                  for (final (index, destination) in destinations.indexed)
                    Expanded(
                      child: _DestinationButton(
                        destination: destination,
                        selected: index == selectedIndex,
                        onPressed: () => onDestinationSelected(index),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
}

class AppNavigationRail extends StatelessWidget {
  const AppNavigationRail({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AppNavigationDestination> destinations;

  @override
  Widget build(BuildContext context) => _material(context)
      ? NavigationRail(
          scrollable: true,
          labelType: NavigationRailLabelType.all,
          selectedIndex: selectedIndex,
          onDestinationSelected: onDestinationSelected,
          destinations: [
            for (final d in destinations)
              NavigationRailDestination(
                icon: AppIcons.widget(context, d.icon),
                selectedIcon: d.selectedIcon == null
                    ? null
                    : AppIcons.widget(context, d.selectedIcon!),
                label: Text(d.label),
              ),
          ],
        )
      : Material(
          color: WindowCaptionScope.maybeOf(context) == null
              ? AppColors.of(context).sidebar
              : Colors.transparent,
          child: SafeArea(
            right: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(8),
              child: IntrinsicWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    for (final (index, destination) in destinations.indexed)
                      _DestinationButton(
                        destination: destination,
                        selected: index == selectedIndex,
                        onPressed: () => onDestinationSelected(index),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
}

class _DestinationButton extends StatelessWidget {
  const _DestinationButton({
    required this.destination,
    required this.selected,
    required this.onPressed,
  });

  final AppNavigationDestination destination;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AppSelectionButton(
      selected: selected,
      onPressed: onPressed,
      foreground: selected ? colors.text : colors.textSecondary,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      textStyle: Theme.of(context).textTheme.labelMedium,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            AppIcons.widget(
              context,
              selected
                  ? destination.selectedIcon ?? destination.icon
                  : destination.icon,
            ),
            Text(destination.label, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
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
