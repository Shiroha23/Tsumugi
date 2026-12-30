part of 'adaptive.dart';

// iOS 的分组列表（inset grouped），规格见 docs/design/ios.md §4.2。
//
// 没有用 cupertino_ui 的 CupertinoListSection / CupertinoListTile：它们把行高
// （50 / 54）、标题样式、标题只占一行和带副标题时的字号写死，与 §4.2 不符，
// 也不会在大字号下换行。

/// 一组列表行：可带标题与脚注。组内的 [AppListTile] 与 [AppSwitchTile]
/// 会画成 [CupertinoGroupRow]。
class CupertinoGroup extends StatelessWidget {
  const CupertinoGroup({
    super.key,
    this.title,
    this.footer,
    required this.children,
  });

  /// 尺寸照 iOS 27「设置」的截图（ios.md §4.2）。
  static const radius = Radius.circular(26);
  static const rowHeight = 52.0;
  static const inset = 20.0;

  /// 与上一组的间距；带标题的组用 [titledGap]。
  static const gap = 35.0;
  static const titledGap = 20.0;

  final String? title;
  final String? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?) _CupertinoGroupTitle(title),
        ClipRSuperellipse(
          borderRadius: const BorderRadius.all(radius),
          child: ColoredBox(
            color: c.CupertinoColors.secondarySystemGroupedBackground
                .resolveFrom(context),
            child: _groupColumn(children),
          ),
        ),
        if (footer case final footer?) _CupertinoGroupFooter(footer),
      ],
    );
  }
}

Widget _groupColumn(List<Widget> children, {EdgeInsets? plain}) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    for (final (index, child) in children.indexed)
      _CupertinoGroupScope(
        last: index == children.length - 1,
        plain: plain,
        child: child,
      ),
  ],
);

class _CupertinoGroupTitle extends StatelessWidget {
  const _CupertinoGroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      CupertinoGroup.inset,
      0,
      CupertinoGroup.inset,
      6,
    ),
    child: Semantics(
      header: true,
      child: Text(text, style: AppTypography.of(context).supporting),
    ),
  );
}

class _CupertinoGroupFooter extends StatelessWidget {
  const _CupertinoGroupFooter(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      CupertinoGroup.inset,
      8,
      CupertinoGroup.inset,
      0,
    ),
    child: Text(text, style: AppTypography.of(context).supporting),
  );
}

/// 与 [CupertinoGroup] 同样外观的 sliver，只构建可见的行，用于可能很长的列表。
class CupertinoSliverGroup extends StatelessWidget {
  const CupertinoSliverGroup({
    super.key,
    this.title,
    this.footer,
    required this.itemCount,
    required this.itemBuilder,
    this.onReorder,
  });

  final String? title;
  final String? footer;
  final int itemCount;

  /// [onReorder] 非空时每行要有 key。
  final IndexedWidgetBuilder itemBuilder;

  /// 非空时可以长按拖动排序；参数是移动前后的序号。
  final void Function(int from, int to)? onReorder;

  Widget _item(BuildContext context, int index) {
    final first = index == 0;
    final last = index == itemCount - 1;
    Widget item = itemBuilder(context, index);
    final key = item.key;
    if (onReorder != null) {
      item = _CupertinoRowActions(actions: null, child: item);
    }
    item = _CupertinoGroupScope(last: last, child: item);
    // 底色画在整组后面，这里只防止按下的底色超出圆角。
    if (first || last) {
      item = ClipRSuperellipse(
        clipper: _GroupRowClipper(first: first, last: last),
        child: item,
      );
    }
    return onReorder == null
        ? item
        : ReorderableDelayedDragStartListener(
            key: key,
            index: index,
            child: item,
          );
  }

