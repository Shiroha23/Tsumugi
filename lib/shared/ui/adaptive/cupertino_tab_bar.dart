part of 'adaptive.dart';

/// 底部标签栏（ios.md §3.1）。
class _CupertinoNavigationBar extends StatelessWidget {
  const _CupertinoNavigationBar({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AppNavigationDestination> destinations;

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
      onTap: onDestinationSelected,
      items: [
        for (final destination in destinations)
          BottomNavigationBarItem(
            // 未选中也用实心图标（ios.md §3.1）。
            icon: destination.selectedIcon ?? destination.icon,
            label: destination.label,
          ),
      ],
    );
    // 高度固定，文字不随字号放大，与 UITabBar 相同（§8）。
    return MediaQuery.withNoTextScaling(child: bar);
  }
}

class _NativeTabBar extends StatelessWidget {
  const _NativeTabBar({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AppNavigationDestination> destinations;

  // iOS 26.5、390 宽的模拟器上量得（ios.md §3.1）。
  static const _margin = 21.0;
  static const _height = 62.0;

  /// 控件包在胶囊上方给选中效果留的空位。
  static const _top = 14.0;

  @override
  Widget build(BuildContext context) {
    Widget node({
      required String label,
      required int index,
      required bool selected,
      required VoidCallback onTap,
    }) => Semantics(
      container: true,
      button: true,
      selected: selected,
      label: context.l10n.tabPosition(label, index + 1, destinations.length),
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
            currentIndex: selectedIndex,
            onTap: onDestinationSelected,
            tint: AppleColors.blue.resolveFrom(context),
            iconSize: 18,
            // 换页时随旧页一起移动（ios.md §7），不要整个藏起来。
            autoHideOnPageTransition: false,
            // 弹出表单时留在原处，被表单盖住、一起变暗，与系统相同。
            autoHideOnModal: false,
            items: [
              for (final destination in destinations)
                n.CNTabBarItem(
                  label: destination.label,
                  // 未选中也用实心图标（ios.md §3.1）。
                  icon: _symbol(
                    _iconOf(destination.selectedIcon ?? destination.icon),
                    size: 18,
                  ),
                  customIcon: _glyph(
                    _iconOf(destination.selectedIcon ?? destination.icon),
                  ),
                ),
            ],
          ),
        ),
        Positioned(
          left: _margin,
          right: _margin,
          top: _top,
          height: _height,
          child: Row(
            children: [
              for (final (index, destination) in destinations.indexed)
                Expanded(
                  child: node(
                    label: destination.label,
                    index: index,
                    selected: index == selectedIndex,
                    onTap: () => onDestinationSelected(index),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
