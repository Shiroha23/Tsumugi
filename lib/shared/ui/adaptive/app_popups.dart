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

/// [actionSheet] 为 true 时 iOS 改用操作表（清空这类操作，ios.md §4.7）。
/// [form] 为 true 时 iOS 改用底部表单（要填写或核对内容的流程），内容须为 [AppDialog]。
/// [sheet] 为 true 时安卓改用底部面板，内容须为 [AppDialog.sheet] 的 [AppDialog]。
Future<T?> showAppDialog<T>({
  required BuildContext context,
  Widget? title,
  Widget? content,
  List<AppDialogAction<T>>? actions,
  IconData? icon,
  WidgetBuilder? builder,
  bool barrierDismissible = true,
  bool sheet = false,
  bool form = false,
  bool actionSheet = false,
}) {
  assert(
    builder == null
        ? title != null && actions != null
        : title == null && content == null && actions == null && icon == null,
  );
  Widget standard(BuildContext _) => AppDialog<T>(
    icon: icon,
    title: title!,
    content: content ?? const SizedBox.shrink(),
    actions: actions!,
  );
  if (_fluent(context)) {
    final navigator = Navigator.of(context, rootNavigator: true);
    return navigator.push(
      _FluentControlDialogRoute<T>(
        context: context,
        builder: builder ?? standard,
        themes: InheritedTheme.capture(from: context, to: navigator.context),
        barrierColor: f.FluentTheme.of(context).resources.smokeFillColorDefault,
        barrierDismissible: barrierDismissible,
        reduce: MediaQuery.disableAnimationsOf(context),
      ),
    );
  }
  if (sheet && _material(context)) {
    return _showMaterialSheet<T>(
      context: context,
      isScrollControlled: true,
      dismissible: barrierDismissible,
      builder: builder ?? standard,
    );
  }
  if (_cupertino(context) && builder == null) {
    if (actionSheet) {
      return _showCupertinoActionSheet<T>(
        context,
        title: title,
        message: content,
        actions: [
          for (final action in actions!)
            if (action.label != context.l10n.cancel) action,
        ],
        cancel: actions.firstWhere(
          (action) => action.label == context.l10n.cancel,
        ),
      );
    }
    return _showCupertinoAlert<T>(
      context,
      title: title!,
      content: content,
      actions: actions!,
    );
  }
  if (_cupertino(context) && form) {
    return showAppSheet<T>(
      context: context,
      isScrollControlled: true,
      grouped: true,
      root: true,
      dismissible: barrierDismissible,
      builder: builder!,
    );
  }
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    animationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: builder ?? standard,
  );
}

class _FluentControlDialogRoute<T> extends f.FluentDialogRoute<T> {
  _FluentControlDialogRoute({
    required super.context,
    required super.builder,
    required super.themes,
    required super.barrierColor,
    required super.barrierDismissible,
    required this.reduce,
  }) : super(
         transitionDuration: reduce
             ? fluentControlFadeDuration
             : const Duration(milliseconds: 250),
       );

  final bool reduce;
  double _dismissFrom = 1;

  @override
  Duration get reverseTransitionDuration =>
      reduce ? fluentControlFadeDuration : const Duration(milliseconds: 167);

  @override
  AnimationController createAnimationController() => AnimationController(
    vsync: navigator!,
    duration: transitionDuration,
    reverseDuration: reverseTransitionDuration,
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  bool didPop(T? result) {
    _dismissFrom = animation!.value;
    return super.didPop(result);
  }

  double _fade(double progress, Duration duration) =>
      (progress *
              duration.inMilliseconds /
              fluentControlFadeDuration.inMilliseconds)
          .clamp(0.0, 1.0);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final progress = animation.value;
      final closing = animation.status == AnimationStatus.reverse;
      final elapsed = _dismissFrom - progress;
      final opacity = closing
          ? (_fade(_dismissFrom, transitionDuration) -
                    elapsed *
                        reverseTransitionDuration.inMilliseconds /
                        fluentControlFadeDuration.inMilliseconds)
                .clamp(0.0, 1.0)
          : _fade(progress, transitionDuration);
      final scale = closing
          ? 1.05 -
                .05 *
                    fluentControlEntranceCurve.transform(_dismissFrom) *
                    (1 -
                        fluentControlEntranceCurve.transform(
                          elapsed.clamp(0.0, 1.0),
                        ))
          : 1.05 - .05 * fluentControlEntranceCurve.transform(progress);
      return Opacity(
        opacity: opacity,
        child: reduce ? child : Transform.scale(scale: scale, child: child),
      );
    },
  );
}

