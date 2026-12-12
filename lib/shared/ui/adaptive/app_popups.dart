part of 'adaptive.dart';

class AppDialogAction<T> {
  const AppDialogAction({
    required this.label,
    required this.onPressed,
    this.isDefault = false,
    this.isDestructive = false,
    this.icon,
  }) : _run = null;

  const AppDialogAction.stayOpen({
    required this.label,
    required VoidCallback? onPressed,
    this.isDefault = false,
    this.isDestructive = false,
    this.icon,
  }) : _run = onPressed,
       onPressed = null;

  final VoidCallback? _run;

  final String label;

  /// Called on activation. Its return value becomes the popup result.
  final T? Function()? onPressed;
  final bool isDefault;
  final bool isDestructive;
  final IconData? icon;

  VoidCallback? _activate(BuildContext context) {
    final callback = onPressed;
    return callback == null
        ? _run
        : () {
            final navigator = Navigator.of(context);
            navigator.pop<T>(callback());
          };
  }
}

Future<T?> showAppDialog<T>({
  required BuildContext context,
  Widget? title,
  Widget? content,
  List<AppDialogAction<T>>? actions,
  WidgetBuilder? builder,
  bool barrierDismissible = true,
}) async {
  assert(
    builder == null
        ? title != null && content != null && actions != null
        : title == null && content == null && actions == null,
  );
  final style = AppPlatformStyle.of(context);
  // UIKit alerts accept plain text and require an explicit dismissal action.
  if (style == AppPlatformStyle.cupertinoGlass &&
      !barrierDismissible &&
      builder == null &&
      title is Text &&
      title.data != null &&
      content is Text &&
      content.data != null &&
      actions!.any((action) => action.onPressed != null) &&
      actions.every((action) => action._run == null && action.icon == null) &&
      actions.where((action) => action.isDefault).length <= 1 &&
      actions.where((action) => action.label == '取消').length <= 1) {
    final result = await CNAlert.show<int>(
      context: context,
      title: title.data,
      message: content.data,
      actions: [
        for (final (index, action) in actions.indexed)
          CNAlertAction(
            label: action.label,
            value: index,
            enabled: action.onPressed != null,
            isDefault: action.isDefault,
            isCancel: action.label == '取消',
            isDestructive: action.isDestructive,
          ),
      ],
    );
    final index = result?.value;
    return index == null || !context.mounted
        ? null
        : actions[index].onPressed?.call();
  }
  final captured = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context, rootNavigator: true).context,
  );
  Widget buildDialog(BuildContext context) => captured.wrap(
    AppPlatformStyleScope(
      style: style,
      child: builder == null
          ? AppDialog<T>(title: title!, content: content!, actions: actions!)
          : Builder(builder: builder),
    ),
  );
  if (style.isCupertino) {
    return showCupertinoDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: '关闭对话框',
      builder: buildDialog,
    );
  }
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: buildDialog,
  );
}

/// Dialog surface for a stateful flow supplied to [showAppDialog].
class AppDialog<T> extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
  });

  final Widget title;
  final Widget content;
  final List<AppDialogAction<T>> actions;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (AppPlatformStyle.of(context).isCupertino) {
      return CupertinoTheme(
        data: CupertinoTheme.of(context).copyWith(primaryColor: colors.accent),
        child: CupertinoAlertDialog(
          title: title,
          // 根路由的对话框不在页面的 Scaffold 之下；给内容一个透明 Material，
          // 内容里的 Material 控件（如 CheckboxListTile）才能正常显示。
          content: Material(type: MaterialType.transparency, child: content),
          actions: [
            for (final action in actions)
              CupertinoDialogAction(
                isDefaultAction: action.isDefault,
                isDestructiveAction: action.isDestructive,
                onPressed: action._activate(context),
                child: _actionLabel(action),
              ),
          ],
        ),
      );
    }
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    return AlertDialog(
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      backgroundColor: tsumugiSurface(colors, brightness),
      shape: tsumugiDialogShape(colors),
      title: title,
      titleTextStyle: TextStyle(
        color: colors.text,
        fontSize: 17,
        fontWeight: FontWeight.bold,
      ),
      content: content,
      contentTextStyle: TextStyle(
        color: dark ? colors.textSecondary : const Color(0xFF4D4D4D),
        fontSize: 14,
      ),
      scrollable: true,
      actionsAlignment: MainAxisAlignment.end,
      buttonPadding: EdgeInsets.zero,
      actionsOverflowButtonSpacing: 8,
      actions: [
        for (final (index, action) in actions.indexed)
          Padding(
            padding: EdgeInsetsDirectional.only(start: index == 0 ? 0 : 8),
            child: _PopupActionButton(action: action),
          ),
      ],
    );
  }
}