  @override
  Widget build(BuildContext context) {
    final color = c.CupertinoColors.secondarySystemGroupedBackground
        .resolveFrom(context);
    return SliverMainAxisGroup(
      slivers: [
        if (title case final title?)
          SliverToBoxAdapter(child: _CupertinoGroupTitle(title)),
        DecoratedSliver(
          decoration: ShapeDecoration(
            color: color,
            shape: const RoundedSuperellipseBorder(
              borderRadius: BorderRadius.all(CupertinoGroup.radius),
            ),
          ),
          sliver: onReorder == null
              ? SliverList.builder(itemCount: itemCount, itemBuilder: _item)
              : SliverReorderableList(
                  itemCount: itemCount,
                  itemBuilder: _item,
                  onReorderItem: onReorder!,
                  onReorderStart: (_) => HapticFeedback.mediumImpact(),
                  proxyDecorator: (child, _, _) => DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      boxShadow: const [
                        BoxShadow(color: Color(0x33000000), blurRadius: 12),
                      ],
                    ),
                    child: child,
                  ),
                ),
        ),
        if (footer case final footer?)
          SliverToBoxAdapter(child: _CupertinoGroupFooter(footer)),
      ],
    );
  }
}

/// 分组里的输入行：左侧字段名，右侧是右对齐的输入框。点行内任何位置都能开始输入。
class CupertinoFieldRow extends StatefulWidget {
  const CupertinoFieldRow({
    super.key,
    required this.label,
    required this.controller,
    this.placeholder,
    this.enabled = true,
    this.autofocus = false,
    this.obscureText = false,
    this.keyboardType,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;
  final String? placeholder;
  final bool enabled;
  final bool autofocus;
  final bool obscureText;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<CupertinoFieldRow> createState() => _CupertinoFieldRowState();
}

class _CupertinoFieldRowState extends State<CupertinoFieldRow> {
  late final _focus = FocusNode()..addListener(() => setState(() {}));

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _clear() {
    widget.controller.clear();
    widget.onChanged?.call('');
  }

  @override
  Widget build(BuildContext context) {
    final stacked = cupertinoLargeText(context);
    final field = Semantics(
      label: widget.label,
      child: c.CupertinoTextField.borderless(
        controller: widget.controller,
        focusNode: _focus,
        enabled: widget.enabled,
        autofocus: widget.autofocus,
        obscureText: widget.obscureText,
        keyboardType: widget.keyboardType,
        autocorrect: false,
        enableSuggestions: false,
        // 与系统的 whileEditing 一样，正在输入时才显示；这里的 editing 只看有没有文字。
        suffixMode: _focus.hasFocus
            ? c.OverlayVisibilityMode.editing
            : c.OverlayVisibilityMode.never,
        // 不用库自带的：应用没有打包 CupertinoIcons 字体，图标会显示成方框。
        suffix: Semantics(
          button: true,
          label: context.l10n.clearText,
          onTap: _clear,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: _clear,
            child: SizedBox(
              width: 32,
              height: 22,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: AppIcon(
                  Icons.cancel_rounded,
                  size: 18,
                  color: AppColors.of(context).textSecondary,
                ),
              ),
            ),
          ),
        ),
        placeholder: widget.placeholder,
        placeholderStyle: TextStyle(
          color: c.CupertinoColors.placeholderText.resolveFrom(context),
        ),
        padding: EdgeInsets.zero,
        textAlign: stacked ? TextAlign.start : TextAlign.end,
        style: TextStyle(
          fontSize: 17,
          height: 22 / 17,
          // 画板为 #3C3C43，即 secondaryLabel 去掉透明度。
          color: c.CupertinoColors.secondaryLabel
              .resolveFrom(context)
              .withValues(alpha: 1),
        ),
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
      ),
    );
    final label = ExcludeSemantics(child: Text(widget.label));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      // 清除按钮不能撑高这一行，它上下的空白也算它的触控区，凑足 48 × 48。
      onTapUp: !widget.enabled
          ? null
          : (details) {
              final x = details.localPosition.dx;
              final rtl = Directionality.of(context) == TextDirection.rtl;
              final end = rtl ? x : context.size!.width - x;
              if (_focus.hasFocus &&
                  widget.controller.text.isNotEmpty &&
                  end <= 48) {
                _clear();
              } else {
                _focus.requestFocus();
              }
            },
      child: CupertinoGroupRow(
        title: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [label, field],
              )
            : Row(
                spacing: 12,
                children: [
                  label,
                  Expanded(child: field),
                ],
              ),
      ),
    );
  }
}

/// 分组页加载时的占位：一组行，只有封面（或图标块）与两行文字的位置。
class CupertinoSkeletonGroup extends StatelessWidget {
  const CupertinoSkeletonGroup({
    super.key,
    this.rows = 8,
    this.rowHeight = 72,
    this.leading = const Size.square(56),
    this.leadingRadius = 6,
  });