/// Dialog surface for a stateful flow supplied to [showAppDialog].
class AppDialog<T> extends StatelessWidget {
  const AppDialog({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    required this.content,
    required this.actions,
    this.sheet = false,
    this.formChildren,
  });

  /// iOS 底部表单里自带分组的内容，代替放在一张卡片里的 [content]。
  final List<Widget>? formChildren;

  /// 安卓画成底部面板的内容，与 [showAppDialog] 的 `sheet` 一起用。
  final bool sheet;

  /// 底部面板标题下的说明。
  final Widget? subtitle;

  /// 标题上方的图标，只在安卓显示；有图标时标题居中。
  final IconData? icon;
  final Widget title;
  final Widget content;
  final List<AppDialogAction<T>> actions;

  @override
  Widget build(BuildContext context) {
    if (_fluent(context)) {
      // 照 WinUI ContentDialog：主按钮（强调色）在最左，其次是其他按钮，关闭按钮「取消」在最右。
      bool primary(AppDialogAction<T> a) => a.isDefault || a.isDestructive;
      final defaultFirst = [
        ...actions.where(primary),
        ...actions.where((a) => !primary(a) && a.label != context.l10n.cancel),
        ...actions.where((a) => !primary(a) && a.label == context.l10n.cancel),
      ];
      // 宽度随内容（同 WinUI ContentDialog），最小 420 照画板、最大 548 照 WinUI；
      // fluent_ui 的按钮行用 Expanded，会把对话框撑到最大宽，所以先按内容的固有宽度定宽。
      return Center(
        child: IntrinsicWidth(
          child: f.ContentDialog(
            constraints: const BoxConstraints(
              minWidth: 420,
              maxWidth: 548,
              maxHeight: 756,
            ),
            title: title,
            content: SingleChildScrollView(child: content),
            actions: [
              for (final action in defaultFirst)
                _PopupActionButton(action: action),
            ],
          ),
        ),
      );
    }
    if (_material(context) && sheet) {
      return _MaterialSheetDialog<T>(
        title: title,
        subtitle: subtitle,
        content: content,
        actions: actions,
      );
    }
    if (_material(context)) {
      return AlertDialog(
        icon: icon == null ? null : Icon(icon, size: 24),
        title: title,
        content: content,
        scrollable: true,
        actions: [
          for (final action in actions) _PopupActionButton(action: action),
        ],
      );
    }
    return _CupertinoFormSheet<T>(
      title: title,
      actions: actions,
      children: formChildren ?? [_FormCard(child: content)],
    );
  }
}

/// 安卓的面板没有「取消」行（下滑或点遮罩关闭）；[subtitle] 与 [leading] 只在安卓的头部显示。
Future<T?> showAppActionSheet<T>({
  required BuildContext context,
  Widget? title,
  Widget? subtitle,
  Widget? leading,
  required List<AppDialogAction<T>> actions,
  AppDialogAction<T>? cancel,
}) {
  if (_material(context)) {
    return showAppSheet<T>(
      context: context,
      // 操作行较多时不受默认的 9/16 高度限制。
      isScrollControlled: true,
      builder: (_) => _MaterialActionSheet<T>(
        title: title,
        subtitle: subtitle,
        leading: leading,
        actions: actions,
      ),
    );
  }
  final cancelAction =
      cancel ??
      AppDialogAction<T>(label: context.l10n.cancel, onPressed: () => null);
  return _showCupertinoActionSheet<T>(
    context,
    title: title,
    actions: actions,
    cancel: cancelAction,
  );
}

