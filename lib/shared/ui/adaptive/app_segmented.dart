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
                        label: '第 ${index + 1} 项，共 ${segments.length} 项',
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
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(4),
                                      color: states.isHovered
                                          ? colors.subtleFillColorSecondary
                                          : null,
                                    ),
                                    child: DefaultTextStyle.merge(
                                      style: theme.typography.body?.copyWith(
                                        fontWeight: active
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: widget.onChanged == null
                                            ? colors.textFillColorDisabled
                                            : active
                                            ? colors.textFillColorPrimary
                                            : colors.textFillColorSecondary,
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
                                          borderRadius: BorderRadius.circular(
                                            1,
                                          ),
                                          color: theme.accentColor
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
    final colors = AppColors.of(context);
    final enabled = onChanged != null;
    final fontFamily = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    // 深色取 `cupertino_ui` 的 CupertinoSlidingSegmentedControl 滑块色。
    final thumb = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF636366)
        : Colors.white;
    final selectedIndex = segments.indexWhere(
      (segment) => segment.value == selected,
    );
    final verticalInset = (_controlTarget(context) - 32) / 2;
    return _withOpacity(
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
                for (final segment in segments)
                  Expanded(
                    child: MergeSemantics(
                      child: Semantics(
                        enabled: enabled,
                        selected: segment.value == selected,
                        inMutuallyExclusiveGroup: true,
                        child: TextButton(
                          onPressed: enabled
                              ? () {
                                  if (segment.value == selected) return;
                                  _selectionFeedback(context);
                                  onChanged!(segment.value);
                                }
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
                                    fontWeight: segment.value == selected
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
  }
}