  final int rows;
  final double rowHeight;
  final Size? leading;
  final double leadingRadius;

  @override
  Widget build(BuildContext context) {
    final color = c.CupertinoColors.tertiarySystemGroupedBackground.resolveFrom(
      context,
    );
    Widget box(Size size, double radius) => Container(
      width: size.width,
      height: size.height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
    return CupertinoGroup(
      children: [
        for (var i = 0; i < rows; i++)
          CupertinoGroupRow(
            minHeight: rowHeight,
            leading: leading == null ? null : box(leading!, leadingRadius),
            title: box(const Size(120, 14), 4),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: box(const Size(180, 10), 4),
            ),
          ),
      ],
    );
  }
}

/// 可以向左轻扫删除的分组行（docs/design/ios.md §6）。同一操作还要出现在长按菜单里；
/// 读屏时是这一行的自定义操作。[key] 要能区分列表里的各行。
class CupertinoSwipeAction extends StatefulWidget {
  const CupertinoSwipeAction({
    required Key super.key,
    this.label,
    this.confirm,
    required this.onAction,
    required this.child,
  });

  /// 缺省为「删除」。
  final String? label;

  /// 非空时先询问，返回 false 则行滑回原处。
  final Future<bool> Function()? confirm;
  final VoidCallback onAction;
  final Widget child;

  @override
  State<CupertinoSwipeAction> createState() => _CupertinoSwipeActionState();
}

class _CupertinoSwipeActionState extends State<CupertinoSwipeAction> {
  String get _label => widget.label ?? context.l10n.delete;

  /// 滑走时的行高。此后各行补位，补完才执行操作；数据源更新前不占位置。
  double? _gone;

  Future<void> _run() async {
    if (await widget.confirm?.call() ?? true) widget.onAction();
  }