/// 同一组操作可作为长按面板，或从全局鼠标坐标弹出浮动菜单。
Future<T?> showAppContextActions<T>({
  required BuildContext context,
  required Widget title,
  Widget? subtitle,
  Widget? leading,
  required List<AppDialogAction<T>> actions,
  Offset? position,
}) async {
  if (position == null) {
    if (_material(context)) HapticFeedback.mediumImpact();
    return showAppActionSheet(
      context: context,
      title: title,
      subtitle: subtitle,
      leading: leading,
      actions: actions,
    );
  }
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final anchor = overlay.globalToLocal(position);
  final action = await showAppMenu(
    context: context,
    position: RelativeRect.fromSize(anchor & Size.zero, overlay.size),
    items: [
      for (final action in actions)
        AppMenuItem(
          value: action,
          label: action.label,
          icon: action.icon,
          isDestructive: action.isDestructive,
        ),
    ],
  );
  return context.mounted ? action?.onPressed?.call() : null;
}

Future<void> runAppContextAction({
  required BuildContext context,
  required String title,
  String? subtitle,
  Widget? leading,
  required List<AppDialogAction<VoidCallback>> actions,
  Offset? position,
}) async {
  final action = await showAppContextActions(
    context: context,
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    leading: leading,
    actions: actions,
    position: position,
  );
  if (context.mounted) action?.call();
}

class AppMenuItem<T> {
  const AppMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.isDestructive = false,
    this.selected = false,
    this.dividerBefore = false,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool isDestructive;
  final bool selected;
  final bool dividerBefore;
}

Future<T?> showAppMenu<T>({
  required BuildContext context,
  required RelativeRect position,
  required List<AppMenuItem<T>> items,
}) {
  if (_fluent(context)) {
    final hasIcons = items.any((item) => item.icon != null);
    return _showFlyout<T>(
      context,
      position,
      (context) => _FluentMenuSurface(
        items: [
          for (final item in items) ...[
            if (item.dividerBefore) const f.MenuFlyoutSeparator(),
            f.MenuFlyoutItem(
              selected: item.selected,
              leading: item.icon == null
                  ? (hasIcons ? const Icon(null) : null)
                  : Icon(AppIcons.of(context, item.icon)),
              text: Text(
                item.label,
                style: item.isDestructive
                    ? TextStyle(color: Theme.of(context).colorScheme.error)
                    : null,
              ),
              closeAfterClick: false,
              onPressed: () => Navigator.of(context).pop(item.value),
            ),
          ],
        ],
      ),
      menu: true,
    );
  }
  if (_material(context)) {
    final overlay = Overlay.of(context);
    final controller = MenuController();
    final result = Completer<T?>();
    T? selected;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => Positioned(
        left: position.left,
        top: position.top,
        child: MenuAnchor(
          controller: controller,
          onClose: () {
            // MenuItemButton defers the selection callback until focus is restored.
            WidgetsBinding.instance.endOfFrame.then((_) {
              entry.remove();
              entry.dispose();
              result.complete(selected);
            });
          },
          menuChildren: _menuItems(context, items, (value) => selected = value),
          child: const SizedBox.shrink(),
        ),
      ),
    );
    overlay.insert(entry);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (entry.mounted) controller.open();
    });
    return result.future;
  }
  return _showCupertinoMenu(context, position, items);
}

List<Widget> _menuItems<T>(
  BuildContext context,
  List<AppMenuItem<T>> items,
  ValueChanged<T> select,
) => [
  for (final item in items) ...[
    if (item.dividerBefore) const Divider(),
    MenuItemButton(
      onPressed: () => select(item.value),
      style: item.isDestructive
          ? MenuItemButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            )
          : null,
      leadingIcon: item.selected
          ? const Icon(Icons.check_rounded)
          : item.icon != null
          ? Icon(AppIcons.of(context, item.icon))
          // 有打勾的项时，其他项留出同样的位置，文字才对得齐。
          : items.any((item) => item.selected)
          ? const SizedBox(width: 24)
          : null,
      child: Text(item.label),
    ),
  ],
];

/// Keeps an icon trigger anchored to its own bounds in the navigator overlay.
class AppMenuButton<T> extends StatelessWidget {
  const AppMenuButton({
    super.key,
    required this.tooltip,
    required this.items,
    required this.onSelected,
    this.onOpenChanged,
    this.icon,
    this.child,
    this.small = false,
    this.triggerBuilder,
  });

