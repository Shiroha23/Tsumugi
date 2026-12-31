part of 'adaptive.dart';

/// 菜单项转成系统菜单；[indices] 记下每个条目对应 [items] 的第几项，分隔线为 -1。
({List<n.CNPopupMenuEntry> entries, List<int> indices}) _nativeMenu<T>(
  List<AppMenuItem<T>> items,
) {
  final entries = <n.CNPopupMenuEntry>[];
  final indices = <int>[];
  for (final (index, item) in items.indexed) {
    if (item.dividerBefore && entries.isNotEmpty) {
      entries.add(const n.CNPopupMenuDivider());
      indices.add(-1);
    }
    entries.add(
      n.CNPopupMenuItem(
        label: item.label,
        icon: _symbol(item.icon),
        customIcon: _glyph(item.icon),
        checked: item.selected,
        isDestructive: item.isDestructive,
      ),
    );
    indices.add(index);
  }
  return (entries: entries, indices: indices);
}

/// 系统菜单打开时盖住整个应用：点菜单外面由系统收起菜单，但触摸也会传给 Flutter，
/// 没有它就会同时点开下面的内容。
class _MenuBarrier {
  OverlayEntry? _entry;

  void show(BuildContext context) {
    hide();
    final entry = _entry = OverlayEntry(
      builder: (_) => Listener(
        key: const ValueKey('menu-barrier'),
        behavior: HitTestBehavior.opaque,
        // 只拦一次：点过之后菜单已在收起，没收到关闭的通知也不会一直挡着。
        onPointerUp: (_) => hide(),
        onPointerCancel: (_) => hide(),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
  }

  void hide() {
    _entry
      ?..remove()
      ..dispose();
    _entry = null;
  }
}

/// 点击弹出系统菜单的图标按钮。
class _NativeMenuButton extends StatefulWidget {
  const _NativeMenuButton({
    required this.menu,
    required this.symbol,
    required this.glyph,
    required this.tint,
    required this.size,
    required this.style,
  });

  final List<AppMenuItem<VoidCallback>> menu;
  final n.CNSymbol? symbol;
  final IconData? glyph;
  final Color? tint;
  final double size;
  final n.CNButtonStyle style;

  @override
  State<_NativeMenuButton> createState() => _NativeMenuButtonState();
}

class _NativeMenuButtonState extends State<_NativeMenuButton> {
  final _barrier = _MenuBarrier();

  @override
  void dispose() {
    _barrier.hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final native = _nativeMenu(widget.menu);
    return n.CNPopupMenuButton.icon(
      buttonIcon: widget.symbol,
      buttonCustomIcon: widget.glyph,
      buttonCustomIconColor: widget.glyph == null
          ? null
          : AppColors.of(context).text,
      tint: widget.tint,
      size: widget.size,
      buttonStyle: widget.style,
      items: native.entries,
      onOpened: () => _barrier.show(context),
      onClosed: _barrier.hide,
      onPathSelected: (path) {
        _barrier.hide();
        widget.menu[native.indices[path.single]].value();
      },
    );
  }
}

/// 长按 [child] 弹出的系统菜单，[child] 浮起作预览（ios.md §4.7）。
class CupertinoPreviewMenu extends StatelessWidget {
  const CupertinoPreviewMenu({
    super.key,
    required this.actions,
    required this.borderRadius,
    this.preview,
    this.previewSize,
    required this.child,
  });

  final List<AppDialogAction<VoidCallback>> actions;
  final BorderRadius borderRadius;

  /// iOS 26 菜单打开后放大显示的内容，缺省为 [child] 本身。
  final Widget? preview;
  final Size? previewSize;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // 封面的占位色是半透明的，浮起后不垫底色会透出下面的内容。
    final backdrop = c.CupertinoColors.systemBackground.resolveFrom(context);
    if (AppNativeControls.of(context)) {
      final native = _nativeMenu([
        for (final action in actions) _menuItem(action),
      ]);
      return n.CNContextMenu(
        showsPreview: true,
        previewCornerRadius: borderRadius.topLeft.x,
        previewBuilder: preview == null
            ? null
            : (_) => ColoredBox(color: backdrop, child: preview),
        previewSize: previewSize,
        items: native.entries,
        onSelected: (path) =>
            actions[native.indices[path.single]].onPressed?.call()?.call(),
        child: child,
      );
    }
    // 展开后的预览不再受原位置约束，沿用原来的大小；预览里不能再点开条目。
    return LayoutBuilder(
      builder: (context, constraints) => c.CupertinoContextMenu(
        enableHapticFeedback: true,
        actions: [
          for (final action in actions)
            Builder(
              builder: (context) => ForcedBoldText(
                child: c.CupertinoContextMenuAction(
                  isDestructiveAction: action.isDestructive,
                  trailingIcon: action.icon,
                  onPressed: () {
                    Navigator.of(context, rootNavigator: true).pop();
                    action.onPressed?.call()?.call();
                  },
                  child: Text(action.label),
                ),
              ),
            ),
        ],
        child: Builder(
          builder: (context) {
            final lifted = ModalRoute.of(context) is PopupRoute;
            return IgnorePointer(
              ignoring: lifted,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: lifted ? backdrop : null,
                  borderRadius: borderRadius,
                ),
                child: ConstrainedBox(constraints: constraints, child: child),
              ),
            );
          },
        ),
      ),
    );
  }
}