/// Uses the same action definitions for a sheet and a pointer context menu.
Future<T?> showAppActions<T>({
  required BuildContext context,
  required List<AppDialogAction<T>> actions,
  Widget? title,
  Offset? position,
}) async {
  if (position == null) {
    return showAppActionSheet(context: context, title: title, actions: actions);
  }
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final anchor = overlay.globalToLocal(position);
  final colors = AppColors.of(context);
  final brightness = Theme.of(context).brightness;
  final selected = await showMenu<AppDialogAction<T>>(
    context: context,
    position: RelativeRect.fromSize(anchor & Size.zero, overlay.size),
    color: tsumugiSurface(colors, brightness),
    elevation: 0,
    shadowColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(color: colors.divider),
    ),
    popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    items: [
      for (final action in actions)
        PopupMenuItem(
          value: action,
          enabled: action.onPressed != null,
          height: 36,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              if (action.icon != null) AppIcon(action.icon, size: 18),
              Flexible(
                child: Text(
                  action.label,
                  style: action.isDestructive
                      ? TextStyle(color: Theme.of(context).colorScheme.error)
                      : null,
                ),
              ),
            ],
          ),
        ),
    ],
  );
  if (!context.mounted) return null;
  return selected?.onPressed?.call();
}

Future<void> runAppActions({
  required BuildContext context,
  required List<AppDialogAction<VoidCallback>> actions,
  Widget? title,
  Offset? position,
  bool activateSingleOnLongPress = false,
}) async {
  final action = position == null && activateSingleOnLongPress
      ? actions.single.onPressed?.call()
      : await showAppActions(
          context: context,
          actions: actions,
          title: title,
          position: position,
        );
  if (context.mounted) action?.call();
}

Future<T?> showAppActionSheet<T>({
  required BuildContext context,
  Widget? title,
  required List<AppDialogAction<T>> actions,
  AppDialogAction<T>? cancel,
  Rect? anchorRect,
}) async {
  final style = AppPlatformStyle.of(context);
  if (style == AppPlatformStyle.cupertinoGlass &&
      cancel == null &&
      (title == null || title is Text && title.data != null) &&
      actions.every((action) => action._run == null)) {
    final index = await CNActionSheet.show<int>(
      context: context,
      title: (title as Text?)?.data,
      anchorRect: anchorRect,
      cancelLabel: '取消',
      actions: [
        for (final (index, action) in actions.indexed)
          CNActionSheetAction(
            label: action.label,
            value: index,
            enabled: action.onPressed != null,
            isDestructive: action.isDestructive,
          ),
      ],
    );
    return index == null || !context.mounted
        ? null
        : actions[index].onPressed?.call();
  }
  final cancelAction =
      cancel ?? AppDialogAction<T>(label: '取消', onPressed: () => null);
  if (AppPlatformStyle.of(context).isCupertino) {
    final colors = AppColors.of(context);
    return showCupertinoModalPopup<T>(
      context: context,
      useRootNavigator: false,
      semanticsDismissible: true,
      builder: (context) {
        Widget button(AppDialogAction<T> action) {
          final onPressed = action._activate(context);
          final button = CupertinoActionSheetAction(
            isDefaultAction: action.isDefault,
            isDestructiveAction: action.isDestructive,
            onPressed: onPressed ?? () {},
            child: Text(action.label),
          );
          if (onPressed != null) return button;
          return Semantics(
            button: true,
            enabled: false,
            label: action.label,
            child: ExcludeSemantics(
              child: ExcludeFocus(
                child: IgnorePointer(
                  child: Opacity(opacity: 0.4, child: button),
                ),
              ),
            ),
          );
        }

        return CupertinoTheme(
          data: CupertinoTheme.of(context)
              .copyWith(primaryColor: colors.accent),
          child: CupertinoActionSheet(
            title: title,
            actions: [for (final action in actions) button(action)],
            cancelButton: button(cancelAction),
          ),
        );
      },
    );
  }
  return showAppSheet<T>(
    context: context,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.titleMedium!,
                  child: title,
                ),
              ),
            for (final action in actions)
              _PopupActionButton(action: action, row: true),
            const Divider(height: 1),
            _PopupActionButton(action: cancelAction, row: true),
          ],
        ),
      ),
    ),
  );
}

