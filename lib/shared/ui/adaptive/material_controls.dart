part of 'adaptive.dart';

// 安卓（Material 3 Expressive）控件的公共部分，规格见 docs/design/android.md §4、§7。

/// 用弹簧跟随 [target]：目标改变时从当前值与当前速度继续，不重新开始。
/// 系统开启「移除动画」时直接切换。
class _SpringTo extends StatefulWidget {
  const _SpringTo({
    required this.target,
    required this.spring,
    required this.builder,
  });

  final double target;
  final SpringDescription spring;
  final Widget Function(BuildContext context, double value) builder;

  @override
  State<_SpringTo> createState() => _SpringToState();
}

class _SpringToState extends State<_SpringTo>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController.unbounded(
    vsync: this,
    value: widget.target,
  );

  @override
  void didUpdateWidget(_SpringTo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target != widget.target) {
      _springTo(context, _controller, widget.target, widget.spring);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) => widget.builder(context, _controller.value),
  );
}

void _springTo(
  BuildContext context,
  AnimationController controller,
  double target,
  SpringDescription spring,
) {
  if (MediaQuery.disableAnimationsOf(context)) {
    controller.value = target;
    return;
  }
  controller.animateWith(
    SpringSimulation(
      spring,
      controller.value,
      target,
      controller.velocity,
      snapToEnd: true,
    ),
  );
}

/// 记录当前是否用键盘操作：焦点环只在键盘操作时显示。
mixin _KeyboardHighlight<T extends StatefulWidget> on State<T> {
  bool _keyboard = false;

  @override
  void initState() {
    super.initState();
    final manager = FocusManager.instance;
    _keyboard = manager.highlightMode == FocusHighlightMode.traditional;
    manager.addHighlightModeListener(_highlightModeChanged);
  }

  void _highlightModeChanged(FocusHighlightMode mode) =>
      setState(() => _keyboard = mode == FocusHighlightMode.traditional);

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_highlightModeChanged);
    super.dispose();
  }
}

/// 焦点环：`secondary`、粗 2，画在控件边缘以内（Compose `Ripple.kt` 的 InsetRing）。
BorderSide _focusRing(BuildContext context) =>
    BorderSide(color: Theme.of(context).colorScheme.secondary, width: 2);

/// 按下时圆角变化的按钮外形（Default Effects 弹簧）与键盘焦点环。
///
/// [builder] 得到的样式要合并到按钮上，状态控制器要传给按钮。
/// 按钮的组件类型会变时用 key 区分，避免新按钮沿用旧按钮的焦点与悬停状态。
class _ButtonMotion extends StatefulWidget {
  const _ButtonMotion({
    super.key,
    required this.rest,
    required this.pressed,
    required this.builder,
  });

  final OutlinedBorder rest;
  final OutlinedBorder pressed;
  final Widget Function(WidgetStatesController states, ButtonStyle style)
  builder;

  @override
  State<_ButtonMotion> createState() => _ButtonMotionState();
}

class _ButtonMotionState extends State<_ButtonMotion> with _KeyboardHighlight {
  final _states = WidgetStatesController();
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _states.addListener(_statesChanged);
  }

  void _statesChanged() {
    if (_states.value.contains(WidgetState.pressed) == _pressed) return;
    // 按钮在按住时被禁用，会在构建阶段清除按下状态。
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncPressed());
    } else {
      _syncPressed();
    }
  }

  void _syncPressed() {
    if (!mounted) return;
    final pressed = _states.value.contains(WidgetState.pressed);
    if (pressed != _pressed) setState(() => _pressed = pressed);
  }

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ring = _focusRing(context);
    return _SpringTo(
      target: _pressed ? 1 : 0,
      spring: Springs.expressiveDefaultEffects,
      builder: (_, t) => widget.builder(
        _states,
        ButtonStyle(
          // 圆角由弹簧驱动，按钮自己不再做动画。
          animationDuration: Duration.zero,
          shape: WidgetStatePropertyAll(
            ShapeBorder.lerp(widget.rest, widget.pressed, t.clamp(0.0, 1.0))!
                as OutlinedBorder,
          ),
          side: WidgetStateProperty.resolveWith(
            (states) =>
                _keyboard && states.contains(WidgetState.focused) ? ring : null,
          ),
        ),
      ),
    );
  }
}

OutlinedBorder _rounded(double radius) =>
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));

/// 可点击的容器：底色、状态层、水波纹与焦点环都按 [shape] 裁切。
class _TapSurface extends StatefulWidget {
  const _TapSurface({
    super.key,
    required this.color,
    required this.foreground,
    required this.shape,
    required this.onTap,
    required this.child,
    this.onLongPress,
  });