AppMenuItem<AppDialogAction<T>> _menuItem<T>(AppDialogAction<T> action) =>
    AppMenuItem(
      value: action,
      label: action.label,
      icon: action.icon,
      isDestructive: action.isDestructive,
    );

Future<T?> _showCupertinoMenu<T>(
  BuildContext context,
  RelativeRect position,
  List<AppMenuItem<T>> items,
) async {
  final overlay = Navigator.of(context).overlay!;
  final box = overlay.context.findRenderObject()! as RenderBox;
  final anchor = position.toRect(Offset.zero & box.size);
  if (AppNativeControls.of(context)) {
    final native = _nativeMenu(items);
    final barrier = _MenuBarrier()..show(context);
    final List<int>? path;
    try {
      path = await showNativeContextMenu(
        context,
        items: native.entries,
        globalPosition: box.localToGlobal(anchor.center),
      );
    } finally {
      barrier.hide();
    }
    return path == null ? null : items[native.indices[path.single]].value;
  }
  // 浮层不在按钮下面，按钮处的主题（如播放画面上固定的深色）要带过去。
  final theme = Theme.of(context);
  final cupertinoTheme = c.CupertinoTheme.of(context);
  final controller = MenuController();
  final result = Completer<T?>();
  var closing = false;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => Positioned.fromRect(
      rect: anchor,
      // 浮层里没有页面的 Material，补上默认文字样式。
      child: Theme(
        data: theme,
        child: c.CupertinoTheme(
          data: cupertinoTheme,
          child: Material(
            type: MaterialType.transparency,
            child: c.CupertinoMenuAnchor(
              controller: controller,
              // 打开时点外面只收起菜单；已经在收起时，外面的按钮照常可点。
              consumeOutsideTaps: !closing,
              onAnimationStatusChanged: (status) {
                if (status == AnimationStatus.reverse) {
                  closing = true;
                  entry.markNeedsBuild();
                }
              },
              useRootOverlay: true,
              onClose: () => WidgetsBinding.instance.addPostFrameCallback((_) {
                entry.remove();
                entry.dispose();
                if (!result.isCompleted) result.complete(null);
              }),
              menuChildren: [
                for (final item in items) ...[
                  if (item.dividerBefore) const c.CupertinoMenuDivider(),
                  c.CupertinoMenuItem(
                    isDestructiveAction: item.isDestructive,
                    // 选中即生效，不等收起动画。
                    onPressed: () => result.complete(item.value),
                    leading: item.selected
                        ? const AppIcon(Icons.check_rounded, size: 18)
                        : null,
                    trailing: item.icon == null
                        ? null
                        : AppIcon(item.icon, size: 20),
                    child: Semantics(
                      selected: item.selected,
                      child: Text(item.label),
                    ),
                  ),
                ],
              ],
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (entry.mounted) controller.open();
  });
  return result.future;
}

/// iOS 26 起是系统警告框，所以标题与内容只能是 [Text]（docs/design/ios.md §4.7）；
/// 更早的系统由 Flutter 绘制。
///
/// 这里的操作都是用户自己点出来的，删除与清除的按钮也不用红字（HIG「Alerts」：destructive
/// 只用于用户没有主动要求的破坏性操作）。
Future<T?> _showCupertinoAlert<T>(
  BuildContext context, {
  required Widget title,
  required Widget? content,
  required List<AppDialogAction<T>> actions,
}) async {
  assert(title is Text && content is Text?);
  assert(actions.every((a) => a._run == null));
  if (nativeShellOf(context) && !nativeSheetOpen) {
    final index = await showNativeAlert(
      context,
      title: (title as Text).data!,
      message: (content as Text?)?.data,
      actions: [
        for (final action in actions)
          (
            label: action.label,
            cancel: action.label == context.l10n.cancel,
            enabled: action.onPressed != null,
          ),
      ],
    );
    return index == null ? null : actions[index].onPressed?.call();
  }
  if (AppNativeControls.of(context)) {
    final result = await n.CNAlert.show<int>(
      context: context,
      title: (title as Text).data!,
      message: (content as Text?)?.data,
      actions: [
        for (final (index, action) in actions.indexed)
          n.CNAlertAction(
            label: action.label,
            value: index,
            isCancel: action.label == context.l10n.cancel,
            isDefault: action.isDefault,
            enabled: action.onPressed != null,
          ),
      ],
    );
    final index = result?.value;
    return index == null ? null : actions[index].onPressed?.call();
  }
  return c.showCupertinoDialog<T>(
    context: context,
    builder: (_) =>
        _CupertinoAlert<T>(title: title, content: content, actions: actions),
  );
}

class _CupertinoAlert<T> extends StatelessWidget {
  const _CupertinoAlert({
    required this.title,
    required this.content,
    required this.actions,
  });

  final Widget title;
  final Widget? content;
  final List<AppDialogAction<T>> actions;

  @override
  Widget build(BuildContext context) => ForcedBoldText(
    child: c.CupertinoAlertDialog(
      title: title,
      content: content == null
          ? null
          : Padding(padding: const EdgeInsets.only(top: 2), child: content),
      actions: [
        for (final action in actions)
          c.CupertinoDialogAction(
            isDefaultAction: action.isDefault,
            onPressed: action._activate(context),
            child: Text(action.label),
          ),
      ],
    ),
  );
}

/// 只填一行文字的警告框（docs/design/ios.md §4.7）；取消时返回 null。
Future<String?> showCupertinoPrompt(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  String? placeholder,
  String initialText = '',
}) async {
  if (nativeShellOf(context) && !nativeSheetOpen) {
    return showNativePrompt(
      context,
      title: title,
      message: message,
      confirm: confirm,
      placeholder: placeholder,
      initialText: initialText,
    );
  }
  if (!AppNativeControls.of(context)) {
    return c.showCupertinoDialog<String>(
      context: context,
      builder: (_) => _CupertinoPrompt(
        title: title,
        message: message,
        confirm: confirm,
        placeholder: placeholder,
        initialText: initialText,
      ),
    );
  }
  while (true) {
    final result = await n.CNAlert.show<bool>(
      context: context,
      title: title,
      message: message,
      textFields: [
        n.CNAlertTextField(placeholder: placeholder, initialText: initialText),
      ],
      actions: [
        n.CNAlertAction(
          label: context.l10n.cancel,
          value: false,
          isCancel: true,
        ),
        n.CNAlertAction(label: confirm, value: true, isDefault: true),
      ],
    );
    if (result?.value != true) return null;
    final text = result!.textFields.first.trim();
    if (text.isNotEmpty) return text;
    // 插件不能随输入停用按钮，没填就点时再问一次。
    if (!context.mounted) return null;
  }
}

class _CupertinoPrompt extends StatefulWidget {
  const _CupertinoPrompt({
    required this.title,
    required this.message,
    required this.confirm,
    required this.placeholder,
    required this.initialText,
  });

  final String title;
  final String message;
  final String confirm;
  final String? placeholder;
  final String initialText;

  @override
  State<_CupertinoPrompt> createState() => _CupertinoPromptState();
}

class _CupertinoPromptState extends State<_CupertinoPrompt> {
  late final _text = TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _text.text.trim();
    if (text.isNotEmpty) Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) => ForcedBoldText(
    child: c.CupertinoAlertDialog(
      title: Text(widget.title),
      content: Column(
        children: [
          const SizedBox(height: 2),
          Text(widget.message),
          const SizedBox(height: 16),
          c.CupertinoTextField(
            controller: _text,
            autofocus: true,
            autocorrect: false,
            keyboardType: TextInputType.url,
            placeholder: widget.placeholder,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: c.CupertinoColors.secondarySystemFill.resolveFrom(context),
              borderRadius: BorderRadius.circular(10),
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        c.CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.cancel),
        ),
        ListenableBuilder(
          listenable: _text,
          builder: (context, _) => c.CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: _text.text.trim().isEmpty ? null : _submit,
            child: Text(widget.confirm),
          ),
        ),
      ],
    ),
  );
}

