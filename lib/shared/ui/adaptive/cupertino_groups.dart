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

  final String? title;
  final String? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final note = AppTypography.of(context).supporting;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Semantics(header: true, child: Text(title, style: note)),
          ),
        ClipRSuperellipse(
          borderRadius: const BorderRadius.all(Radius.circular(22)),
          child: ColoredBox(
            color: c.CupertinoColors.secondarySystemGroupedBackground
                .resolveFrom(context),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, child) in children.indexed)
                  _CupertinoGroupScope(
                    last: index == children.length - 1,
                    child: child,
                  ),
              ],
            ),
          ),
        ),
        if (footer case final footer?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(footer, style: note),
          ),
      ],
    );
  }
}

/// 行在分组里的位置：最后一行没有分隔线。
class _CupertinoGroupScope extends InheritedWidget {
  const _CupertinoGroupScope({required this.last, required super.child});

  final bool last;

  static _CupertinoGroupScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CupertinoGroupScope>();

  @override
  bool updateShouldNotify(_CupertinoGroupScope old) => old.last != last;
}

/// 分组里的一行：前置图、标题与副标题、值、控件、披露箭头或对勾。
class CupertinoGroupRow extends StatefulWidget {
  const CupertinoGroupRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.value,
    this.trailing,
    this.disclosure = false,
    this.checked,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.minHeight = 48,
  }) : _trailingInset = 16;

  const CupertinoGroupRow._switch({
    required this.title,
    this.subtitle,
    required Widget this.trailing,
    required this.enabled,
  }) : leading = null,
       value = null,
       disclosure = false,
       checked = null,
       onTap = null,
       onLongPress = null,
       minHeight = 48,
       // CupertinoSwitch 四周自带 4 的留白。
       _trailingInset = 12;

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;

  /// 右侧的值：17、次要色。辅助功能字号下换到标题下一行。
  final String? value;
  final Widget? trailing;

  /// 披露箭头，只用于进入下一级的行。
  final bool disclosure;

  /// 非空时是单选列表里的一行，选中的行右侧有对勾。
  final bool? checked;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final double minHeight;
  final double _trailingInset;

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

  @override
  Widget build(BuildContext context) {
    final row = widget;
    final colors = AppColors.of(context);
    final onTap = row.enabled ? row.onTap : null;
    final onLongPress = row.enabled ? row.onLongPress : null;
    final pressed = _pressed && (onTap != null || onLongPress != null);
    final body = TextStyle(fontSize: 17, height: 22 / 17, color: colors.text);
    final last = _CupertinoGroupScope.maybeOf(context)?.last ?? true;
    // 辅助功能字号从 AX1 起，Body 为 28（HIG「Typography」）。
    final stacked = MediaQuery.textScalerOf(context).scale(17) >= 28;
    final value = row.value == null
        ? null
        : Text(
            row.value!,
            style: body.copyWith(color: colors.textSecondary),
            maxLines: stacked ? null : 1,
            overflow: stacked ? null : TextOverflow.ellipsis,
          );
    final grey4 = c.CupertinoColors.systemGrey4.resolveFrom(context);

    // 只淡化图与文字：控件禁用时自己会变淡，不能再叠一次。
    Widget dim(Widget child) =>
        row.enabled ? child : Opacity(opacity: 0.35, child: child);

    Widget line(double width) => Container(
      constraints: BoxConstraints(minHeight: row.minHeight),
      padding: EdgeInsetsDirectional.only(end: row._trailingInset),
      decoration: BoxDecoration(
        border: last
            ? null
            // 宽 0 画成 1 个物理像素，与系统分隔线相同。
            : Border(bottom: BorderSide(color: colors.divider, width: 0)),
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
                    DefaultTextStyle.merge(style: body, child: row.title),
                    if (row.subtitle case final subtitle?)
                      DefaultTextStyle.merge(
                        style: AppTypography.of(context).supporting,
                        child: subtitle,
                      ),
                    if (stacked) ?value,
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
          ?row.trailing,
          if (row.checked ?? false)
            Icon(Icons.check_rounded, size: 18, color: colors.accent),
          if (row.disclosure)
            // 图标字形在 24 的格子里偏小，放大到 20 才与画板的 14 等大。
            SizedBox.square(
              dimension: 14,
              child: OverflowBox(
                maxWidth: 20,
                maxHeight: 20,
                child: Icon(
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
    final content = stacked || value == null
        ? line(0)
        : LayoutBuilder(builder: (_, box) => line(box.maxWidth));

    Widget result = AnimatedContainer(
      // 按下立即变色，松开后淡出（§7；淡出时长待在模拟器上核实）。
      duration: pressed || MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
      color: pressed ? grey4 : grey4.withValues(alpha: 0),
      foregroundDecoration: _focused
          ? BoxDecoration(
              border: Border.all(
                color: colors.focusColor,
                width: colors.focusWidth,
              ),
            )
          : null,
      padding: const EdgeInsetsDirectional.only(start: 16),
      child: Row(
        spacing: 12,
        children: [
          if (row.leading case final leading?) dim(leading),
          Expanded(child: content),
        ],
      ),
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
          onLongPress: onLongPress,
          child: result,
        ),
      );
    }
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        enabled: row.onTap == null ? null : row.enabled,
        selected: row.checked,
        inMutuallyExclusiveGroup: row.checked == null ? null : true,
        child: result,
      ),
    );
  }
}

/// 开关：打开为系统绿（§1.1）。`cupertino_ui` 自带的绿是更新前的值。
Widget _cupertinoSwitch(
  BuildContext context,
  bool value,
  ValueChanged<bool>? onChanged,
) => c.CupertinoSwitch(
  value: value,
  onChanged: onChanged,
  activeTrackColor: AppleColors.green.resolveFrom(context),
);