  final String tooltip;
  final List<AppMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final ValueChanged<bool>? onOpenChanged;
  final Widget? icon;
  final Widget? child;

  /// 安卓列表行尾的小按钮（40，图标 20）。
  final bool small;

  /// 自定义的触发按钮，参数是打开菜单的动作；为 null 时用 [icon] 或 [child] 的默认样子。
  final Widget Function(VoidCallback? open)? triggerBuilder;

  @override
  Widget build(BuildContext context) {
    final notifyOpen = onOpenChanged;
    if (_material(context)) {
      return MenuAnchor(
        onOpen: notifyOpen == null ? null : () => notifyOpen(true),
        onClose: notifyOpen == null
            ? null
            : () async {
                // MenuItemButton 在菜单关闭、焦点恢复后才回调选择。
                await WidgetsBinding.instance.endOfFrame;
                notifyOpen(false);
              },
        menuChildren: _menuItems(context, items, onSelected),
        builder: (context, controller, _) {
          final toggle = items.isEmpty
              ? null
              : controller.isOpen
              ? controller.close
              : controller.open;
          if (triggerBuilder case final builder?) return builder(toggle);
          return child == null
              ? AppIconButton(
                  label: tooltip,
                  icon: icon ?? const Icon(Icons.more_vert_rounded),
                  onPressed: toggle,
                  variant: small
                      ? AppIconButtonVariant.small
                      : AppIconButtonVariant.standard,
                )
              : Tooltip(
                  message: tooltip,
                  child: FilledButton.tonal(onPressed: toggle, child: child!),
                );
        },
      );
    }
    final onPressed = items.isEmpty
        ? null
        : () async {
            final trigger = context.findRenderObject()! as RenderBox;
            final overlay =
                Navigator.of(context).overlay!.context.findRenderObject()!
                    as RenderBox;
            try {
              notifyOpen?.call(true);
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
            } finally {
              notifyOpen?.call(false);
            }
          };
    if (triggerBuilder case final builder?) return builder(onPressed);
    return child == null
        ? AppIconButton(
            label: tooltip,
            icon: icon ?? const Icon(Icons.more_vert),
            onPressed: onPressed,
          )
        : AppTooltip(
            message: tooltip,
            child: AppButton(
              variant: AppButtonVariant.secondary,
              icon: icon,
              onPressed: onPressed,
              child: child!,
            ),
          );
  }
}

/// 点开菜单再选择的芯片（某个仓库的「全部语言」）。只用于安卓页面。
class AppMenuChip<T> extends StatelessWidget {
  const AppMenuChip({
    super.key,
    required this.label,
    this.semanticLabel,
    required this.selected,
    required this.items,
    required this.onSelected,
  });

  final String label;
  final String? semanticLabel;

  /// 已选择了默认值之外的一项。
  final bool selected;
  final List<AppMenuItem<T>> items;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: _menuItems(context, items, onSelected),
    builder: (context, controller, _) => _MaterialChip(
      label: Text(label, semanticsLabel: semanticLabel),
      selected: selected,
      mutuallyExclusive: false,
      showCheckmark: false,
      dropdown: true,
      onTap: controller.isOpen ? controller.close : controller.open,
    ),
  );
}

class _PopupActionButton<T> extends StatelessWidget {
  const _PopupActionButton({required this.action});

  final AppDialogAction<T> action;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (_fluent(context)) {
      return AppButton(
        onPressed: action._activate(context),
        variant: action.isDestructive
            ? AppButtonVariant.destructive
            : action.isDefault
            ? AppButtonVariant.primary
            : AppButtonVariant.secondary,
        icon: action.icon == null ? null : Icon(action.icon),
        child: Text(action.label),
      );
    }
    if (_material(context)) {
      return AppButton(
        onPressed: action._activate(context),
        variant: action.isDestructive
            ? AppButtonVariant.dangerText
            : AppButtonVariant.text,
        icon: action.icon == null ? null : Icon(action.icon),
        child: Text(action.label),
      );
    }
    final (foreground, background) = switch (action) {
      AppDialogAction(isDestructive: true) => (
        Colors.white,
        tsumugiDestructive,
      ),
      AppDialogAction(isDefault: true) => (colors.onAccent, colors.accent),
      _ => (colors.text, colors.selected),
    };
    return TextButton(
      onPressed: action._activate(context),
      style:
          tsumugiButtonStyle(
            colors,
            foreground: foreground,
            background: background,
          ).copyWith(
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
            minimumSize: const WidgetStatePropertyAll(Size(36, 36)),
            alignment: Alignment.center,
            visualDensity: VisualDensity.standard,
            tapTargetSize: _tapTargetSize(context),
            textStyle: const WidgetStatePropertyAll(
              TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
          ),
      child: _actionLabel(action),
    );
  }
}

