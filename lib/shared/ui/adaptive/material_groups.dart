part of 'adaptive.dart';

// 安卓的设置分组、信息卡片与底部面板，规格见 docs/design/android.md §4.6、§4.7。

/// 一行在分组里的位置，决定它的圆角：首尾 20，相接处 4。
class _GroupPosition extends InheritedWidget {
  const _GroupPosition({
    required this.first,
    required this.last,
    required super.child,
  });

  final bool first;
  final bool last;

  static OutlinedBorder? maybeShapeOf(BuildContext context) {
    final position = context
        .dependOnInheritedWidgetOfExactType<_GroupPosition>();
    if (position == null) return null;
    Radius corner(bool outer) => Radius.circular(outer ? 20 : 4);
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: corner(position.first),
        bottom: corner(position.last),
      ),
    );
  }

  @override
  bool updateShouldNotify(_GroupPosition old) =>
      old.first != first || old.last != last;
}

/// 分组里的第 [index] 行（共 [count] 行），供 SliverList 按需构建。
/// 其中的 [AppListTile] 与 [AppSwitchTile] 在安卓上画成分组行；其他平台原样显示。
class AppGroupItem extends StatelessWidget {
  const AppGroupItem({
    super.key,
    required this.index,
    required this.count,
    required this.child,
  });

  final int index;
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!_material(context)) return child;
    final last = index == count - 1;
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 2),
      child: _GroupPosition(first: index == 0, last: last, child: child),
    );
  }
}

class _DraggedRow extends InheritedWidget {
  const _DraggedRow({required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DraggedRow>() != null;

  @override
  bool updateShouldNotify(_DraggedRow old) => false;
}

/// 排序时被拖起的分组行（画板 A2-12）：surfaceContainerHigh、圆角 16、带阴影，
/// 底板比原来的行左右各宽 4，文字位置不变。[last] 为它原来是否在分组末尾。
class AppDraggedRow extends StatelessWidget {
  const AppDraggedRow({super.key, required this.last, required this.child});

  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned(
        left: -4,
        right: -4,
        top: 0,
        bottom: last ? 0 : 2,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0x38000000),
                offset: Offset(0, 6),
                blurRadius: 16,
              ),
            ],
          ),
        ),
      ),
      _DraggedRow(child: child),
    ],
  );
}

/// 设置分组：可带小标题，各行间距 2。
class AppSettingsGroup extends StatelessWidget {
  const AppSettingsGroup({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title case final title?) AppGroupTitle(title),
      for (final (index, child) in children.indexed)
        AppGroupItem(index: index, count: children.length, child: child),
    ],
  );
}

/// 分组小标题：14 Medium、primary。
class AppGroupTitle extends StatelessWidget {
  const AppGroupTitle(
    this.title, {
    super.key,
    this.padding = const EdgeInsets.fromLTRB(4, 14, 4, 8),
  });

  final String title;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

/// 区块标题与右侧的文字按钮（「继续 · 全部历史」「本周热门 · 更多」），高 48。
/// 文字左右与 [insets] 对齐，按钮的内边距伸到边距里。只用于安卓页面。
class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({
    super.key,
    required this.title,
    this.style,
    this.insets = EdgeInsets.zero,
    this.trailing,
    this.actionLabel,
    this.actionKey,
    this.onAction,
  });

  final String title;

  /// 默认 16 Medium。
  final TextStyle? style;
  final EdgeInsets insets;

  /// 放在标题与文字按钮之间。
  final Widget? trailing;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onAction;

  static const _buttonPadding = 12.0;

