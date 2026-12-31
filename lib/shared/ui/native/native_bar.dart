import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:material_ui/material_ui.dart';

import '../../theme/cupertino_tokens.dart';
import '../cupertino_pad.dart';
import 'native_ui.dart';

/// 导航栏右侧的一个按钮：图标（[symbol]）或文字（[text]）。
class NativeBarItem {
  const NativeBarItem({
    required this.label,
    this.symbol,
    this.text,
    this.onPressed,
    this.menu,
    this.badge = 0,
    this.busy = false,
    this.prominent = false,
  }) : assert((symbol == null) != (text == null));

  /// 读屏念的名称。
  final String label;
  final String? symbol;
  final String? text;
  final VoidCallback? onPressed;

  /// 不为 null 时点按弹出系统菜单。
  final List<BloomNativeNode>? menu;

  /// 右上角的数字，0 时不显示。
  final int badge;

  /// 正在进行，图标换成加载指示。
  final bool busy;

  /// 蓝底，用于完成编辑。
  final bool prominent;
}

/// 标签内各页导航栏右侧的按钮（docs/design/ios.md §13）。
///
/// 控件包的 `NavigationStack` 不能给里面的页面加按钮，所以用单独一块系统视图
/// 叠在导航栏的位置，按钮本身仍是系统玻璃。
class NativeBarActions extends StatelessWidget {
  const NativeBarActions({super.key, required this.groups});

  /// 每组共用一块玻璃。
  final List<List<NativeBarItem>> groups;

  static const _height = 44.0;
  static const _gap = 12.0;
  static const _textInset = 14.0;

  /// 与窗口右边的距离：iPhone 16，iPad 10（ios.md §3.2、§3.3）。
  static double _edge(BuildContext context) =>
      CupertinoPadScope.fits(MediaQuery.sizeOf(context)) ? 10 : nativePageInset;

  static double _itemWidth(BuildContext context, NativeBarItem item, int n) =>
      switch (item.text) {
        final text? => nativeTextWidth(context, text) + 2 * _textInset,
        null => _iconWidth(n),
      };

  /// 两个图标各宽 48；三个时收窄，居中的标题才不会贴着按钮。
  static double _iconWidth(int n) => n == 2 ? 48 : _height;

  static double _titleWidth(BuildContext context, String text) =>
      nativeTextWidth(context, text, weight: FontWeight.w600);

