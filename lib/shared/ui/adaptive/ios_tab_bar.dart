import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import 'adaptive.dart';
import 'apple_native.dart';
import 'ios_page.dart';

typedef IosTab = ({IconData icon, IconData selected, String label});

class IosTabBar extends StatelessWidget {
  const IosTabBar({
    super.key,
    required this.tabs,
    required this.index,
    required this.onTap,
    required this.glass,
    required this.compact,
    required this.onSearch,
  });

  final List<IosTab> tabs;
  final int index;
  final ValueChanged<int> onTap;
  final bool glass;
  final bool compact;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final surface = iosGroupSurface(context);
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return ValueListenableBuilder<bool>(
      valueListenable: CNAccessibility.reduceTransparency,
      builder: (context, opaque, _) {
        if (glass) {
          return ColoredBox(
            color: opaque ? surface : Colors.transparent,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                (bottom - 8).clamp(8, 50),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: LayoutBuilder(
                      builder: (context, constraints) => AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        width: compact
                            ? constraints.maxWidth * 0.8
                            : constraints.maxWidth,
                        child: CNTabBar(
                          items: [
                            for (final tab in tabs) _nativeItem(context, tab),
                          ],
                          tint: colors.accent,
                          backgroundColor: opaque ? surface : null,
                          height: 54,
                          currentIndex: index,
                          onTap: onTap,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CNButton.icon(
                    key: const ValueKey('search-entry'),
                    customIcon: CupertinoIcons.search,
                    semanticLabel: '搜索书架和所有源',
                    config: const CNButtonConfig(width: 50, minHeight: 50),
                    onPressed: onSearch,
                  ),
                ],
              ),
            ),
          );
        }
        final bar = DecoratedBox(
          key: const ValueKey('ios-frosted-tab-surface'),
          decoration: BoxDecoration(
            color: surface.withValues(alpha: opaque ? 1 : 0.75),
            border: Border(top: BorderSide(color: colors.divider, width: 0.5)),
          ),
          child: Padding(
            padding: EdgeInsets.only(bottom: bottom),
            child: Row(
              children: [
                for (final (i, tab) in tabs.indexed)
                  Expanded(
                    child: Semantics(
                      selected: i == index,
                      child: CupertinoButton(
                        minimumSize: const Size.square(50),
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        foregroundColor: i == index
                            ? colors.accent
                            : colors.textSecondary,
                        onPressed: () => onTap(i),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppIcon(
                              i == index ? tab.selected : tab.icon,
                              size: 24,
                            ),
                            Text(
                              tab.label,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
        return ClipRect(
          child: opaque
              ? bar
              : BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                  child: bar,
                ),
        );
      },
    );
  }
}

CNTabBarItem _nativeItem(BuildContext context, IosTab tab) {
  final icon = adaptiveIcon(context, tab.icon);
  final selected = adaptiveIcon(context, tab.selected);
  final symbol = _tabSymbol(icon);
  final activeSymbol = _tabSymbol(selected);
  return CNTabBarItem(
    label: tab.label,
    semanticLabel: tab.label,
    icon: symbol,
    activeIcon: activeSymbol,
    customIcon: symbol == null ? icon : null,
    activeCustomIcon: activeSymbol == null ? selected : null,
  );
}

CNSymbol? _tabSymbol(IconData icon) => switch (icon) {
  CupertinoIcons.book => const CNSymbol('book'),
  CupertinoIcons.book_fill => const CNSymbol('book.fill'),
  CupertinoIcons.cube => const CNSymbol('cube'),
  CupertinoIcons.cube_fill => const CNSymbol('cube.fill'),
  CupertinoIcons.person => const CNSymbol('person'),
  CupertinoIcons.person_fill => const CNSymbol('person.fill'),
  _ => null,
};

/// The compact glass shell supplies the global search entry.
class IosTabSearchScope extends InheritedWidget {
  const IosTabSearchScope({super.key, required super.child});

  static bool isAvailable(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<IosTabSearchScope>() != null;

  @override
  bool updateShouldNotify(IosTabSearchScope oldWidget) => false;
}
