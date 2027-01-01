part of 'adaptive.dart';

class AppSegment<T extends Object> {
  const AppSegment({required this.value, required this.label});

  final T value;
  final Widget label;
}

class FluentSelectorBar<T extends Object> extends StatefulWidget {
  const FluentSelectorBar({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<AppSegment<T>> segments;
  final T selected;
  final ValueChanged<T>? onChanged;

  @override
  State<FluentSelectorBar<T>> createState() => _FluentSelectorBarState<T>();
}

class _FluentSelectorBarState<T extends Object>
    extends State<FluentSelectorBar<T>>
    with SingleTickerProviderStateMixin {
  final _items = <T, GlobalKey>{};
  final _scroll = ScrollController();
  late final _indicator = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 167),
    value: 1,
  );
  T? _revealed;
  bool _showFocus = false;

  @override
  void didUpdateWidget(FluentSelectorBar<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _indicator.value = 1;
      } else {
        _indicator.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _indicator.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _measure(Duration _) {
    if (!mounted) return;
    final item = _items[widget.selected]?.currentContext;
    final box = item?.findRenderObject() as RenderBox?;
    if (box == null) return;
    if (_revealed == widget.selected) return;
    _revealed = widget.selected;
    _scroll.position.ensureVisible(
      box,
      alignment: .5,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 167),
    );
  }