  /// 有 [icons] 个图标按钮时放得下的标题：系统不知道右侧叠了按钮，不会自己让开。
  static String fitTitle(BuildContext context, String title, int icons) {
    final media = MediaQuery.of(context);
    // 标题居中，两侧各留出按钮较多的一边。
    final side = _edge(context) + _iconWidth(icons) * icons + _gap;
    final room = media.size.width - media.padding.horizontal - 2 * side;
    if (_titleWidth(context, title) <= room) return title;
    final characters = title.characters;
    var (low, high) = (0, characters.length);
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      final text = '${characters.take(middle)}…';
      _titleWidth(context, text) <= room ? low = middle : high = middle - 1;
    }
    return '${characters.take(low)}…';
  }

  BloomNativeNode _item(
    BuildContext context,
    NativeBarItem item,
    int index,
    double width,
  ) {
    final enabled = item.menu != null || item.onPressed != null;
    final color = item.prominent
        ? CupertinoColors.white
        : (enabled ? CupertinoColors.label : CupertinoColors.tertiaryLabel)
              .resolveFrom(context);
    final face =
        (item.busy
                ? BloomNativeProgress()
                : item.text != null
                ? BloomNativeText(item.text!, color: color, maxLines: 1)
                : BloomNativeSymbol(item.symbol!, size: 19, color: color))
            .frame(width: width, height: _height)
            // 系统按钮只有画了东西的地方点得到。
            .background(
              item.prominent
                  ? CupertinoColors.systemBlue.resolveFrom(context)
                  : const Color(0x05808080),
            );
    final key = '$index/${item.symbol ?? 'text'}';
    return switch (item.menu) {
      final menu? => nativeMenu(
        key: key,
        label: item.label,
        face: face,
        children: menu,
      ),
      null => BloomNativeButton(
        key: key,
        label: item.label,
        style: BloomNativeButtonStyle.plain,
        onPressed: item.busy ? null : item.onPressed,
        child: face,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final widths = [
      for (final group in groups)
        [for (final item in group) _itemWidth(context, item, group.length)],
    ];
    // 角标的中心：图标中心右 10、上 10；文字按钮的在胶囊右上角内 7、5。
    final badges = <(double right, double top, int count)>[];
    var right = 0.0;
    for (var g = groups.length - 1; g >= 0; g--) {
      for (var i = groups[g].length - 1; i >= 0; i--) {
        final (item, width) = (groups[g][i], widths[g][i]);
        if (item.badge > 0) {
          badges.add(
            item.text != null
                ? (right + 7, 5, item.badge)
                : (right + width / 2 - 10, _height / 2 - 10, item.badge),
          );
        }
        right += width;
      }
      if (g > 0) right += _gap;
    }
    return SizedBox(
      width: right,
      height: _height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: BloomNativeView(
              child:
                  BloomNativeRow(
                    spacing: _gap,
                    children: [
                      for (final (g, group) in groups.indexed)
                        BloomNativeGlass(
                          key: '$g',
                          shape: BloomNativeGlassShape.capsule,
                          interactive: true,
                          child: BloomNativeRow(
                            spacing: 0,
                            children: [
                              for (final (i, item) in group.indexed)
                                _item(context, item, i, widths[g][i]),
                            ],
                          ).clip(cornerRadius: _height / 2),
                        ),
                    ],
                  ).colorScheme(
                    Theme.of(context).brightness == Brightness.dark
                        ? BloomNativeColorScheme.dark
                        : BloomNativeColorScheme.light,
                  ),
            ),
          ),
          for (final (x, y, count) in badges)
            Positioned(
              right: x - 9,
              top: y - 9,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Container(
                    height: 18,
                    constraints: const BoxConstraints(minWidth: 18),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: AppleColors.red.resolveFrom(context),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      count > 99 ? '99+' : '$count',
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFFFFFFF),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 把 [groups] 叠在导航栏右侧；[page] 变化时淡入淡出。
  static Widget overlay(
    BuildContext context, {
    required String page,
    required List<List<NativeBarItem>> groups,
  }) {
    final padding = MediaQuery.paddingOf(context);
    return Positioned(
      top: padding.top,
      right: math.max(padding.right, 0) + _edge(context),
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topRight,
          children: [...previous, ?current],
        ),
        child: groups.isEmpty
            ? SizedBox.shrink(key: ValueKey(page))
            : NativeBarActions(key: ValueKey(page), groups: groups),
      ),
    );
  }
}

/// 源、我的的大标题，叠在导航栏那一行（ios.md §13「大标题」）。
class NativeBarTitle extends StatelessWidget {
  const NativeBarTitle(this.title, {super.key});

  /// 为 null 时淡出。
  final String? title;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    final padding = MediaQuery.paddingOf(context);
    final height = math.max(
      NativeBarActions._height,
      MediaQuery.textScalerOf(context).scale(41),
    );
    return Positioned(
      top: padding.top,
      left: padding.left + nativePageInset,
      child: IgnorePointer(
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          child: title == null
              ? const SizedBox.shrink()
              : SizedBox(
                  key: ValueKey(title),
                  width:
                      nativeTextWidth(
                        context,
                        title,
                        size: 34,
                        weight: FontWeight.w700,
                      ) +
                      8,
                  height: height,
                  child: BloomNativeView(
                    child:
                        BloomNativeText(
                              title,
                              style: BloomNativeTextStyle.largeTitle,
                              bold: true,
                              maxLines: 1,
                            )
                            .frame(
                              expandWidth: true,
                              expandHeight: true,
                              alignment: BloomNativeAlignment.leading,
                            )
                            .colorScheme(
                              Theme.of(context).brightness == Brightness.dark
                                  ? BloomNativeColorScheme.dark
                                  : BloomNativeColorScheme.light,
                            ),
                  ),
                ),
        ),
      ),
    );
  }
}