/// Keeps the Material menu and its checked state, with a Cupertino checkmark.
PopupMenuItem<T> appCheckedPopupMenuItem<T>(
  BuildContext context, {
  required T value,
  required bool checked,
  required Widget child,
}) => AppPlatformStyle.of(context).isCupertino
    ? _CupertinoCheckedMenuItem(value: value, checked: checked, child: child)
    : CheckedPopupMenuItem(value: value, checked: checked, child: child);

class _CupertinoCheckedMenuItem<T> extends CheckedPopupMenuItem<T> {
  const _CupertinoCheckedMenuItem({
    required super.value,
    required super.checked,
    required super.child,
  });

  @override
  PopupMenuItemState<T, CheckedPopupMenuItem<T>> createState() =>
      _CupertinoCheckedMenuItemState<T>();
}

class _CupertinoCheckedMenuItemState<T>
    extends PopupMenuItemState<T, CheckedPopupMenuItem<T>> {
  @override
  Widget buildSemantics({required Widget child}) => Semantics(
    role: SemanticsRole.menuItemCheckbox,
    enabled: widget.enabled,
    checked: widget.checked,
    button: true,
    child: child,
  );

  @override
  Widget buildChild() => IgnorePointer(
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      leading: AppIcon(widget.checked ? Icons.check : null),
      title: widget.child,
    ),
  );
}

class AppMenuItem<T> {
  const AppMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.isDestructive = false,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool isDestructive;
}

Future<T?> showAppMenu<T>({
  required BuildContext context,
  required RelativeRect position,
  required List<AppMenuItem<T>> items,
}) {
  if (AppPlatformStyle.of(context).isCupertino) {
    return showAppActionSheet<T>(
      context: context,
      anchorRect: _menuAnchor(context, position),
      actions: [
        for (final item in items)
          AppDialogAction<T>(
            label: item.label,
            isDestructive: item.isDestructive,
            onPressed: () => item.value,
          ),
      ],
    );
  }
  final theme = Theme.of(context);
  final colors = AppColors.of(context);
  return showMenu<T>(
    context: context,
    position: position,
    semanticLabel: '操作菜单',
    elevation: 0,
    shadowColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    color: tsumugiSurface(colors, theme.brightness),
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.all(Radius.circular(10)),
      side: BorderSide(color: colors.divider),
    ),
    items: [
      for (final item in items)
        PopupMenuItem<T>(
          value: item.value,
          child: IconTheme.merge(
            data: IconThemeData(
              color: item.isDestructive ? theme.colorScheme.error : colors.text,
            ),
            child: Builder(
              builder: (context) => DefaultTextStyle.merge(
                style: TextStyle(color: IconTheme.of(context).color),
                child: item.icon == null
                    ? Text(item.label)
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 12,
                        children: [
                          AppIcon(item.icon, size: 20),
                          Flexible(child: Text(item.label)),
                        ],
                      ),
              ),
            ),
          ),
        ),
    ],
  );
}