  void _move(int offset) {
    final items = widget.segments;
    if (items.isEmpty) return;
    final current = items.indexWhere((item) => item.value == widget.selected);
    widget.onChanged?.call(items[(current + offset) % items.length].value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    final colors = theme.resources;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final direction = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return CallbackShortcuts(
      bindings: {
        SingleActivator(LogicalKeyboardKey.arrowLeft): () => _move(-direction),
        SingleActivator(LogicalKeyboardKey.arrowRight): () => _move(direction),
      },
      child: FocusableActionDetector(
        enabled: widget.onChanged != null,
        onShowFocusHighlight: (show) => setState(() => _showFocus = show),
        child: ExcludeFocus(
          child: LayoutBuilder(
            builder: (context, _) {
              final segments = widget.segments;
              _items.removeWhere(
                (value, _) => !segments.any((item) => item.value == value),
              );
              WidgetsBinding.instance.addPostFrameCallback(_measure);
              return SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (index, segment) in segments.indexed)
                      Semantics(
                        key: _items.putIfAbsent(segment.value, GlobalKey.new),
                        selected: segment.value == widget.selected,
                        inMutuallyExclusiveGroup: true,
                        label: context.l10n.segmentPosition(
                          index + 1,
                          segments.length,
                        ),
                        child: Stack(
                          alignment: Alignment.bottomCenter,
                          children: [
                            f.HoverButton(
                              onPressed: widget.onChanged == null
                                  ? null
                                  : () => widget.onChanged!(segment.value),
                              builder: (context, states) {
                                final active = segment.value == widget.selected;
                                return f.FocusBorder(
                                  focused: active && _showFocus,
                                  renderOutside: false,
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                    ),
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      10,
                                      12,
                                      7,
                                    ),
                                    // 短条在文字下方自成一行，高 3。
                                    margin: const EdgeInsets.only(bottom: 3),
                                    // 选中与否字重、颜色都相同，没有底色，
                                    // 悬停和按下只改文字颜色。
                                    child: DefaultTextStyle.merge(
                                      style: theme.typography.body?.copyWith(
                                        color: states.isDisabled
                                            ? colors.textFillColorDisabled
                                            : states.isPressed
                                            ? colors.textFillColorTertiary
                                            : states.isHovered
                                            ? colors.textFillColorSecondary
                                            : colors.textFillColorPrimary,
                                      ),
                                      child: segment.label,
                                    ),
                                  ),
                                );
                              },
                            ),
                            if (segment.value == widget.selected)
                              Positioned(
                                bottom: 0,
                                child: IgnorePointer(
                                  child: AnimatedBuilder(
                                    animation: _indicator,
                                    builder: (context, child) {
                                      final progress = reduce
                                          ? 1.0
                                          : fluentControlEntranceCurve
                                                .transform(_indicator.value);
                                      return Opacity(
                                        opacity: progress,
                                        child: Transform.scale(
                                          scaleX: 1 + 3 * progress,
                                          scaleY: 1,
                                          child: child,
                                        ),
                                      );
                                    },
                                    child: SizedBox(
                                      width: 4,
                                      height: 3,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          borderRadius: const BorderRadius.all(
                                            Radius.elliptical(.5, 1),
                                          ),
                                          color: widget.onChanged == null
                                              ? colors.accentFillColorDisabled
                                              : theme.accentColor
                                                    .defaultBrushFor(
                                                      theme.brightness,
                                                    ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class AppSegmented<T extends Object> extends StatelessWidget {
  const AppSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.expand = false,
  });

  final List<AppSegment<T>> segments;
  final T selected;
  final ValueChanged<T>? onChanged;

  /// 安卓按钮组撑满可用宽度，各项等宽。其他平台忽略。
  final bool expand;

  @override
  Widget build(BuildContext context) {
    if (_fluent(context)) {
      return FluentSelectorBar<T>(
        segments: segments,
        selected: selected,
        onChanged: onChanged,
      );
    }
    if (_material(context)) {
      return _ConnectedButtonGroup<T>(
        segments: segments,
        selected: selected,
        onChanged: onChanged,
        expand: expand,
      );
    }
    assert(segments.length >= 2);
    if (AppNativeControls.of(context) &&
        segments.every(
          (s) => s.label is Text && (s.label as Text).data != null,
        )) {
      return _NativeSegmented<T>(
        segments: segments,
        selected: selected,
        onChanged: onChanged,
      );
    }
    return _DrawnSegmented<T>(
      segments: segments,
      selected: selected,
      onChanged: onChanged,
    );
  }
}

/// 系统的 `UISegmentedControl`（iOS 26 起）。
class _NativeSegmented<T extends Object> extends StatelessWidget {
  const _NativeSegmented({
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<AppSegment<T>> segments;
  final T selected;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final labels = [for (final segment in segments) segment.label as Text];
    void select(int index) {
      if (index < 0 || index >= segments.length) return;
      final value = segments[index].value;
      if (value != selected) onChanged?.call(value);
    }

    return SizedBox(
      height: _controlTarget(context),
      child: Stack(
        children: [
          // 列表里的原生元素读屏摸不到，由上面的语义节点代替（ios.md §8）。
          Center(
            child: ExcludeSemantics(
              child: _NativeInput(
                builder: (context, guard) => n.CNSegmentedControl(
                  labels: [for (final label in labels) label.data!],
                  selectedIndex: segments.indexWhere(
                    (s) => s.value == selected,
                  ),
                  enabled: onChanged != null,
                  onValueChanged: (index) => guard(() => select(index)),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final (index, label) in labels.indexed)
                Expanded(
                  child: Semantics(
                    container: true,
                    button: true,
                    enabled: onChanged != null,
                    selected: segments[index].value == selected,
                    inMutuallyExclusiveGroup: true,
                    label: label.semanticsLabel ?? label.data,
                    onTap: onChanged == null ? null : () => select(index),
                    // 不接触摸，点按落到下面的系统控件。
                    child: const SizedBox.expand(),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// iOS 26 以下的分段控件（docs/design/ios.md §4.4）。
class _DrawnSegmented<T extends Object> extends StatefulWidget {
  const _DrawnSegmented({
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<AppSegment<T>> segments;
  final T selected;
  final ValueChanged<T>? onChanged;

  @override
  State<_DrawnSegmented<T>> createState() => _DrawnSegmentedState<T>();
}

class _DrawnSegmentedState<T extends Object> extends State<_DrawnSegmented<T>> {
  /// 拖动滑块时手指所在的段，松手前不生效。
  int? _dragged;

  int _indexAt(double dx) {
    final width = context.size!.width;
    final index = (dx / width * widget.segments.length).floor().clamp(
      0,
      widget.segments.length - 1,
    );
    return Directionality.of(context) == TextDirection.rtl
        ? widget.segments.length - 1 - index
        : index;
  }

  void _dragTo(double dx) {
    final index = _indexAt(dx);
    if (index != _dragged) setState(() => _dragged = index);
  }

  void _select(T value) {
    if (value == widget.selected) return;
    _selectionFeedback(context);
    widget.onChanged!(value);
  }

  @override
  Widget build(BuildContext context) {
    final segments = widget.segments;
    final onChanged = widget.onChanged;
    final colors = AppColors.of(context);
    final enabled = onChanged != null;
    final fontFamily = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    // 深色取 `cupertino_ui` 的 CupertinoSlidingSegmentedControl 滑块色。
    final thumb = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF636366)
        : Colors.white;
    final selectedIndex =
        _dragged ??
        segments.indexWhere((segment) => segment.value == widget.selected);
    final verticalInset = (_controlTarget(context) - 32) / 2;
    final control = _withOpacity(
      enabled,
      Stack(
        children: [
          Positioned.fill(
            top: verticalInset,
            bottom: verticalInset,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: c.CupertinoColors.tertiarySystemFill.resolveFrom(
                  context,
                ),
                shape: const StadiumBorder(),
              ),
            ),
          ),
          if (selectedIndex >= 0)
            Positioned.fill(
              top: verticalInset + 2,
              bottom: verticalInset + 2,
              left: 2,
              right: 2,
              child: AnimatedAlign(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeInOut,
                alignment: AlignmentDirectional(
                  2 * selectedIndex / (segments.length - 1) - 1,
                  0,
                ),
                child: FractionallySizedBox(
                  widthFactor: 1 / segments.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: thumb,
                      shape: const StadiumBorder(),
                      shadows: const [
                        BoxShadow(
                          color: Color(0x1F000000),
                          offset: Offset(0, 2),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                for (final (index, segment) in segments.indexed)
                  Expanded(
                    child: MergeSemantics(
                      child: Semantics(
                        enabled: enabled,
                        selected: segment.value == widget.selected,
                        inMutuallyExclusiveGroup: true,
                        child: TextButton(
                          onPressed: enabled
                              ? () => _select(segment.value)
                              : null,
                          style:
                              tsumugiButtonStyle(
                                colors,
                                foreground: colors.text,
                                radius: 16,
                              ).copyWith(
                                minimumSize: const WidgetStatePropertyAll(
                                  Size(0, 32),
                                ),
                                padding: const WidgetStatePropertyAll(
                                  EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 4,
                                  ),
                                ),
                                visualDensity: VisualDensity.standard,
                                tapTargetSize: _tapTargetSize(context),
                                textStyle: WidgetStatePropertyAll(
                                  TextStyle(
                                    fontFamily: fontFamily,
                                    fontSize: 13,
                                    fontWeight: index == selectedIndex
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                          // 系统的分段控件不随动态字体放大。
                          child: MediaQuery.withNoTextScaling(
                            child: segment.label,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (!enabled) return control;
    return GestureDetector(
      excludeFromSemantics: true,
      onHorizontalDragStart: (details) {
        final index = _indexAt(details.localPosition.dx);
        if (segments[index].value == widget.selected) {
          setState(() => _dragged = index);
        }
      },
      onHorizontalDragUpdate: (details) {
        if (_dragged != null) _dragTo(details.localPosition.dx);
      },
      onHorizontalDragCancel: () => setState(() => _dragged = null),
      onHorizontalDragEnd: (_) {
        final index = _dragged;
        if (index == null) return;
        setState(() => _dragged = null);
        if (index < widget.segments.length) {
          _select(widget.segments[index].value);
        }
      },
      child: control,
    );
  }
}
