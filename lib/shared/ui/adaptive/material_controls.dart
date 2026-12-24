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
    this.onPressedChanged,
  });

  final Color color;

  /// 状态层与水波纹的颜色。
  final Color foreground;
  final OutlinedBorder shape;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onPressedChanged;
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
      onHighlightChanged: widget.onPressedChanged,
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
  const _MinTapTarget({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMinTapTarget();
}

class _RenderMinTapTarget extends RenderShiftedBox {
  _RenderMinTapTarget() : super(null);

  static const _min = kMinInteractiveDimension;

  @override
  double computeMinIntrinsicWidth(double height) =>
      math.max(_min, super.computeMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      math.max(_min, super.computeMaxIntrinsicWidth(height));

  @override
  double computeMinIntrinsicHeight(double width) =>
      math.max(_min, super.computeMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      math.max(_min, super.computeMaxIntrinsicHeight(width));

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
    // 落在外观之外、触控区之内的点击，视为点在子组件中心。
    final center = child.size.center(Offset.zero);
    return result.addWithRawTransform(
      transform: MatrixUtils.forceToPoint(center),
      position: center,
      hitTest: (result, position) => child.hitTest(result, position: center),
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

/// 连接式按钮组的一项：外侧圆角始终为全圆角，内侧圆角为 [inner]。
class _ConnectedBorder extends OutlinedBorder {
  const _ConnectedBorder({
    required this.first,
    required this.last,
    required this.inner,
    required this.full,
    super.side,
  });

  final bool first;
  final bool last;

  /// 内侧圆角，等于 [full] 时为全圆角。
  final double inner;

  /// 标称高度对应的全圆角。文字放大使控件变高时，全圆角随实际高度变化。
  final double full;

  RRect _rrect(Rect rect, TextDirection? direction) {
    final half = rect.shortestSide / 2;
    final value = inner <= 8
        ? inner
        : 8 + (inner - 8) / (full - 8) * (half - 8);
    final corner = Radius.circular(value.clamp(0.0, half));
    final outer = Radius.circular(half);
    final ltr = direction != TextDirection.rtl;
    final left = (ltr ? first : last) ? outer : corner;
    final right = (ltr ? last : first) ? outer : corner;
    return RRect.fromRectAndCorners(
      rect,
      topLeft: left,
      bottomLeft: left,
      topRight: right,
      bottomRight: right,
    );
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  _ConnectedBorder copyWith({BorderSide? side}) => _ConnectedBorder(
    first: first,
    last: last,
    inner: inner,
    full: full,
    side: side ?? this.side,
  );

  @override
  ShapeBorder scale(double t) => _ConnectedBorder(
    first: first,
    last: last,
    inner: inner * t,
    full: full * t,
    side: side.scale(t),
  );

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_rrect(rect, textDirection).deflate(side.strokeInset));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_rrect(rect, textDirection));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.drawRRect(
      _rrect(rect, textDirection).deflate(side.width / 2),
      side.toPaint(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _ConnectedBorder &&
      other.first == first &&
      other.last == last &&
      other.inner == inner &&
      other.full == full &&
      other.side == side;

  @override
  int get hashCode => Object.hash(first, last, inner, full, side);
}

/// 连接式按钮组（android.md §4.3）：单选，选中项变为全圆角并填充 `primary`。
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
  Widget build(BuildContext context) => Row(
    mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
    spacing: 2,
    children: [
      for (final (index, segment) in segments.indexed)
        Flexible(
          fit: expand ? FlexFit.tight : FlexFit.loose,
          child: _ConnectedButton(
            first: index == 0,
            last: index == segments.length - 1,
            selected: segment.value == selected,
            onTap: onChanged == null
                ? null
                : () {
                    if (segment.value == selected) return;
                    _selectionFeedback(context);
                    onChanged!(segment.value);
                  },
            label: segment.label,
          ),
        ),
    ],
  );
}

class _ConnectedButton extends StatefulWidget {
  const _ConnectedButton({
    required this.first,
    required this.last,
    required this.selected,
    required this.onTap,
    required this.label,
  });

  final bool first;
  final bool last;
  final bool selected;
  final VoidCallback? onTap;
  final Widget label;

  @override
  State<_ConnectedButton> createState() => _ConnectedButtonState();
}

class _ConnectedButtonState extends State<_ConnectedButton> {
  static const _minHeight = 40.0;
  static const _verticalPadding = 6.0;

  bool _pressed = false;

  @override
  void didUpdateWidget(_ConnectedButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 按住时被禁用，InkWell 会在构建阶段回调松开，那时不能再 setState。
    if (widget.onTap == null) _pressed = false;
  }

  void _press(bool value) {
    if (value != _pressed) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = widget.onTap != null;
    final selected = widget.selected;
    // 全圆角为半高；文字放大后按钮变高，圆角随之变大。
    final label = theme.textTheme.labelLarge!;
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(label.fontSize!) * label.height!;
    final full = math.max(_minHeight, lineHeight + 2 * _verticalPadding) / 2;
    final disabledText = scheme.onSurface.withValues(alpha: 0.38);
    return _MinTapTarget(
      child: MergeSemantics(
        child: Semantics(
          button: true,
          enabled: enabled,
          checked: selected,
          inMutuallyExclusiveGroup: true,
          child: _SpringTo(
            // 按下时内角 4，优先于选中（Compose `ToggleButton.kt`）。
            target: _pressed
                ? 4
                : selected
                ? full
                : 8,
            spring: Springs.expressiveFastSpatial,
            builder: (context, inner) => _SpringTo(
              target: selected ? 1 : 0,
              spring: Springs.expressiveDefaultEffects,
              builder: (context, t) {
                Color mix(Color a, Color b) =>
                    Color.lerp(a, b, t.clamp(0.0, 1.0))!;
                final foreground = enabled
                    ? mix(scheme.onSurface, scheme.onPrimary)
                    : disabledText;
                return _TapSurface(
                  color: enabled
                      ? mix(scheme.surfaceContainerHigh, scheme.primary)
                      : scheme.onSurface.withValues(alpha: 0.1),
                  foreground: foreground,
                  shape: _ConnectedBorder(
                    first: widget.first,
                    last: widget.last,
                    inner: inner,
                    full: full,
                  ),
                  onTap: widget.onTap,
                  onPressedChanged: _press,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: _minHeight),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: _verticalPadding,
                      ),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: DefaultTextStyle(
                          style: label.copyWith(color: foreground),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          child: widget.label,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 筛选芯片（android.md §4.3）：官方 [FilterChip]，外观高 32，占位高 48（触控区）。
/// 这里补上单选组语义、焦点环、状态层和画板的内边距。
class _MaterialChip extends StatefulWidget {
  const _MaterialChip({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.mutuallyExclusive,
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
  State<_MaterialChip> createState() => _MaterialChipState();
}

class _MaterialChipState extends State<_MaterialChip> with _KeyboardHighlight {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = widget.onTap != null;
    final selected = widget.selected;
    final check = selected && widget.showCheckmark;
    final avatar = widget.avatar;
    final leading = check || avatar != null;
    // 禁用时官方控件会把文字与图标减淡到 0.38，这里给原色。
    final foreground = !enabled
        ? scheme.onSurface
        : selected
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    final fill = !selected
        ? Colors.transparent
        : enabled
        ? scheme.secondaryContainer
        : scheme.onSurface.withValues(alpha: 0.12);
    final icons = IconThemeData(size: 18, color: foreground);
    final chip = TweenAnimationBuilder<double>(
      // 图标区宽 24、图标 18：文字左侧由 14 变为图标左 8、右 6，与图标区一起动。
      tween: Tween(end: leading ? 3 : 9),
      duration: Duration(milliseconds: leading ? 150 : 75),
      // 与官方对勾区展开、收起的曲线一致，宽度才不会来回变。
      curve: leading ? Curves.fastOutSlowIn : Curves.fastOutSlowIn.flipped,
      builder: (context, start, _) => FilterChip(
        selected: selected,
        onSelected: enabled ? (_) => widget.onTap!() : null,
        showCheckmark: widget.showCheckmark,
        checkmarkColor: foreground,
        avatar: check || avatar == null
            ? null
            : AppIcons.widget(context, avatar),
        iconTheme: icons,
        padding: EdgeInsetsDirectional.fromSTEB(
          5,
          4,
          widget.dropdown ? 8 : 14,
          4,
        ),
        labelPadding: EdgeInsetsDirectional.only(start: start),
        labelStyle: theme.textTheme.labelLarge!.copyWith(color: foreground),
        // 默认按下时抬高 1，规范与画板都没有这层阴影。
        pressElevation: 0,
        shape: const _ChipBorder(),
        backgroundColor: fill,
        selectedColor: fill,
        disabledColor: fill,
        side: WidgetStateBorderSide.resolveWith((states) {
          if (_keyboard && states.contains(WidgetState.focused)) {
            return _focusRing(context);
          }
          if (selected) return BorderSide.none;
          return BorderSide(
            color: enabled
                ? scheme.outlineVariant
                // 官方芯片把描边画两遍，两遍 0.062 叠加后是 0.12。
                : scheme.onSurface.withValues(alpha: 0.062),
          );
        }),
        visualDensity: VisualDensity.standard,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        label: IconTheme.merge(
          data: icons,
          child: DefaultTextStyle.merge(
            overflow: TextOverflow.ellipsis,
            child: !widget.dropdown
                ? widget.label
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Flexible(child: widget.label),
                      const Icon(Icons.keyboard_arrow_down_rounded),
                    ],
                  ),
          ),
        ),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: widget.mutuallyExclusive ? true : null,
        // 官方芯片没有状态层参数，从主题取；未选中时要透出下方的底色。
        child: Theme(
          data: theme.copyWith(
            canvasColor: Colors.transparent,
            hoverColor: foreground.withValues(alpha: 0.08),
            focusColor: foreground.withValues(alpha: 0.1),
            highlightColor: foreground.withValues(alpha: 0.1),
            splashColor: foreground.withValues(alpha: 0.1),
          ),
          child: chip,
        ),
      ),
    );
  }
}

/// 圆角 8、描边不占布局空间的外形：官方芯片会按描边宽度加大，
/// 使有描边、有焦点环时的尺寸与选中时不同。
class _ChipBorder extends RoundedRectangleBorder {
  const _ChipBorder({super.side})
    : super(borderRadius: const BorderRadius.all(Radius.circular(8)));

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  _ChipBorder copyWith({
    BorderSide? side,
    BorderRadiusGeometry? borderRadius,
  }) => _ChipBorder(side: side ?? this.side);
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
class _MaterialSliderFrame extends StatefulWidget {
  const _MaterialSliderFrame({required this.child});

  final Widget child;

  @override
  State<_MaterialSliderFrame> createState() => _MaterialSliderFrameState();
}

class _MaterialSliderFrameState extends State<_MaterialSliderFrame>
    with _KeyboardHighlight {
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: _focused && _keyboard ? _focusRing(context) : BorderSide.none,
        ),
      ),
      // Slider 不理会最小高度约束，只能给定高。
      child: SizedBox(height: kMinInteractiveDimension, child: widget.child),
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