  @override
  Widget build(BuildContext context) {
    if (_gone == 0) return const SizedBox.shrink();
    if (_gone case final height?) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: height, end: 0),
        duration: CupertinoMotion.delete.settle,
        curve: CupertinoMotion.delete,
        onEnd: widget.onAction,
        builder: (_, height, _) => SizedBox(height: height),
      );
    }
    final outer = _CupertinoRowActions.maybeOf(context);
    return _CupertinoRowActions(
      actions: outer != null && outer.actions == null
          ? null
          : {CustomSemanticsAction(label: _label): _run},
      child: ClipRect(
        child: Dismissible(
          key: widget.key!,
          direction: DismissDirection.endToStart,
          confirmDismiss: widget.confirm == null
              ? null
              : (_) => widget.confirm!(),
          resizeDuration: null,
          onDismissed: (_) {
            final still = MediaQuery.disableAnimationsOf(context);
            setState(() => _gone = still ? 0 : this.context.size!.height);
            if (still) widget.onAction();
          },
          background: ColoredBox(
            color: AppleColors.red.resolveFrom(context),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: ExcludeSemantics(
                  child: Text(
                    _label,
                    style: TextStyle(
                      fontSize: 17,
                      height: 22 / 17,
                      color: AppColors.of(context).onAccent,
                    ),
                  ),
                ),
              ),
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// 内容页上的单行卡片：圆角 12，里面是一行 [CupertinoGroupRow]（§4.3「卡片行」）。
class CupertinoCard extends StatelessWidget {
  const CupertinoCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRSuperellipse(
    borderRadius: const BorderRadius.all(Radius.circular(12)),
    child: ColoredBox(
      color: AppColors.of(context).card,
      child: _CupertinoGroupScope(last: true, card: true, child: child),
    ),
  );
}

/// 内容页上的列表：直接铺在页面上，没有底色与圆角，只有行间的分隔线（§4.3「内容页列表」）。
/// 要占满页面宽度：左右边距由各行自己留出，按下的底色才能铺到屏幕边缘。
/// 行数可能很多时用 [CupertinoSliverPlainList]。
class CupertinoPlainList extends StatelessWidget {
  const CupertinoPlainList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      _groupColumn(children, plain: cupertinoPageInsets(context));
}

/// 与 [CupertinoPlainList] 同样外观的 sliver，只构建可见的行。
class CupertinoSliverPlainList extends StatelessWidget {
  const CupertinoSliverPlainList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final insets = cupertinoPageInsets(context);
    return SliverList.builder(
      itemCount: itemCount,
      itemBuilder: (context, index) => _CupertinoGroupScope(
        last: index == itemCount - 1,
        plain: insets,
        child: itemBuilder(context, index),
      ),
    );
  }
}

/// 行在分组里的位置：最后一行没有分隔线。
class _CupertinoGroupScope extends InheritedWidget {
  const _CupertinoGroupScope({
    required this.last,
    this.plain,
    this.card = false,
    required super.child,
  });

  final bool last;

  /// 非空时是内容页列表里的行，值为页面边距：内容与分隔线都到边距为止。
  final EdgeInsets? plain;

  /// [CupertinoCard] 里的行：圆角小，左右内边距也小。
  final bool card;

  static _CupertinoGroupScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CupertinoGroupScope>();

  @override
  bool updateShouldNotify(_CupertinoGroupScope old) =>
      old.last != last || old.plain != plain || old.card != card;
}

/// 行外层提供的读屏操作（左滑）。读屏聚焦的是行自己的节点，
/// 挂在外层节点上的操作读不到，所以由 [CupertinoGroupRow] 取用。
///
/// 可排序的列表里 [actions] 为 null：SliverReorderableList 给每项包了一个带
/// 「上移」「下移」等操作的读屏元素，行自己不能再带自定义操作，否则并不进去，
/// 会多停一个没有名字的元素。这样的行左滑能做的事从点行打开的菜单里做。
class _CupertinoRowActions extends InheritedWidget {
  const _CupertinoRowActions({required this.actions, required super.child});

  final Map<CustomSemanticsAction, VoidCallback>? actions;

  static _CupertinoRowActions? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CupertinoRowActions>();

  @override
  bool updateShouldNotify(_CupertinoRowActions old) => true;
}

/// 分组里的一行：前置图、标题与副标题、值、控件、披露箭头或对勾。
class CupertinoGroupRow extends StatefulWidget {
  const CupertinoGroupRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.value,
    this.valueSize = 17,
    this.trailing,
    this.disclosure = false,
    this.checked,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.minHeight,
    this.inset,
    this.trailingInset,
    this.fullDivider = false,
  }) : _merge = false;

  const CupertinoGroupRow._switch({
    required this.title,
    this.subtitle,
    required Widget this.trailing,
    required this.enabled,
  }) : _merge = true,
       leading = null,
       value = null,
       valueSize = 17,
       disclosure = false,
       checked = null,
       onTap = null,
       onLongPress = null,
       minHeight = null,
       inset = null,
       trailingInset = switchInset,
       fullDivider = false;

  /// 整行合成一个开关。
  final bool _merge;

  /// 行尾是开关时的右内边距：CupertinoSwitch 四周自带 4 的留白。
  static const switchInset = CupertinoGroup.inset - 4;

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;

  /// 右侧的值：次要色。辅助功能字号下换到标题下一行。
  final String? value;

  /// 值的字号；历史的时间为 15。
  final double valueSize;
  final Widget? trailing;

  /// 披露箭头，只用于进入下一级的行。
  final bool disclosure;

  /// 非空时是单选列表里的一行，选中的行右侧有对勾。
  final bool? checked;
  final VoidCallback? onTap;

  /// 参数为手指的位置，菜单从这里展开。
  final ValueChanged<Offset>? onLongPress;
  final bool enabled;

  /// 缺省为 [CupertinoGroup.rowHeight]，卡片与内容页列表里为 48。
  final double? minHeight;

  /// 行尾是触控区 44 的小图标时的右内边距，让图标右缘仍与别的行对齐。
  static const iconInset = CupertinoGroup.inset - 7;

  /// 左内边距，缺省为 [CupertinoGroup.inset]，图标块少 2，卡片里为 16。
  /// 内容页列表里左右都改用页面边距。
  final double? inset;

  /// 右内边距，缺省为 [CupertinoGroup.inset]，卡片里为 16。
  final double? trailingInset;

  /// 分隔线从 [leading] 的左端开始（排行），缺省从文字开始。
  final bool fullDivider;

  @override
  State<CupertinoGroupRow> createState() => _CupertinoGroupRowState();
}

class _CupertinoGroupRowState extends State<CupertinoGroupRow> {
  bool _pressed = false;
  bool _focused = false;