Rect _menuAnchor(BuildContext context, RelativeRect position) {
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  return position
      .toRect(Offset.zero & overlay.size)
      .shift(overlay.localToGlobal(Offset.zero));
}

/// Keeps an icon trigger anchored to its own bounds in the navigator overlay.
class AppMenuButton<T> extends StatelessWidget {
  const AppMenuButton({
    super.key,
    required this.tooltip,
    required this.items,
    required this.onSelected,
  });

  final String tooltip;
  final List<AppMenuItem<T>> items;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertinoGlass &&
        items.isNotEmpty) {
      return CNPopupMenuButton.icon(
        buttonCustomIcon: CupertinoIcons.ellipsis,
        semanticLabel: tooltip,
        tint: AppColors.of(context).accent,
        items: [
          for (final item in items)
            CNPopupMenuItem(
              label: item.label,
              customIcon: item.icon == null
                  ? null
                  : adaptiveIcon(context, item.icon!),
              isDestructive: item.isDestructive,
            ),
        ],
        onSelected: (index) => onSelected(items[index].value),
      );
    }
    return AppIconButton(
      label: tooltip,
      icon: const AppIcon(Icons.more_vert),
      onPressed: items.isEmpty
          ? null
          : () async {
              final trigger = context.findRenderObject()! as RenderBox;
              final overlay =
                  Navigator.of(context).overlay!.context.findRenderObject()!
                      as RenderBox;
              final value = await showAppMenu<T>(
                context: context,
                position: RelativeRect.fromSize(
                  Rect.fromPoints(
                    trigger.localToGlobal(Offset.zero, ancestor: overlay),
                    trigger.localToGlobal(
                      trigger.size.bottomRight(Offset.zero),
                      ancestor: overlay,
                    ),
                  ),
                  overlay.size,
                ),
                items: items,
              );
              if (context.mounted && value != null) onSelected(value);
            },
    );
  }
}

class _PopupActionButton<T> extends StatelessWidget {
  const _PopupActionButton({required this.action, this.row = false});

