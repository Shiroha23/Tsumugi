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

  /// 正在进行：不可点；旧系统把图标换成活动指示器，iOS 26 只变灰。
  final bool busy;
  final VoidCallback? onPressed;

  /// 非空时点按展开菜单，不用 [onPressed]。
  final List<AppMenuItem<VoidCallback>>? menu;

  /// 这一页的主操作：iOS 26 为系统蓝的玻璃按钮，旧系统为加粗的文字。
  final bool prominent;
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

  /// 相邻图标合成的胶囊，尺寸照苹果 UI Kit：图标占 36，间隔 20，两端留 6。
  /// 每个图标的触控区宽 48，与图标同心。
  static const _groupTarget = 48.0;
  static const _groupGap = 8.0;

  /// 文字按钮左右的内边距（苹果 UI Kit）。
  static const _textPadding = 14.0;

  /// 系统玻璃按钮没有角标，数量改写在文字里；只有图标的按钮改为「更新 · N」。
  static String? _title(AppBarItem item, AppLocalizations l10n) =>
      switch (item) {
        AppBarItem(:final text, badge: > 0) => l10n.updatesBadge(
          text ?? l10n.update,
          item.badge,
        ),
        AppBarItem(:final text) => text,
      };

  static bool _isText(AppBarItem item) => item.text != null || item.badge > 0;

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

  static bool _single(AppBarItem item) => _isText(item) || item.prominent;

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

  static const _textWeight = FontWeight.w500;

  static double _width(BuildContext context, AppBarItem item) {
    final title = _title(item, context.l10n);
    if (title == null) return 44;
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style: TextStyle(
          fontFamily: appleSystemFont,
          fontSize: 17,
          // 系统会随「粗体文字」加粗按钮的字。
          fontWeight: SystemBoldText.of(context)
              ? boldTextWeight(_textWeight)
              : _textWeight,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width.ceilToDouble() + 2 * _textPadding;
    painter.dispose();
    return width;
  }

  /// 读屏用的节点，与系统按钮同位置；不接触摸，点按落到系统按钮上。
  Widget _node(BuildContext context, AppBarItem item, double width) {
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
  Widget _button(BuildContext context, AppBarItem item, {bool plain = false}) {
    final title = _title(item, context.l10n);
    final style = plain
        ? n.CNButtonStyle.plain
        : item.prominent
        ? n.CNButtonStyle.prominentGlass
        : n.CNButtonStyle.glass;
    // 玻璃按钮的字与图标由系统按背后的明暗选色；没有玻璃的要自己给。
    final color = plain ? AppColors.of(context).text : null;
    final tint = item.prominent ? AppColors.of(context).accent : color;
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
            labelFontWeight: _textWeight,
          ),
        ),
      );
    }
    final weight = item.icon == Icons.arrow_back
        ? n.CNSymbolWeight.semibold
        : n.CNSymbolWeight.medium;
    final symbol = switch (sfSymbolName(item.icon!)) {
      final name? => n.CNSymbol(name, size: 17, color: color, weight: weight),
      null => null,
    };
    final glyph = symbol == null ? item.icon : null;
    if (item.menu case final menu? when menu.isNotEmpty) {
      final native = _nativeMenu(menu);
      return n.CNPopupMenuButton.icon(
        buttonIcon: symbol,
        buttonCustomIcon: glyph,
        buttonCustomIconColor: glyph == null
            ? null
            : AppColors.of(context).text,
        tint: tint,
        size: rowHeight,
        buttonStyle: style,
        items: native.entries,
        onPathSelected: (path) => menu[native.indices[path.single]].value(),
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

  /// 相邻的图标：一块玻璃胶囊，上面放没有底色的系统按钮，菜单仍从按钮处展开。
  ///
  /// 按钮不能放进底板的圆角裁剪里：Flutter 3.47 把圆角裁剪内的原生视图之后画的内容
  /// 画到原生视图下面，右滑返回时上一页的按钮与标签栏会浮在当前页上。
  Widget _group(BuildContext context, List<AppBarItem> group) => Stack(
    children: [
      Positioned.fill(
        child: CupertinoGlassSurface(
          radius: rowHeight / 2,
          capsule: true,
          // 图标的颜色跟随应用，玻璃也固定为应用的深浅色，免得看不清。
          brightness: Theme.of(context).brightness,
          hideOnModal: true,
          child: const SizedBox.expand(),
        ),
      ),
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

  /// 按钮与同位置的语义节点。内容从导航栏下面滚过，读屏的命中测试先返回下面的列表，
  /// 系统按钮摸不到，改由语义节点代替（ios.md §8「原生控件的读屏」）。
  Widget _withNodes(BuildContext context, List<AppBarItem> group) => Stack(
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
            _node(
              context,
              item,
              group.length == 1 ? _width(context, item) : _groupTarget,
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