  final Color color;

  /// 状态层与水波纹的颜色。
  final Color foreground;
  final OutlinedBorder shape;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  State<_TapSurface> createState() => _TapSurfaceState();
}

class _TapSurfaceState extends State<_TapSurface> with _KeyboardHighlight {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Material(
    color: widget.color,
    shape: widget.shape,
    animationDuration: Duration.zero,
    child: InkWell(
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onFocusChange: (value) => setState(() => _focused = value),
      customBorder: widget.shape,
      overlayColor: _stateLayer(widget.foreground),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(
          shape: widget.shape.copyWith(
            side: _focused && _keyboard ? _focusRing(context) : BorderSide.none,
          ),
        ),
        child: widget.child,
      ),
    ),
  );
}

/// 状态层不透明度：按下与聚焦 0.10，悬停 0.08（Compose `StateLayerTokens`）。
WidgetStateProperty<Color?> _stateLayer(Color color) =>
    WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed)) {
        return color.withValues(alpha: 0.1);
      }
      if (states.contains(WidgetState.hovered)) {
        return color.withValues(alpha: 0.08);
      }
      if (states.contains(WidgetState.focused)) {
        return color.withValues(alpha: 0.1);
      }
      return null;
    });

/// 把触控区扩到至少 48 高、48 宽，子组件居中且外观尺寸不变。
///
/// 占位也随之变大：高 32 的芯片上下各多 8，外层间距要相应减少。
class _MinTapTarget extends SingleChildRenderObjectWidget {
  const _MinTapTarget({this.intrinsicWidth, required super.child});

  /// 子组件用了 [LayoutBuilder]、无法询问固有尺寸时（例如放在对话框里）代它回答的宽度。
  final double? intrinsicWidth;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMinTapTarget(intrinsicWidth);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMinTapTarget renderObject,
  ) => renderObject.intrinsicWidth = intrinsicWidth;
}

class _RenderMinTapTarget extends RenderShiftedBox {
  _RenderMinTapTarget(this._intrinsicWidth) : super(null);

  static const _min = kMinInteractiveDimension;

  double? _intrinsicWidth;
  set intrinsicWidth(double? value) {
    if (value == _intrinsicWidth) return;
    _intrinsicWidth = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      math.max(_min, _intrinsicWidth ?? super.computeMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      math.max(_min, _intrinsicWidth ?? super.computeMaxIntrinsicWidth(height));

  @override
  double computeMinIntrinsicHeight(double width) => _intrinsicWidth != null
      ? _min
      : math.max(_min, super.computeMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) => _intrinsicWidth != null
      ? _min
      : math.max(_min, super.computeMaxIntrinsicHeight(width));

  Size _sizeFor(BoxConstraints constraints, Size child) =>
      constraints.constrain(
        Size(math.max(_min, child.width), math.max(_min, child.height)),
      );

  // 宽度约束照传（等宽的按钮组要撑满），高度放松后居中。
  BoxConstraints _childConstraints(BoxConstraints constraints) =>
      constraints.copyWith(minHeight: 0);

  @override
  Size computeDryLayout(BoxConstraints constraints) => _sizeFor(
    constraints,
    child?.getDryLayout(_childConstraints(constraints)) ?? Size.zero,
  );

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.constrain(Size.zero);
      return;
    }
    child.layout(_childConstraints(constraints), parentUsesSize: true);
    size = _sizeFor(constraints, child.size);
    (child.parentData! as BoxParentData).offset = Alignment.center.alongOffset(
      size - child.size as Offset,
    );
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (super.hitTest(result, position: position)) return true;
    final child = this.child;
    if (child == null || !size.contains(position)) return false;
    // 落在外观之外、触控区之内的点击，视为点在子组件里最近的位置。
    final offset = (child.parentData! as BoxParentData).offset;
    final nearest = Offset(
      (position.dx - offset.dx).clamp(1, child.size.width - 1),
      (position.dy - offset.dy).clamp(1, child.size.height - 1),
    );
    return result.addWithRawTransform(
      transform: MatrixUtils.forceToPoint(nearest),
      position: nearest,
      hitTest: (result, position) => child.hitTest(result, position: nearest),
    );
  }
}

/// 正文里的文字链接：14 Medium、primary。上下的行距很小，占位不变，
/// 触控区与读屏区域向外扩到 48（相邻的文字应包 [IgnorePointer]）。只用于安卓页面。
class AppTextLink extends StatefulWidget {
  const AppTextLink(
    this.label, {
    super.key,
    this.semanticLabel,
    required this.onTap,
  });