/// [grouped] 只用于 iOS：灰底的圆角卡片，里面放分组列表（ios.md §4.7）。
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  BoxConstraints? constraints,
  bool grouped = false,
  bool dismissible = true,
  bool root = false,
}) {
  if (_fluent(context)) {
    final size = Overlay.of(context).context.size!;
    return _showFlyout<T>(
      context,
      RelativeRect.fromSize(
        Rect.fromCenter(center: Offset(size.width / 2, 0), width: 0, height: 0),
        size,
      ),
      (context) => f.FlyoutContent(
        child: ConstrainedBox(
          constraints: constraints ?? const BoxConstraints(maxWidth: 480),
          child: builder(context),
        ),
      ),
    );
  }
  if (_material(context)) {
    return _showMaterialSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      constraints: constraints,
      builder: builder,
    );
  }
  final background = tsumugiSurface(
    AppColors.of(context),
    Theme.of(context).brightness,
  );
  return showModalBottomSheet<T>(
    context: context,
    // iPhone 的标签栏、iPad 的侧边栏在内容导航器之外，遮罩也要盖住它们。
    useRootNavigator: root || CupertinoPadScope.of(context) != null,
    isScrollControlled: isScrollControlled,
    isDismissible: dismissible,
    // 下拉等同于取消（HIG「Sheets」）。
    enableDrag: grouped || dismissible,
    barrierColor: grouped
        ? _CupertinoSheetCard.barrier.resolveFrom(context)
        : null,
    useSafeArea: grouped,
    backgroundColor: grouped ? Colors.transparent : background,
    elevation: 0,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    shape: grouped ? const RoundedRectangleBorder() : tsumugiSheetShape,
    constraints: constraints,
    clipBehavior: grouped ? Clip.none : Clip.antiAlias,
    showDragHandle: !grouped,
    builder: grouped
        ? (context) => c.CupertinoUserInterfaceLevel(
            data: c.CupertinoUserInterfaceLevelData.elevated,
            child: _CupertinoSheetCard(child: Builder(builder: builder)),
          )
        : builder,
  );
}

Widget _actionLabel<T>(AppDialogAction<T> action) => action.icon == null
    ? Text(action.label)
    : Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Icon(action.icon, size: 18),
          Flexible(child: Text(action.label)),
        ],
      );

// A transient target also supports pointer menus without a permanent button.
Future<T?> _showFlyout<T>(
  BuildContext context,
  RelativeRect position,
  WidgetBuilder builder, {
  bool menu = false,
}) async {
  final overlay = Overlay.of(context);
  final controller = f.FlyoutController();
  // 浮出层画在 Overlay 里；触发处换过主题（画面上的深色控件）时要带过去。
  final themes = InheritedTheme.capture(from: context, to: overlay.context);
  Widget themed(BuildContext _) => themes.wrap(Builder(builder: builder));
  final entry = OverlayEntry(
    builder: (_) => Positioned.fromRelativeRect(
      rect: position,
      child: IgnorePointer(
        child: f.FlyoutTarget(
          controller: controller,
          child: const SizedBox.shrink(),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  try {
    await WidgetsBinding.instance.endOfFrame;
    if (!context.mounted || !entry.mounted) return null;
    if (menu) {
      return await _showFluentMenu<T>(controller, context, position, themed);
    }
    if (!MediaQuery.disableAnimationsOf(context)) {
      return await controller.showFlyout<T>(builder: themed);
    }
    return await controller.showFlyout<T>(
      builder: themed,
      transitionDuration: const Duration(milliseconds: 83),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  } finally {
    entry.remove();
    entry.dispose();
    controller.dispose();
  }
}