  @override
  Widget build(BuildContext context) {
    final action = actionLabel;
    return Padding(
      padding: insets.copyWith(
        right: action == null
            ? insets.right
            : math.max(0, insets.right - _buttonPadding),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: style ?? AppTypography.of(context).groupTitle,
                ),
              ),
            ),
            ?trailing,
            if (action != null)
              AppButton(
                key: actionKey,
                variant: AppButtonVariant.text,
                onPressed: onAction,
                child: Text(action),
              ),
          ],
        ),
      ),
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.shape,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.padding,
    this.gap = 16,
    this.minHeight = 0,
    this.selected = false,
  });

  final OutlinedBorder shape;
  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final EdgeInsetsGeometry? padding;
  final double gap;
  final double minHeight;

  /// 当前项：secondaryContainer 底、onSecondaryContainer 字。
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final foreground = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurface;
    Color tone(Color color) =>
        enabled ? color : scheme.onSurface.withValues(alpha: 0.38);
    return _TapSurface(
      color: _DraggedRow.of(context)
          ? Colors.transparent
          : selected
          ? scheme.secondaryContainer
          : scheme.surfaceContainer,
      foreground: foreground,
      shape: shape,
      onTap: enabled ? onTap : null,
      onLongPress: enabled ? onLongPress : null,
      child: Container(
        constraints: BoxConstraints(minHeight: minHeight),
        padding:
            padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          spacing: gap,
          children: [
            if (leading case final leading?)
              IconTheme.merge(
                data: IconThemeData(
                  size: 24,
                  color: tone(scheme.onSurfaceVariant),
                ),
                child: leading,
              ),
            Expanded(
              child: Column(
                // 高度固定时（AppGridCell）文字仍要垂直居中。
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  DefaultTextStyle(
                    style: text.bodyLarge!.copyWith(color: tone(foreground)),
                    child: title,
                  ),
                  if (subtitle case final subtitle?)
                    DefaultTextStyle(
                      style: text.bodyMedium!.copyWith(
                        color: tone(scheme.onSurfaceVariant),
                      ),
                      child: subtitle,
                    ),
                ],
              ),
            ),
            if (trailing case final trailing?)
              IconTheme.merge(
                data: IconThemeData(
                  size: 20,
                  color: tone(scheme.onSurfaceVariant),
                ),
                child: trailing,
              ),
          ],
        ),
      ),
    );
  }
}

/// 单独一行的卡片（搜索的「收藏中」）：圆角 16、surfaceContainer。只用于安卓页面。
class AppCardRow extends StatelessWidget {
  const AppCardRow({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => _GroupRow(
    shape: _rounded(16),
    padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
    gap: 12,
    leading: leading,
    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTypography.of(context).supporting,
    ),
    trailing: trailing,
    onTap: onTap,
  );
}

/// 网格里的一项（宽屏详情的章节）：高 52、圆角 12。只用于安卓页面。
class AppGridCell extends StatelessWidget {
  const AppGridCell({
    super.key,
    required this.title,
    this.semanticLabel,
    this.titleStyle = const TextStyle(),
    this.note,
    this.trailing,
    this.selected = false,
    required this.onTap,
  });

  final String title;
  final String? semanticLabel;
  final TextStyle titleStyle;

  /// 标题右侧的 12 号小字；一行放不下时移到标题下面，不挤掉标题。
  final String? note;
  final Widget? trailing;
  final bool selected;
  final VoidCallback onTap;

  static const _gap = 8.0;

  /// 固定网格行高时用：默认字号为 52，字号放大后按两行文字撑开。
  static double heightOf(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return math.max(52, scaler.scale(15) * 1.5 + scaler.scale(12) * 1.4 + 10);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge!.merge(titleStyle);
    final noteStyle = theme.textTheme.bodySmall!.copyWith(
      color: selected
          ? theme.colorScheme.onSecondaryContainer
          : theme.colorScheme.onSurfaceVariant,
    );
    double widthOf(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final titleText = Text(
      title,
      semanticsLabel: semanticLabel,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: titleStyle,
    );
    final noteText = note == null
        ? null
        : Text(
            note!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: noteStyle,
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        final inline =
            noteText != null &&
            widthOf(title, style) + widthOf(note!, noteStyle) + _gap <=
                constraints.maxWidth - 32 - (trailing == null ? 0 : 18 + _gap);
        return Semantics(
          selected: selected,
          child: _GroupRow(
            shape: _rounded(12),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            gap: _gap,
            selected: selected,
            title: inline
                ? Row(
                    spacing: _gap,
                    children: [
                      Expanded(child: titleText),
                      noteText,
                    ],
                  )
                : titleText,
            subtitle: inline ? null : noteText,
            trailing: trailing,
            onTap: onTap,
          ),
        );
      },
    );
  }
}

/// 设置里的颜色色块：44×44、圆角 14，触控区 48；选中时加对勾。只用于安卓页面。
class AppSwatchButton extends StatelessWidget {
  const AppSwatchButton({
    super.key,
    required this.label,
    required this.color,
    required this.foreground,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final Color foreground;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    inMutuallyExclusiveGroup: true,
    checked: selected,
    button: true,
    enabled: onTap != null,
    child: _MinTapTarget(
      child: _TapSurface(
        color: color,
        foreground: foreground,
        shape: _rounded(14),
        onTap: onTap,
        child: SizedBox.square(
          dimension: 44,
          child: selected
              ? Icon(Icons.check_rounded, size: 24, color: foreground)
              : null,
        ),
      ),
    ),
  );
}

/// 页面里的说明卡片：图标、标题、正文与下方按钮。只用于安卓页面。
class AppInfoCard extends StatelessWidget {
  const AppInfoCard({
    super.key,
    required this.icon,
    this.title,
    this.message,
    this.actions = const [],
    this.error = false,
    this.messageMaxLines,
  });

