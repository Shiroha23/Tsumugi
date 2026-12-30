part of 'adaptive.dart';

/// 导航栏上的一个按钮（ios.md §3.2）。
class AppBarItem {
  const AppBarItem({
    required this.label,
    this.icon,
    this.text,
    this.badge = 0,
    this.busy = false,
    this.onPressed,
    this.menu,
    this.prominent = false,
  }) : assert(icon != null || text != null);

  /// 导航栏的 `leading` 仍由各平台共用的 [AppIconButton] 声明。
  AppBarItem.fromButton(AppIconButton button)
    : this(
        label: button.label,
        icon: _iconOf(button.icon),
        onPressed: button.onPressed,
      );

  /// 读屏的名称。
  final String label;
  final IconData? icon;

  /// 有值时显示文字而不是图标。
  final String? text;

  /// 大于 0 时提示有几个可更新。
  final int badge;

  /// 正在进行：不可点；旧系统把图标换成活动指示器，系统工具栏里只变灰。
  final bool busy;
  final VoidCallback? onPressed;

  /// 非空时点按展开菜单，不用 [onPressed]。
  final List<AppMenuItem<VoidCallback>>? menu;

  /// 这一页的主操作：iOS 26 为系统蓝底的按钮，旧系统为加粗的文字。
  final bool prominent;
}

/// iOS 26 导航栏的按钮：返回与右侧按钮合在一个系统工具栏里，叠在导航栏上，
/// 标题两侧用 [leadingWidth] 与 [trailingWidth] 留出位置。
class NativeBarButtons extends StatelessWidget {
  const NativeBarButtons({
    super.key,
    this.leading,
    this.items = const [],
    required this.toolbarHeight,
  });

  final AppBarItem? leading;
  final List<AppBarItem> items;
  final double toolbarHeight;

  /// iPhone 导航栏的高度：按钮与标题占紧贴状态栏的 [rowHeight]，下面留白，滚动边缘
  /// 效果的分隔线在 [barHeight] 处（iOS 27「设置」的截图量得，ios.md §3.2）。
  static const rowHeight = 44.0;
  static const barHeight = 54.0;

  static const margin = 16.0;
  static const leadingWidth = margin + 44 + 8;

  /// 角标在 iOS 26 的工具栏上画不出来，数量改写在文字里；只有图标的按钮改为「更新 · N」。
  static String? _title(AppBarItem item, AppLocalizations l10n) =>
      switch (item) {
        AppBarItem(:final text, badge: > 0) => l10n.updatesBadge(
          text ?? l10n.update,
          item.badge,
        ),
        AppBarItem(:final text) => text,
      };

  static bool _isText(AppBarItem item) => item.text != null || item.badge > 0;

  static double trailingWidth(BuildContext context, List<AppBarItem> items) {
    if (items.isEmpty) return margin;
    var width = margin + 8;
    for (final (index, item) in items.indexed) {
      width += _gap(items, index) + _width(context, item);
    }
    return width;
  }

  /// 与前一个按钮的间隔。
  static double _gap(List<AppBarItem> items, int index) =>
      index > 0 && (_isText(items[index]) || _isText(items[index - 1]))
      ? 12
      : 0;

  static double _width(BuildContext context, AppBarItem item) {
    final title = _title(item, context.l10n);
    if (title == null) return 44;
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style: const TextStyle(fontFamily: appleSystemFont, fontSize: 17),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width + 32;
    painter.dispose();
    return width;
  }

  /// 读屏用的节点，与系统按钮同位置；不接触摸，点按落到系统按钮上。
  Widget _node(BuildContext context, AppBarItem item) {
    final menu = item.menu;
    final enabled = menu?.isNotEmpty ?? (item.onPressed != null && !item.busy);
    return Builder(
      builder: (context) => Semantics(
        container: true,
        button: true,
        enabled: enabled,
        label: item.badge > 0
            ? context.l10n.updatesBadgeLabel(item.label, item.badge)
            : item.label,
        onTap: !enabled
            ? null
            : menu == null
            ? item.onPressed
            : () => _openMenu(context, menu),
        child: SizedBox(width: _width(context, item), height: 44),
      ),
    );
  }

  static Future<void> _openMenu(
    BuildContext context,
    List<AppMenuItem<VoidCallback>> menu,
  ) async {
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final box = context.findRenderObject()! as RenderBox;
    final action = await _showCupertinoMenu(
      context,
      RelativeRect.fromRect(
        box.localToGlobal(Offset.zero, ancestor: overlay) & box.size,
        Offset.zero & overlay.size,
      ),
      menu,
    );
    action?.call();
  }