  /// iOS 上文字上下多出的触控区，布局时要从相邻间距里扣掉。
  static const linkInset = 4.0;

  final String label;
  final String? semanticLabel;
  final VoidCallback onTap;

  @override
  State<AppTextLink> createState() => _AppTextLinkState();
}

class _AppTextLinkState extends State<AppTextLink> with _KeyboardHighlight {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!_material(context)) {
      // iOS：样式沿用所在的文字；上下各留 4，触控区高 28（HIG 的最小值）。
      return Semantics(
        link: true,
        child: c.CupertinoButton(
          padding: const EdgeInsets.symmetric(vertical: AppTextLink.linkInset),
          minimumSize: Size.zero,
          pressedOpacity: 0.35,
          onPressed: widget.onTap,
          child: Text(
            widget.label,
            semanticsLabel: widget.semanticLabel,
            style: DefaultTextStyle.of(context).style,
          ),
        ),
      );
    }
    return _ExpandedTapArea(
      child: Semantics(
        link: true,
        child: InkWell(
          onTap: widget.onTap,
          onFocusChange: (value) => setState(() => _focused = value),
          borderRadius: BorderRadius.circular(4),
          overlayColor: _stateLayer(theme.colorScheme.primary),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: ShapeDecoration(
              shape: _rounded(4).copyWith(
                side: _focused && _keyboard
                    ? _focusRing(context)
                    : BorderSide.none,
              ),
            ),
            child: Text(
              widget.label,
              semanticsLabel: widget.semanticLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpandedTapArea extends SingleChildRenderObjectWidget {
  const _ExpandedTapArea({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderExpandedTapArea();
}

class _RenderExpandedTapArea extends RenderProxyBox {
  Rect get _area => Rect.fromCenter(
    center: size.center(Offset.zero),
    width: math.max(kMinInteractiveDimension, size.width),
    height: math.max(kMinInteractiveDimension, size.height),
  );

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (super.hitTest(result, position: position)) return true;
    final child = this.child;
    if (child == null || !_area.contains(position)) return false;
    final center = size.center(Offset.zero);
    return result.addWithRawTransform(
      transform: MatrixUtils.forceToPoint(center),
      position: center,
      hitTest: (result, position) => child.hitTest(result, position: center),
    );
  }

  @override
  Rect get semanticBounds => _area;

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config.isSemanticBoundary = true;
    config.isMergingSemanticsOfDescendants = true;
  }
}

/// 连接式按钮组（android.md §4.3）：第三方包的 [m3e.M3EButtonGroup]，外观高 40，占位高 48。
/// 这里补上单选组语义、触控区、大字号时的缩小适配和「移除动画」。
class _ConnectedButtonGroup<T extends Object> extends StatelessWidget {
  const _ConnectedButtonGroup({
    required this.segments,
    required this.selected,
    required this.onChanged,
    required this.expand,
  });

  final List<AppSegment<T>> segments;
  final T selected;
  final ValueChanged<T>? onChanged;
  final bool expand;

  @override
  Widget build(BuildContext context) => _MinTapTarget(
    intrinsicWidth: kMinInteractiveDimension * segments.length,
    // 包在组内拦掉了方向键，焦点会出不来；这里改回默认的移动方式。
    child: Actions(
      actions: {
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (intent) => ReadingOrderTraversalPolicy().inDirection(
            primaryFocus!,
            intent.direction,
          ),
        ),
      },
      // 包在宽度有限时总是撑满，不撑满时让它按内容取宽。
      child: expand
          ? LayoutBuilder(
              builder: (context, box) => _group(
                context,
                (box.maxWidth - 2 * (segments.length - 1)) / segments.length,
              ),
            )
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: _group(context, double.infinity),
            ),
    ),
  );

  /// [maxWidth] 为每项的宽度上限，文字放不下时缩小。
  Widget _group(BuildContext context, double maxWidth) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme.labelLarge!;
    final still = MediaQuery.disableAnimationsOf(context);
    return m3e.M3ETheme(
      data: m3e.M3EThemeData.fromMaterial(theme).copyWith(
        // 负的间距让焦点环画在边缘以内。
        focusRingTheme: m3e.M3EFocusRingTheme(color: scheme.secondary, gap: -2),
      ),
      child: m3e.M3EButtonGroup(
        type: m3e.M3EButtonGroupType.connected,
        selectedIndex: segments.indexWhere((s) => s.value == selected),
        selectionRequired: true,
        onSelectedIndexChanged: (index) {
          _selectionFeedback(context);
          onChanged?.call(segments[index!].value);
        },
        decoration: m3e.M3EButtonDecoration.styleFrom(
          backgroundColor: scheme.surfaceContainerHigh,
          foregroundColor: scheme.onSurface,
          selectedBackgroundColor: scheme.primary,
          selectedForegroundColor: scheme.onPrimary,
          disabledBackgroundColor: scheme.onSurface.withValues(alpha: 0.1),
          disabledForegroundColor: scheme.onSurface.withValues(alpha: 0.38),
          animationDuration: still ? Duration.zero : null,
          motion: still
              ? const m3e.M3EButtonMotion(stiffness: 1e7, damping: 1)
              : const m3e.M3EButtonMotion(stiffness: 800, damping: 0.6),
        ),
        actions: [
          for (final segment in segments)
            m3e.M3EButtonGroupAction(
              enabled: onChanged != null,
              // 放在 label 里时包会在屏外多摆一份来量宽度。
              // 包不采用传入的字号（固定 12）与内边距，在这里给。
              // 包只在外层标「已选中」；标在文字上才会并入按钮，一次读完整。
              icon: Semantics(
                checked: segment.value == selected,
                inMutuallyExclusiveGroup: true,
                child: Container(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  padding: EdgeInsets.symmetric(horizontal: expand ? 8 : 16),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                        fontSize: text.fontSize,
                        height: text.height,
                        letterSpacing: text.letterSpacing,
                      ),
                      child: segment.label,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 筛选芯片（android.md §4.3）：外观高 32，占位高 48（触控区）。
///
/// 只执行操作的芯片不传 [selected]，外观与未选中的相同。
class _MaterialChip extends StatelessWidget {
  const _MaterialChip({
    required this.label,
    this.selected = false,
    required this.onTap,
    this.mutuallyExclusive = false,
    this.showCheckmark = true,
    this.dropdown = false,
    this.avatar,
  });

  final Widget label;
  final bool selected;
  final VoidCallback? onTap;
  final bool mutuallyExclusive;
  final bool showCheckmark;
  final bool dropdown;
  final Widget? avatar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = onTap != null;
    final check = selected && showCheckmark;
    final foreground = !enabled
        ? scheme.onSurface.withValues(alpha: 0.38)
        : selected
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    final leading = check
        ? const Icon(Icons.check_rounded)
        : avatar == null
        ? null
        : AppIcons.widget(context, avatar!);
    // 合并在触控区之外，读屏的焦点框也是 48 高。
    return MergeSemantics(
      child: _MinTapTarget(
        child: Semantics(
          button: true,
          enabled: enabled,
          selected: selected,
          inMutuallyExclusiveGroup: mutuallyExclusive ? true : null,
          child: _TapSurface(
            color: !selected
                ? Colors.transparent
                : enabled
                ? scheme.secondaryContainer
                : scheme.onSurface.withValues(alpha: 0.12),
            foreground: foreground,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: selected
                  ? BorderSide.none
                  : BorderSide(
                      color: enabled
                          ? scheme.outlineVariant
                          : scheme.onSurface.withValues(alpha: 0.12),
                    ),
            ),
            onTap: onTap,
            child: IconTheme.merge(
              data: IconThemeData(size: 18, color: foreground),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 32),
                child: _SpringTo(
                  target: leading == null ? 0 : 1,
                  spring: Springs.expressiveDefaultEffects,
                  builder: (context, value) {
                    final t = value.clamp(0.0, 1.0);
                    return Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        14 - 6 * t,
                        4,
                        dropdown ? 8 : 14,
                        4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (t > 0)
                            ClipRect(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                widthFactor: t,
                                // 不限定时会撑满父级的高度。
                                heightFactor: 1,
                                child: Opacity(
                                  opacity: t,
                                  child: Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      end: 6,
                                    ),
                                    // 收起过程中保留对勾，直到宽度归零。
                                    child:
                                        leading ??
                                        const Icon(Icons.check_rounded),
                                  ),
                                ),
                              ),
                            ),
                          Flexible(
                            child: DefaultTextStyle(
                              style: theme.textTheme.labelLarge!.copyWith(
                                color: foreground,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              child: label,
                            ),
                          ),
                          if (dropdown) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.keyboard_arrow_down_rounded),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 开关（android.md §4.3）：官方 [Switch]，颜色在主题里设置。
/// 这里补上触感、焦点环，以及打开且禁用时的整体减淡。
class _MaterialSwitch extends StatefulWidget {
  const _MaterialSwitch({
    required this.value,
    required this.onChanged,
    this.focusable = true,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  /// 整行可点的开关行由行本身取得焦点并读作开关。
  final bool focusable;

  @override
  State<_MaterialSwitch> createState() => _MaterialSwitchState();
}

class _MaterialSwitchState extends State<_MaterialSwitch>
    with _KeyboardHighlight {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final onChanged = widget.onChanged;
    final toggle = Opacity(
      opacity: onChanged == null && widget.value ? 0.38 : 1,
      child: Switch(
        value: widget.value,
        onChanged: onChanged == null
            ? null
            : (value) {
                _selectionFeedback(context);
                onChanged(value);
              },
        onFocusChange: (value) => setState(() => _focused = value),
        // 默认左右各留 4，画板的宽度就是轨道的 52。
        padding: EdgeInsets.zero,
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),
    );
    if (!widget.focusable) {
      return ExcludeFocus(child: ExcludeSemantics(child: toggle));
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        toggle,
        if (_focused && _keyboard)
          Positioned.fill(
            left: -4,
            top: 4,
            right: -4,
            bottom: 4,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: StadiumBorder(side: _focusRing(context)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 列表行在键盘聚焦时画焦点环。
class _FocusRingTile extends StatefulWidget {
  const _FocusRingTile({this.shape, required this.builder});

  final ShapeBorder? shape;
  final Widget Function(ShapeBorder? shape, ValueChanged<bool> onFocusChange)
  builder;

  @override
  State<_FocusRingTile> createState() => _FocusRingTileState();
}

class _FocusRingTileState extends State<_FocusRingTile>
    with _KeyboardHighlight {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: ShapeDecoration(
      shape:
          switch (widget.shape) {
            final OutlinedBorder shape => shape,
            _ => const RoundedRectangleBorder(),
          }.copyWith(
            side: _focused && _keyboard ? _focusRing(context) : BorderSide.none,
          ),
    ),
    child: widget.builder(
      widget.shape,
      (value) => setState(() => _focused = value),
    ),
  );
}

/// 滑块外框：触控区至少高 48；主题去掉了手柄光晕，键盘聚焦时改画焦点环。
class _MaterialSliderFrame extends StatelessWidget {
  const _MaterialSliderFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AppFocusRing(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    // Slider 不理会最小高度约束，只能给定高。
    child: SizedBox(height: kMinInteractiveDimension, child: child),
  );
}

/// 安卓：[child] 里有控件得到键盘焦点时，沿 [shape] 画焦点环。其他平台原样返回 [child]。
class AppFocusRing extends StatelessWidget {
  const AppFocusRing({
    super.key,
    this.shape = const RoundedRectangleBorder(),
    required this.child,
  });

  final OutlinedBorder shape;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _material(context) ? _FocusRing(shape: shape, child: child) : child;
}

class _FocusRing extends StatefulWidget {
  const _FocusRing({required this.shape, required this.child});

  final OutlinedBorder shape;
  final Widget child;

  @override
  State<_FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<_FocusRing> with _KeyboardHighlight {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onFocusChange: (value) => setState(() => _focused = value),
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: ShapeDecoration(
        shape: widget.shape.copyWith(
          side: _focused && _keyboard ? _focusRing(context) : BorderSide.none,
        ),
      ),
      child: widget.child,
    ),
  );
}

/// 扩展 FAB（android.md §4.1），样式在主题里统一。只用于安卓页面。
class AppExtendedFab extends StatelessWidget {
  const AppExtendedFab({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FloatingActionButton.extended(
    heroTag: null,
    onPressed: onPressed,
    icon: Icon(AppIcons.of(context, icon)),
    label: Text(label),
  );
}

/// 视频画面中央的播放 / 暂停（android.md §5.9）：黑底 0.45，
/// 边长 64 时圆角 20，72 时 24。
class AppVideoPlayButton extends StatelessWidget {
  const AppVideoPlayButton({
    super.key,
    required this.label,
    required this.size,
    required this.onPressed,
    required this.child,
  });

  final String label;
  final double size;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Semantics(
      label: label,
      button: true,
      child: _TapSurface(
        color: Colors.black.withValues(alpha: 0.45),
        foreground: Colors.white,
        shape: _rounded(size == 64 ? 20 : 24),
        onTap: onPressed,
        child: SizedBox.square(
          dimension: size,
          child: Center(child: child),
        ),
      ),
    ),
  );
}
