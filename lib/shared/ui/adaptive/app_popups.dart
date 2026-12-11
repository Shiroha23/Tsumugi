part of 'adaptive.dart';

class AppDialogAction<T> {
  const AppDialogAction({
    required this.label,
    required this.onPressed,
    this.isDefault = false,
    this.isDestructive = false,
    this.icon,
  });

  final String label;

  /// Called on activation. Its return value becomes the popup result.
  final T? Function()? onPressed;
  final bool isDefault;
  final bool isDestructive;
  final IconData? icon;

  VoidCallback? _activate(BuildContext context) {
    final callback = onPressed;
    return callback == null
        ? null
        : () {
            final navigator = Navigator.of(context);
            navigator.pop<T>(callback());
          };
  }
}

Future<T?> showAppDialog<T>({
  required BuildContext context,
  required Widget title,
  required Widget content,
  required List<AppDialogAction<T>> actions,
  bool barrierDismissible = true,
}) {
  final style = AppPlatformStyle.of(context);
  final colors = AppColors.of(context);
  if (style == AppPlatformStyle.cupertino) {
    return showCupertinoDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (context) => CupertinoTheme(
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
                child: Text(action.label),
              ),
          ],
        ),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    animationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (context) {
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
    },
  );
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
              if (action.icon != null) Icon(action.icon, size: 18),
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
  Offset? position,
  bool activateSingleOnLongPress = false,
}) async {
  final action = position == null && activateSingleOnLongPress
      ? actions.single.onPressed?.call()
      : await showAppActions(
          context: context,
          actions: actions,
          position: position,
        );
  if (context.mounted) action?.call();
}

Future<T?> showAppActionSheet<T>({
  required BuildContext context,
  Widget? title,
  required List<AppDialogAction<T>> actions,
  AppDialogAction<T>? cancel,
}) {
  final cancelAction =
      cancel ?? AppDialogAction<T>(label: '取消', onPressed: () => null);
  if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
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
                Icon(action.icon, size: 20),
                Flexible(child: Text(action.label)),
              ],
            )
          : Text(action.label),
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
  if (style == AppPlatformStyle.cupertino) {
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
            heightFactor: isScrollControlled ? 0.94 : 0.5625,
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
    required this.heightFactor,
    this.constraints,
    required this.builder,
  });

  final Color background;
  final double heightFactor;
  final BoxConstraints? constraints;
  final WidgetBuilder builder;

  @override
  State<_CupertinoSheet> createState() => _CupertinoSheetState();
}

class _CupertinoSheetState extends State<_CupertinoSheet> {
  double _drag = 0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Material(
      color: widget.background,
      shape: tsumugiSheetShape,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: (widget.constraints ?? const BoxConstraints()).enforce(
          BoxConstraints(
            maxHeight: constraints.maxHeight * widget.heightFactor,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) => _drag = 0,
              onVerticalDragUpdate: (details) => _drag += details.delta.dy,
              onVerticalDragEnd: (details) {
                if (_drag >= 48 || (details.primaryVelocity ?? 0) > 450) {
                  Navigator.of(context).pop();
                }
              },
              child: Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.of(context).textSecondary
                        .withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            Flexible(child: Builder(builder: widget.builder)),
          ],
        ),
      ),
    ),
  );
}
