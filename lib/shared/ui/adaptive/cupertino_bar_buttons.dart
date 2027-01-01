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
    this.destructive = false,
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

  /// 正在进行：不可点，图标换成活动指示器。
  final bool busy;
  final VoidCallback? onPressed;

  /// 非空时点按展开菜单，不用 [onPressed]。
  final List<AppMenuItem<VoidCallback>>? menu;

  /// 这一页的主操作：iOS 26 为系统蓝的玻璃按钮，旧系统为加粗的文字。
  final bool prominent;

  /// 主操作会删除内容：玻璃用系统红。只用于表单顶部的按钮。
  final bool destructive;
}

/// iOS 26 导航栏的按钮：高 44 的系统玻璃按钮，相邻的图标合成一个胶囊。叠在导航栏上，
/// 标题两侧用 [leadingWidth] 与 [trailingWidth] 留出位置（ios.md §3.2）。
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

  /// 左侧是文字按钮时，标题左边要留的宽度。
  static double leadingWidthOf(BuildContext context, AppBarItem item) =>
      margin + _width(context, item) + 8;

  /// 相邻图标合成的胶囊，尺寸照苹果 UI Kit：图标占 36，间隔 20，两端留 6。
  /// 每个图标的触控区宽 48，与图标同心。
  static const _groupTarget = 48.0;
  static const _groupGap = 8.0;

  /// 文字按钮左右的内边距（苹果 UI Kit）。
  static const _textPadding = 14.0;

  /// 角标高 18，中心在图标的右上角；文字按钮的在胶囊的右上角（ios.md §3.2）。
  static const _badgeHeight = 18.0;

  /// 文字按钮单独成一个胶囊，连着的图标合在一起。
  static List<List<AppBarItem>> _groups(List<AppBarItem> items) {
    final groups = <List<AppBarItem>>[];
    for (final item in items) {
      if (groups.isEmpty || _single(item) || _single(groups.last.last)) {
        groups.add([item]);
      } else {
        groups.last.add(item);
      }
    }
    return groups;
  }

  static bool _single(AppBarItem item) => item.text != null || item.prominent;

  static double trailingWidth(BuildContext context, List<AppBarItem> items) {
    if (items.isEmpty) return margin;
    var width = margin + 8;
    for (final (index, group) in _groups(items).indexed) {
      if (index > 0) width += _groupSpacing;
      width += group.length == 1
          ? _width(context, group.single)
          : group.length * (_groupTarget + _groupGap) - _groupGap;
    }
    return width;
  }

  /// 两组按钮的间隔（苹果 UI Kit）。
  static const _groupSpacing = 12.0;

  static FontWeight _textWeight(AppBarItem item) =>
      item.prominent ? FontWeight.w600 : FontWeight.w500;

  static double _width(BuildContext context, AppBarItem item) {
    final title = item.text;
    if (title == null) return 44;
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style: TextStyle(
          fontFamily: appleSystemFont,
          fontSize: 17,
          letterSpacing: appleTracking(context, 17),
          // 系统会随「粗体文字」加粗按钮的字。
          fontWeight: SystemBoldText.of(context)
              ? boldTextWeight(_textWeight(item))
              : _textWeight(item),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width.ceilToDouble() + 2 * _textPadding;
    painter.dispose();
    return width;
  }

  /// 读屏用的节点，与系统按钮同位置；不接触摸，点按落到系统按钮上。
  static Widget _node(BuildContext context, AppBarItem item, double width) {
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
        child: SizedBox(width: width, height: rowHeight),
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

  /// 一个系统按钮。[plain] 时不带玻璃，放在 [_group] 的底板上。
  static Widget _button(
    BuildContext context,
    AppBarItem item, {
    bool plain = false,
  }) {
    // 系统按钮没有「正在进行」的样子，换成系统的活动指示器。
    if (item.busy && item.text == null) {
      return SizedBox.square(
        dimension: rowHeight,
        child: Stack(
          children: [
            if (!plain) _glass(context),
            const Center(child: c.CupertinoActivityIndicator()),
          ],
        ),
      );
    }
    final title = item.text;
    final style = plain
        ? n.CNButtonStyle.plain
        : item.prominent
        ? n.CNButtonStyle.prominentGlass
        : n.CNButtonStyle.glass;
    // 玻璃按钮的字与图标由系统按背后的明暗选色；没有玻璃的要自己给。
    final color = plain ? AppColors.of(context).text : null;
    final tint = !item.prominent
        ? color
        : item.destructive
        ? AppleColors.red.resolveFrom(context)
        : AppColors.of(context).accent;
    if (title != null) {
      final menu = item.menu;
      // 系统按钮只在宽度受限时用给定的宽度，否则按文字自己量。
      return SizedBox(
        width: _width(context, item),
        height: rowHeight,
        child: n.CNButton(
          label: title,
          tint: tint,
          enabled: menu?.isNotEmpty ?? (item.onPressed != null && !item.busy),
          onPressed: menu == null
              ? item.onPressed
              : () => _openMenu(context, menu),
          config: n.CNButtonConfig(
            style: style,
            minHeight: rowHeight,
            // 宽度已含 [_textPadding]，里面留小一些，免得字宽差一点就被截断。
            contentPadding: const EdgeInsetsDirectional.symmetric(
              horizontal: 8,
            ),
            labelFontSize: 17,
            labelFontWeight: _textWeight(item),
          ),
        ),
      );
    }
    final weight = sfSymbolName(item.icon!) == 'chevron.backward'
        ? n.CNSymbolWeight.semibold
        : n.CNSymbolWeight.medium;
    final symbol = switch (sfSymbolName(item.icon!)) {
      final name? => n.CNSymbol(name, size: 17, color: color, weight: weight),
      null => null,
    };
    final glyph = symbol == null ? item.icon : null;
    if (item.menu case final menu? when menu.isNotEmpty) {
      return _NativeMenuButton(
        menu: menu,
        symbol: symbol,
        glyph: glyph,
        tint: tint,
        size: rowHeight,
        style: style,
      );
    }
    return n.CNButton.icon(
      icon: symbol,
      customIcon: glyph,
      tint: tint,
      enabled: item.menu == null && item.onPressed != null && !item.busy,
      onPressed: item.onPressed,
      config: n.CNButtonConfig(
        style: style,
        width: rowHeight,
        minHeight: rowHeight,
        customIconSize: 20,
      ),
    );
  }

  static Widget _glass(BuildContext context) => Positioned.fill(
    child: CupertinoGlassSurface(
      radius: rowHeight / 2,
      capsule: true,
      // 图标的颜色跟随应用，玻璃也固定为应用的深浅色，免得看不清。
      brightness: Theme.of(context).brightness,
      hideOnModal: true,
      child: const SizedBox.expand(),
    ),
  );

  /// 数量角标。系统按钮没有公开的角标，叠在按钮上面画；数量已写进语义节点。
  static Widget _badge(BuildContext context, AppBarItem item, double width) {
    final (x, y) = item.text == null
        ? (width / 2 + 10, 12.0)
        : (width - 7, 5.0);
    return Positioned(
      left: x - _badgeHeight / 2,
      top: y - _badgeHeight / 2,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: Container(
            height: _badgeHeight,
            constraints: const BoxConstraints(minWidth: _badgeHeight),
            padding: const EdgeInsets.symmetric(horizontal: 5),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: AppleColors.red.resolveFrom(context),
              shape: const StadiumBorder(),
            ),
            child: Text(
              item.badge > 99 ? '99+' : '${item.badge}',
              textScaler: TextScaler.noScaling,
              style: const TextStyle(
                fontFamily: appleSystemFont,
                fontSize: 12,
                height: 1,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 相邻的图标：一块玻璃胶囊，上面放没有底色的系统按钮，菜单仍从按钮处展开。
  ///
  /// 按钮不能放进底板的圆角裁剪里：Flutter 3.47 把圆角裁剪内的原生视图之后画的内容
  /// 画到原生视图下面，右滑返回时上一页的按钮与标签栏会浮在当前页上。
  static Widget _group(BuildContext context, List<AppBarItem> group) => Stack(
    children: [
      _glass(context),
      Row(
        mainAxisSize: MainAxisSize.min,
        spacing: _groupGap,
        children: [
          for (final item in group)
            SizedBox(
              width: _groupTarget,
              height: rowHeight,
              child: Center(child: _button(context, item, plain: true)),
            ),
        ],
      ),
    ],
  );

  static double _slot(BuildContext context, List<AppBarItem> group) =>
      group.length == 1 ? _width(context, group.single) : _groupTarget;

  /// 按钮与同位置的语义节点。内容从导航栏下面滚过，读屏的命中测试先返回下面的列表，
  /// 系统按钮摸不到，改由语义节点代替（ios.md §8「原生控件的读屏」）。
  static Widget _withNodes(BuildContext context, List<AppBarItem> group) =>
      Stack(
        // 角标伸出文字按钮的胶囊。
        clipBehavior: Clip.none,
        children: [
          ExcludeSemantics(
            child: group.length == 1
                ? _button(context, group.single)
                : _group(context, group),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: _groupGap,
            children: [
              for (final item in group)
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _node(context, item, _slot(context, group)),
                    if (item.badge > 0)
                      _badge(context, item, _slot(context, group)),
                  ],
                ),
            ],
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (leading == null && items.isEmpty) return const SizedBox.shrink();
    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          height: toolbarHeight,
          padding: const EdgeInsets.symmetric(horizontal: margin),
          child: Row(
            children: [
              if (leading case final leading?) _withNodes(context, [leading]),
              const Spacer(),
              for (final (index, group) in _groups(items).indexed) ...[
                if (index > 0) const SizedBox(width: _groupSpacing),
                _withNodes(context, group),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 页面底部的工具栏（ios.md §3.5）：操作在两端，iOS 26 起为与导航栏相同的玻璃按钮，
/// 更早的系统为蓝色图标。交给 AppPage.toolbar 放置。
class CupertinoToolbar extends StatelessWidget {
  const CupertinoToolbar({
    super.key,
    required this.leading,
    required this.trailing,
  });

  static const height = NativeBarButtons.rowHeight;

  final List<AppBarItem> leading;
  final List<AppBarItem> trailing;

  @override
  Widget build(BuildContext context) {
    final native = AppNativeControls.of(context);
    Widget side(List<AppBarItem> items) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: native ? NativeBarButtons._groupSpacing : 0,
      children: [
        if (native)
          for (final group in NativeBarButtons._groups(items))
            NativeBarButtons._withNodes(context, group)
        else
          for (final item in items) CupertinoBarButton(item),
      ],
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [side(leading), side(trailing)],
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
        letterSpacing: appleTracking(context, 17),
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