  final IconData icon;
  final String? title;
  final String? message;
  final int? messageMaxLines;
  final List<Widget> actions;

  /// 出错时用 errorContainer。
  final bool error;

  /// 深色时与出错的卡片上，`outlineVariant` 与卡片底色几乎相同，描边改用 `outline`。
  OutlinedButtonThemeData _outlinedOnCard(BuildContext context) {
    final data = OutlinedButtonTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (scheme.brightness == Brightness.light && !error) return data;
    return OutlinedButtonThemeData(
      variant: data.variant,
      style: (data.style ?? const ButtonStyle()).copyWith(
        side: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? null
              : BorderSide(color: scheme.outline),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final foreground = error
        ? scheme.onErrorContainer
        : scheme.onSecondaryContainer;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: error ? scheme.errorContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 22, color: foreground),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title case final title?)
                    Text(
                      title,
                      style: text.titleMedium?.copyWith(color: foreground),
                    ),
                  if (title != null && message != null)
                    const SizedBox(height: 4),
                  if (message case final message?)
                    Text(
                      message,
                      maxLines: messageMaxLines,
                      overflow: messageMaxLines == null
                          ? null
                          : TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(color: foreground),
                    ),
                  if (actions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: OutlinedButtonTheme(
                        data: _outlinedOnCard(context),
                        child: Wrap(spacing: 8, children: actions),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 底部面板：进入用 Default Spatial 弹簧，退出用 Fast Effects，遮罩用 Default Effects。
/// 弹簧越过终点的部分被截掉，面板不会离开屏幕底边。
class _MaterialSheetRoute<T> extends ModalBottomSheetRoute<T>
    with _SpringModalRoute<T> {
  _MaterialSheetRoute({
    required super.builder,
    required super.capturedThemes,
    required super.isScrollControlled,
    required super.barrierLabel,
    required super.barrierOnTapHint,
    required super.modalBarrierColor,
    required this.reduceMotion,
    required bool dismissible,
    super.constraints,
  }) : super(
         isDismissible: dismissible,
         enableDrag: dismissible,
         showDragHandle: false,
         // 内容很高时停在状态栏之下。
         useSafeArea: true,
         sheetAnimationStyle: reduceMotion
             ? AnimationStyle.noAnimation
             : const AnimationStyle(
                 curve: Curves.linear,
                 reverseCurve: Curves.linear,
               ),
       );

  @override
  final bool reduceMotion;
  @override
  SpringDescription get enterSpring => Springs.expressiveDefaultSpatial;
  @override
  SpringDescription get exitSpring => Springs.expressiveFastEffects;
}

/// 弹出层的弹簧转场：内容按 [enterSpring]、[exitSpring] 移动，遮罩用 Default Effects。
mixin _SpringModalRoute<T> on PopupRoute<T> {
  bool get reduceMotion;
  SpringDescription get enterSpring;
  SpringDescription get exitSpring;

  late final AnimationController _scrim;

  @override
  AnimationController createAnimationController() {
    _scrim = AnimationController(vsync: navigator!);
    return super.createAnimationController();
  }

  @override
  Simulation? createSimulation({required bool forward}) => reduceMotion
      ? null
      : SpringSimulation(
          forward ? enterSpring : exitSpring,
          controller!.value,
          forward ? 1 : 0,
          controller!.velocity,
          snapToEnd: true,
        );

  void _fadeScrim(double target) {
    if (reduceMotion) {
      _scrim.value = target;
    } else {
      _scrim.animateWith(
        SpringSimulation(
          Springs.expressiveDefaultEffects,
          _scrim.value,
          target,
          0,
          snapToEnd: true,
        ),
      );
    }
  }

  @override
  TickerFuture didPush() {
    _fadeScrim(1);
    return super.didPush();
  }

  @override
  bool didPop(T? result) {
    _fadeScrim(0);
    return super.didPop(result);
  }

  // 遮罩的透明度由 _scrim 决定，路由自身的动画不再影响颜色。
  @override
  Curve get barrierCurve => const Threshold(0);

  @override
  Widget buildModalBarrier() =>
      FadeTransition(opacity: _scrim, child: super.buildModalBarrier());

  @override
  void dispose() {
    _scrim.dispose();
    super.dispose();
  }
}

Future<T?> _showMaterialSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required bool isScrollControlled,
  BoxConstraints? constraints,
  // 为 false 时点遮罩、下滑与读屏点拖动条都不关闭，只能用面板里的按钮或系统返回。
  bool dismissible = true,
}) {
  // 面板盖住底部导航栏与导航轨（画板 A2-9、A2-11）。
  final navigator = Navigator.of(context, rootNavigator: true);
  final labels = MaterialLocalizations.of(context);
  return navigator.push(
    _MaterialSheetRoute<T>(
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SheetHandle(dismissible: dismissible),
          Flexible(child: builder(context)),
        ],
      ),
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      isScrollControlled: isScrollControlled,
      constraints: constraints,
      barrierLabel: labels.scrimLabel,
      barrierOnTapHint: labels.scrimOnTapHint(labels.bottomSheetLabel),
      modalBarrierColor: Theme.of(context).bottomSheetTheme.modalBarrierColor,
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      dismissible: dismissible,
    ),
  );
}

/// 拖动条：32×4，上 22 下 18（画板 A2-9），读屏时可点它关闭面板。
class _SheetHandle extends StatelessWidget {
  const _SheetHandle({required this.dismissible});