  void _press(bool value) {
    if (_pressed == value) return;
    // 按住时行被禁用或移除，取消回调会在构建中途到来，这时不能 setState。
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      _pressed = value;
    } else {
      setState(() => _pressed = value);
    }
  }

  void _longPress(LongPressStartDetails details) {
    HapticFeedback.mediumImpact();
    // 读屏触发时没有手指位置，从行的中间展开。
    final box = context.findRenderObject()! as RenderBox;
    widget.onLongPress!(
      details.globalPosition == Offset.zero
          ? box.localToGlobal(box.size.center(Offset.zero))
          : details.globalPosition,
    );
  }

  @override
  Widget build(BuildContext context) {
    final row = widget;
    final colors = AppColors.of(context);
    final onTap = row.enabled ? row.onTap : null;
    final onLongPress = row.enabled ? row.onLongPress : null;
    final pressed = _pressed && (onTap != null || onLongPress != null);
    final body = TextStyle(fontSize: 17, height: 22 / 17, color: colors.text);
    final scope = _CupertinoGroupScope.maybeOf(context);
    final last = scope?.last ?? true;
    final plain = scope?.plain;
    final card = scope?.card ?? false;
    final side = card ? 16.0 : CupertinoGroup.inset;
    final height = card || plain != null ? 48.0 : CupertinoGroup.rowHeight;
    final stacked = cupertinoLargeText(context);
    // 辅助功能字号下，文字与文字按钮换到标题下一行，标题也不再截断（§8）。
    final below =
        stacked &&
        (row.trailing is Text || row.trailing is CupertinoActionButton);
    Widget full(Widget child) =>
        stacked && child is Text && child.maxLines != null && child.data != null
        ? Text(child.data!, key: child.key, style: child.style)
        : child;
    final value = row.value == null
        ? null
        : Text(
            row.value!,
            style: body.copyWith(
              fontSize: row.valueSize,
              color: colors.textSecondary,
            ),
            maxLines: stacked ? null : 1,
            overflow: stacked ? null : TextOverflow.ellipsis,
          );
    // 行尾的按钮、开关与整行各有各的操作，读屏时分成两个元素。
    final split = switch (row.trailing) {
      null || Icon() || Text() => false,
      _ => !row._merge,
    };
    final grey4 = c.CupertinoColors.systemGrey4.resolveFrom(context);

    // 只淡化图与文字：控件禁用时自己会变淡，不能再叠一次。
    Widget dim(Widget child) =>
        row.enabled ? child : Opacity(opacity: 0.35, child: child);

    // 宽 0 画成 1 个物理像素，与系统分隔线相同。右端留出内边距，内容页列表已由页面
    // 边距留出。
    Widget divided(Widget child) => last
        ? child
        : Stack(
            fit: StackFit.passthrough,
            children: [
              child,
              PositionedDirectional(
                key: const ValueKey('group-divider'),
                start: 0,
                end: plain == null ? side : 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: colors.divider, width: 0),
                    ),
                  ),
                ),
              ),
            ],
          );

    Widget line(double width) => Container(
      constraints: BoxConstraints(minHeight: row.minHeight ?? height),
      padding: EdgeInsetsDirectional.only(
        end: plain == null ? row.trailingInset ?? side : 0,
      ),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: dim(
              Padding(
                padding: EdgeInsets.symmetric(
                  vertical: row.subtitle == null ? 11 : 8,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    DefaultTextStyle.merge(style: body, child: full(row.title)),
                    if (row.subtitle case final subtitle?)
                      DefaultTextStyle.merge(
                        style: AppTypography.of(context).supporting,
                        child: full(subtitle),
                      ),
                    if (stacked) ?value,
                    if (below)
                      split
                          ? Semantics(container: true, child: row.trailing)
                          : row.trailing!,
                  ],
                ),
              ),
            ),
          ),
          if (!stacked && value != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width * 0.65),
              child: dim(value),
            ),
          if (!below)
            if (split)
              Semantics(container: true, child: row.trailing)
            else
              ?row.trailing,
          if (row.checked ?? false)
            AppIcon(Icons.check_rounded, size: 18, color: colors.accent),
          if (row.disclosure)
            // 图标字形在 24 的格子里偏小，放大到 20 才与画板的 14 等大。
            SizedBox.square(
              dimension: 14,
              child: OverflowBox(
                maxWidth: 20,
                maxHeight: 20,
                child: AppIcon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: c.CupertinoColors.tertiaryLabel.resolveFrom(context),
                ),
              ),
            ),
        ],
      ),
    );

    // 值贴着右边，太长时最多占 65%，标题始终留有位置（本项目决定）。
    var content = stacked || value == null
        ? line(0)
        : LayoutBuilder(builder: (_, box) => line(box.maxWidth));

    if (!row.fullDivider) content = divided(content);
    Widget main = Row(
      spacing: 12,
      children: [
        if (row.leading case final leading?) dim(leading),
        Expanded(child: content),
      ],
    );
    if (row.fullDivider) main = divided(main);

    Widget result = AnimatedContainer(
      // 按下立即变色，松开后淡出（§7）。
      duration: pressed || MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : CupertinoMotion.highlight,
      curve: Curves.easeInOut,
      color: pressed ? grey4 : grey4.withValues(alpha: 0),
      foregroundDecoration: _focused
          ? BoxDecoration(
              border: Border.all(
                color: colors.focusColor,
                width: colors.focusWidth,
              ),
            )
          : null,
      padding:
          plain ??
          EdgeInsetsDirectional.only(
            start:
                row.inset ??
                (row.leading is CupertinoIconTile ? side - 2 : side),
          ),
      child: main,
    );
    if (onTap != null || onLongPress != null) {
      result = FocusableActionDetector(
        enabled: onTap != null,
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => onTap?.call(),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _press(true),
          onTapUp: (_) => _press(false),
          onTapCancel: () => _press(false),
          onTap: onTap,
          onLongPressStart: onLongPress == null ? null : _longPress,
          child: result,
        ),
      );
    }
    final outer = _CupertinoRowActions.maybeOf(context);
    final reorderable = outer != null && outer.actions == null;
    final merged = Semantics(
      // 可以左滑或排序的行外面已有一个读屏元素（列表项），并进去，
      // 否则会多停一个没有名字的元素。
      container: split && outer == null,
      customSemanticsActions: outer?.actions,
      button: onTap != null,
      enabled: row.onTap == null ? null : row.enabled,
      selected: row.checked,
      inMutuallyExclusiveGroup: row.checked == null ? null : true,
      child: result,
    );
    return split || reorderable ? merged : MergeSemantics(child: merged);
  }
}