Future<T?> _showCupertinoActionSheet<T>(
  BuildContext context, {
  Widget? title,
  Widget? message,
  required List<AppDialogAction<T>> actions,
  required AppDialogAction<T> cancel,
}) async {
  if (AppNativeControls.of(context)) {
    final index = await n.CNActionSheet.show<int>(
      context: context,
      title: title is Text ? title.data : null,
      message: message is Text ? message.data : null,
      cancelLabel: cancel.label,
      actions: [
        for (final (index, action) in actions.indexed)
          n.CNActionSheetAction(
            label: action.label,
            value: index,
            isDestructive: action.isDestructive,
            enabled: action.onPressed != null,
          ),
      ],
    );
    return (index == null ? cancel : actions[index]).onPressed?.call();
  }
  return c.showCupertinoModalPopup<T>(
    context: context,
    builder: (context) => ForcedBoldText(
      child: c.CupertinoActionSheet(
        title: title,
        message: message,
        actions: [
          for (final action in actions)
            c.CupertinoActionSheetAction(
              isDefaultAction: action.isDefault,
              isDestructiveAction: action.isDestructive,
              onPressed: action._activate(context) ?? () {},
              child: Text(action.label),
            ),
        ],
        cancelButton: c.CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: cancel._activate(context)!,
          child: Text(cancel.label),
        ),
      ),
    ),
  );
}