  final bool dismissible;

  @override
  Widget build(BuildContext context) {
    final handle = Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 18),
      child: Container(
        width: 32,
        height: 4,
        decoration: BoxDecoration(
          color: Theme.of(context).bottomSheetTheme.dragHandleColor,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
    if (!dismissible) return handle;
    // 占位高 44，读屏的点击区向下多出 4，凑满 48。
    const target = kMinInteractiveDimension;
    return SizedBox(
      width: target,
      height: 44,
      child: OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: target,
        maxHeight: target,
        child: Semantics(
          label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
          container: true,
          button: true,
          onTap: () => Navigator.of(context).maybePop(),
          child: Align(alignment: Alignment.topCenter, child: handle),
        ),
      ),
    );
  }
}

/// 底部面板里的一步流程（画板 A2-13）：标题、说明、可滚动的内容与右下方的按钮。
class _MaterialSheetDialog<T> extends StatelessWidget {
  const _MaterialSheetDialog({
    required this.title,
    required this.subtitle,
    required this.content,
    required this.actions,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget content;
  final List<AppDialogAction<T>> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      // 键盘弹出时整个面板上移。
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Semantics(
                header: true,
                child: DefaultTextStyle(
                  style: text.headlineSmall!.copyWith(color: scheme.onSurface),
                  child: title,
                ),
              ),
            ),
            if (subtitle case final subtitle?)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                child: DefaultTextStyle(
                  style: text.bodyMedium!.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  child: subtitle,
                ),
              ),
            const SizedBox(height: 16),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: content,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  for (final action in actions)
                    AppButton(
                      variant: action.isDefault
                          ? AppButtonVariant.primary
                          : AppButtonVariant.text,
                      onPressed: action._activate(context),
                      child: Text(action.label),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 操作面板的内容：可选的头部（封面或图标、标题、副文字）与操作行。
class _MaterialActionSheet<T> extends StatelessWidget {
  const _MaterialActionSheet({
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.actions,
  });

  final Widget? title;
  final Widget? subtitle;
  final Widget? leading;
  final List<AppDialogAction<T>> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title case final title?) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                child: Row(
                  spacing: 16,
                  children: [
                    ?leading,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          DefaultTextStyle(
                            style: text.bodyLarge!.copyWith(
                              color: scheme.onSurface,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            child: title,
                          ),
                          if (subtitle case final subtitle?)
                            DefaultTextStyle(
                              style: AppTypography.of(context).supporting,
                              child: subtitle,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              const SizedBox(height: 8),
            ],
            for (final action in actions) _SheetActionRow(action: action),
          ],
        ),
      ),
    );
  }
}

class _SheetActionRow<T> extends StatelessWidget {
  const _SheetActionRow({required this.action});