  final AppDialogAction<T> action;
  final bool row;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final foreground = switch ((row, action.isDestructive, action.isDefault)) {
      (true, true, _) => tsumugiDestructive,
      (_, true, _) => Colors.white,
      (false, false, true) => colors.onAccent,
      _ => colors.text,
    };
    final background = switch ((row, action.isDestructive, action.isDefault)) {
      (true, _, _) => Colors.transparent,
      (_, true, _) => tsumugiDestructive,
      (_, _, true) => colors.accent,
      _ => colors.selected,
    };
    return TextButton(
      onPressed: action._activate(context),
      style:
          tsumugiButtonStyle(
            colors,
            foreground: foreground,
            background: background,
          ).copyWith(
            padding: WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: row ? 24 : 16, vertical: 8),
            ),
            minimumSize: WidgetStatePropertyAll(
              Size(0, row ? _controlTarget(context) : 0),
            ),
            alignment: row
                ? AlignmentDirectional.centerStart
                : Alignment.center,
            tapTargetSize: row
                ? MaterialTapTargetSize.shrinkWrap
                : MaterialTapTargetSize.padded,
            textStyle: const WidgetStatePropertyAll(
              TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
          ),
      child: row && action.icon != null
          ? Row(
              spacing: 16,
              children: [
                AppIcon(action.icon, size: 20),
                Flexible(child: Text(action.label)),
              ],
            )
          : _actionLabel(action),
    );
  }
}

Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  BoxConstraints? constraints,
}) {
  final style = AppPlatformStyle.of(context);
  final background = tsumugiSurface(
    AppColors.of(context),
    Theme.of(context).brightness,
  );
  if (style.isCupertino) {
    final captured = InheritedTheme.capture(
      from: context,
      to: Navigator.of(context).context,
    );
    return showCupertinoModalPopup<T>(
      context: context,
      useRootNavigator: false,
      semanticsDismissible: true,
      builder: (context) => captured.wrap(
        AppPlatformStyleScope(
          style: style,
          child: _CupertinoSheet(
            background: background,
            startExpanded: isScrollControlled,
            constraints: constraints,
            builder: builder,
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    backgroundColor: background,
    elevation: 0,
    shape: tsumugiSheetShape,
    constraints: constraints,
    clipBehavior: Clip.antiAlias,
    showDragHandle: true,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (context) => AppPlatformStyleScope(
      style: style,
      child: Builder(builder: builder),
    ),
  );
}

class _CupertinoSheet extends StatefulWidget {
  const _CupertinoSheet({
    required this.background,
    required this.startExpanded,
    this.constraints,
    required this.builder,
  });

  final Color background;
  final bool startExpanded;
  final BoxConstraints? constraints;
  final WidgetBuilder builder;

  @override
  State<_CupertinoSheet> createState() => _CupertinoSheetState();
}

class _CupertinoSheetState extends State<_CupertinoSheet> {
  final _detents = DraggableScrollableController();
  double _distance = 0;
  bool _startedAtHalf = false;

  @override
  void dispose() {
    _detents.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: LayoutBuilder(
      builder: (context, constraints) => DraggableScrollableSheet(
        controller: _detents,
        minChildSize: 0.5,
        initialChildSize: widget.startExpanded ? 1 : 0.5,
        maxChildSize: 1,
        expand: false,
        snap: true,
        shouldCloseOnMinExtent: false,
        builder: (context, scrollController) => Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: widget.constraints?.maxWidth ?? double.infinity,
            ),
            child: Material(
              color: widget.background,
              shape: tsumugiSheetShape,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    // 面板内容没有挂上面板的滚动控制器时，拖动条不可用（不抛异常）。
                    onVerticalDragStart: (_) {
                      if (!scrollController.hasClients) return;
                      _distance = 0;
                      _startedAtHalf = _detents.size == 0.5;
                    },
                    onVerticalDragUpdate: (details) {
                      if (!scrollController.hasClients) return;
                      _distance += details.delta.dy;
                      _detents.jumpTo(
                        (_detents.size -
                                details.delta.dy / constraints.maxHeight)
                            .clamp(0.5, 1),
                      );
                    },
                    onVerticalDragEnd: (details) {
                      if (!scrollController.hasClients) return;
                      final velocity = details.primaryVelocity ?? 0;
                      if (_startedAtHalf &&
                          _detents.size == 0.5 &&
                          _distance >= 48) {
                        Navigator.of(context).pop();
                        return;
                      }
                      _settle(
                        velocity < -450 ||
                                (velocity <= 450 && _detents.size >= 0.75)
                            ? 1
                            : 0.5,
                      );
                    },
                    onVerticalDragCancel: () {
                      if (!scrollController.hasClients) return;
                      _settle(_detents.size >= 0.75 ? 1 : 0.5);
                    },
                    child: Semantics(
                      button: true,
                      label: '调整面板高度',
                      child: Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 12),
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppColors.of(context).textSecondary,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                    onTap: () {
                      if (!scrollController.hasClients) return;
                      _settle(_detents.size == 0.5 ? 1 : 0.5);
                    },
                  ),
                  Expanded(
                    child: PrimaryScrollController(
                      controller: scrollController,
                      child: Builder(builder: widget.builder),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  void _settle(double size) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _detents.jumpTo(size);
    } else {
      _detents.animateTo(
        size,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }
}

Widget _actionLabel<T>(AppDialogAction<T> action) => action.icon == null
    ? Text(action.label)
    : Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          AppIcon(action.icon, size: 18),
          Flexible(child: Text(action.label)),
        ],
      );