/// 开关：打开为系统绿（§1.1）。`cupertino_ui` 自带的绿是更新前的值。
Widget _cupertinoSwitch(
  BuildContext context,
  bool value,
  ValueChanged<bool>? onChanged,
) {
  final green = AppleColors.green.resolveFrom(context);
  if (!AppNativeControls.of(context)) {
    return c.CupertinoSwitch(
      value: value,
      onChanged: onChanged,
      activeTrackColor: green,
    );
  }
  return Semantics(
    toggled: value,
    enabled: onChanged != null,
    onTap: onChanged == null ? null : () => onChanged(!value),
    child: ExcludeSemantics(
      // 控件包给的宽度比 iOS 26 的 UISwitch（63）宽，多出的留白不占位置。
      child: SizedBox(
        width: 63,
        height: 44,
        child: OverflowBox(
          maxWidth: double.infinity,
          child: _NativeInput(
            builder: (context, guard) => n.CNSwitch(
              value: value,
              enabled: onChanged != null,
              color: green,
              onChanged: (value) => guard(() => onChanged?.call(value)),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 分组首尾两行的圆角。不是最后一行时往下多留 1：分隔线压在行的下边上，正好按行高
/// 裁切的话，真机上会被裁掉。
class _GroupRowClipper extends CustomClipper<RSuperellipse> {
  const _GroupRowClipper({required this.first, required this.last});

  final bool first;
  final bool last;

  @override
  RSuperellipse getClip(Size size) {
    const radius = CupertinoGroup.radius;
    return RSuperellipse.fromLTRBAndCorners(
      0,
      0,
      size.width,
      size.height + (last ? 0 : 1),
      topLeft: first ? radius : Radius.zero,
      topRight: first ? radius : Radius.zero,
      bottomLeft: last ? radius : Radius.zero,
      bottomRight: last ? radius : Radius.zero,
    );
  }

  @override
  bool shouldReclip(_GroupRowClipper old) =>
      first != old.first || last != old.last;
}