  final AppDialogAction<T> action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activate = action._activate(context);
    Color tone(Color color) => activate == null
        ? scheme.onSurface.withValues(alpha: 0.38)
        : action.isDestructive
        ? scheme.error
        : color;
    return _TapSurface(
      color: Colors.transparent,
      foreground: tone(scheme.onSurface),
      shape: const RoundedRectangleBorder(),
      onTap: activate,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Row(
            spacing: 16,
            children: [
              if (action.icon case final icon?)
                Icon(icon, size: 24, color: tone(scheme.onSurfaceVariant)),
              Expanded(
                child: Text(
                  action.label,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(color: tone(scheme.onSurface)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 可选的圆形色块（画板 A1-24 的纸张背景）：48、圆角 24；选中时圆角变为 16，
/// 外侧加 3 的 `primary` 外框。只用于安卓页面。
class AppColorSwatch extends StatelessWidget {
  const AppColorSwatch({
    super.key,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        button: true,
        checked: selected,
        inMutuallyExclusiveGroup: true,
        child: _SpringTo(
          target: selected ? 1 : 0,
          spring: Springs.expressiveFastSpatial,
          builder: (context, t) => DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24 - 8 * t),
              boxShadow: [
                if (t > 0)
                  BoxShadow(color: scheme.primary, spreadRadius: 3 * t),
              ],
            ),
            child: _TapSurface(
              color: color,
              foreground:
                  ThemeData.estimateBrightnessForColor(color) == Brightness.dark
                  ? Colors.white
                  : Colors.black,
              shape: _rounded(24 - 8 * t),
              onTap: () {
                if (!selected) _selectionFeedback(context);
                onTap();
              },
              child: SizedBox.square(
                dimension: 48,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24 - 8 * t),
                      side: BorderSide(
                        color: scheme.outlineVariant.withValues(
                          alpha: 1 - t.clamp(0.0, 1.0),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 等宽网格里的剧集（画板 A1-21）：外观高 44、圆角 12，占位高 48（触控区）。
/// 只用于安卓页面。
class AppEpisodeCell extends StatelessWidget {
  const AppEpisodeCell({
    super.key,
    required this.title,
    this.semanticLabel,
    this.muted = false,
    this.selected = false,
    required this.onTap,
  });

  final String title;
  final String? semanticLabel;

  /// 看过的集。
  final bool muted;
  final bool selected;
  final VoidCallback? onTap;

  static const _padding = 8.0;

  static double _heightOf(BuildContext context) =>
      math.max(44, MediaQuery.textScalerOf(context).scale(14) * 1.43 + 4);

  /// 占位高度，固定网格行高时用；行间距取 4，外观的间距即为 8。
  static double extentOf(BuildContext context) => _heightOf(context) + 4;

  /// [width] 里放得下的列数：每列至少 [min]，并放得下最长的标题；最少 2 列。
  static int columnsFor(
    BuildContext context,
    double width,
    Iterable<String> titles, {
    double min = 72,
    TextStyle? style,
  }) {
    final longest = titles.fold('', (a, b) => b.length > a.length ? b : a);
    final painter = TextPainter(
      text: TextSpan(
        text: longest,
        style: style ?? Theme.of(context).textTheme.labelLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final column = math.max(min, painter.width + 2 * _padding);
    painter.dispose();
    return math.max(2, ((width + 8) / (column + 8)).floor());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = selected
        ? scheme.onPrimary
        : muted
        ? scheme.onSurfaceVariant
        : scheme.onSurface;
    return Semantics(
      selected: selected,
      child: _MinTapTarget(
        child: _TapSurface(
          color: selected ? scheme.primary : scheme.surfaceContainerHigh,
          foreground: foreground,
          shape: _rounded(12),
          onTap: onTap,
          child: Container(
            height: _heightOf(context),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: _padding),
            child: Text(
              title,
              semanticsLabel: semanticLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge!.copyWith(color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}

/// 视频浮层等的显示与隐藏：Default Effects 淡入淡出；隐藏时不接收触摸，读屏也读不到。
class AppFade extends StatelessWidget {
  const AppFade({
    super.key,
    required this.visible,
    this.removeHidden = false,
    required this.child,
  });

  final bool visible;

  /// 完全淡出后从树上移除，不再占用布局与重建。
  final bool removeHidden;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !visible,
    child: ExcludeFocus(
      excluding: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: _SpringTo(
          target: visible ? 1 : 0,
          spring: Springs.expressiveDefaultEffects,
          builder: (context, value) => removeHidden && !visible && value <= 0
              ? const SizedBox.shrink()
              : Opacity(opacity: value.clamp(0.0, 1.0), child: child),
        ),
      ),
    ),
  );
}