  n.CNToolbarItem _item(BuildContext context, String id, AppBarItem item) {
    final title = _title(item, context.l10n);
    final icon = title == null ? item.icon : null;
    if (item.menu case final menu?) {
      final native = _nativeMenu(menu);
      return n.CNToolbarMenu(
        id: id,
        label: title ?? item.label,
        icon: _symbol(icon),
        customIcon: _glyph(icon),
        enabled: menu.isNotEmpty,
        items: native.entries,
        onSelected: (path) => menu[native.indices[path.single]].value(),
      );
    }
    return n.CNToolbarButton(
      id: id,
      label: title ?? item.label,
      icon: _symbol(icon),
      customIcon: _glyph(icon),
      enabled: item.onPressed != null && !item.busy,
      style: item.prominent
          ? n.CNToolbarItemStyle.prominent
          : n.CNToolbarItemStyle.plain,
      tint: item.prominent ? AppColors.of(context).accent : null,
      onPressed: item.onPressed,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (leading == null && items.isEmpty) return const SizedBox.shrink();
    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: toolbarHeight,
          // 内容从导航栏下面滚过，读屏的命中测试先返回下面的列表，系统按钮摸不到，
          // 改由同位置的语义节点代替（ios.md §8「原生控件的读屏」）。
          child: Stack(
            alignment: Alignment.center,
            children: [
              ExcludeSemantics(
                child: n.CNToolbar(
                  tint: AppColors.of(context).text,
                  items: [
                    if (leading case final leading?)
                      _item(context, 'leading', leading),
                    const n.CNToolbarSpace.flexible(),
                    for (final (index, item) in items.indexed) ...[
                      // 文字按钮单独成一个胶囊，相邻的图标由系统合在一起。
                      if (index > 0 &&
                          (_isText(item) || _isText(items[index - 1])))
                        n.CNToolbarSpace.fixed(id: 'gap-$index'),
                      _item(context, 'item-$index', item),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: margin),
                child: Row(
                  children: [
                    if (leading case final leading?) _node(context, leading),
                    const Spacer(),
                    for (final (index, item) in items.indexed) ...[
                      SizedBox(width: _gap(items, index)),
                      _node(context, item),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// iOS 26 以下导航栏的按钮：系统蓝的图标或文字，没有底色。
class CupertinoBarButton extends StatelessWidget {
  const CupertinoBarButton(this.item, {super.key});

  final AppBarItem item;

  static const _maxScale = 1.3;

  static TextStyle _textStyle(BuildContext context, AppBarItem item) =>
      TextStyle(
        fontSize: 17,
        fontWeight: systemWeight(
          context,
          item.prominent ? FontWeight.w600 : null,
        ),
      );

  /// 一排按钮的宽度，与 [build] 的尺寸一致。
  static double rowWidth(BuildContext context, List<AppBarItem> items) {
    var width = 0.0;
    for (final item in items) {
      if (item.text case final text? when item.menu == null) {
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: boldAwareStyle(context, _textStyle(context, item)),
          ),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context)
              .clamp(maxScaleFactor: _maxScale),
        )..layout();
        width += math.max(44, painter.width + 20);
        painter.dispose();
      } else {
        width += 48;
      }
    }
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final blue = AppleColors.blue.resolveFrom(context);
    Widget badge(Widget child, Offset? offset) => Badge(
      isLabelVisible: item.badge > 0,
      // 数量已写进按钮的读法；角标不随字号放大。
      label: ExcludeSemantics(
        child: Text('${item.badge}', textScaler: TextScaler.noScaling),
      ),
      offset: offset,
      child: child,
    );
    if (item.menu case final menu?) {
      return IconTheme.merge(
        data: IconThemeData(color: blue),
        child: AppMenuButton<VoidCallback>(
          tooltip: item.label,
          icon: Icon(item.icon),
          items: menu,
          onSelected: (action) => action(),
        ),
      );
    }
    if (item.text case final text?) {
      return badge(
        // 导航栏里的文字按钮，字号最多放大到 1.3 倍，给标题留位置。
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: _maxScale,
          child: c.CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            minimumSize: const Size.square(44),
            onPressed: item.onPressed,
            child: Text(
              text,
              semanticsLabel: item.badge > 0
                  ? context.l10n.updatesBadgeLabel(text, item.badge)
                  : null,
              style: _textStyle(
                context,
                item,
              ).copyWith(color: item.onPressed == null ? null : blue),
            ),
          ),
        ),
        const Offset(-6, 4),
      );
    }
    return IconTheme.merge(
      data: IconThemeData(color: blue),
      child: AppIconButton(
        label: item.label,
        icon: item.busy
            ? const c.CupertinoActivityIndicator()
            : badge(
                AppIcon(
                  item.icon == Icons.arrow_back
                      ? Icons.arrow_back_ios_new_rounded
                      : item.icon,
                ),
                null,
              ),
        onPressed: item.busy ? null : item.onPressed,
      ),
    );
  }
}
