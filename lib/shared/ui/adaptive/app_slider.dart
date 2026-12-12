part of 'adaptive.dart';

class AppSlider extends StatefulWidget {
  const AppSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.semanticLabel,
    this.semanticFormatterCallback,
  });

  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? semanticLabel;
  final SemanticFormatterCallback? semanticFormatterCallback;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;

  @override
  State<AppSlider> createState() => _AppSliderState();
}

class _AppSliderState extends State<AppSlider> {
  bool _focused = false;
  bool _hovered = false;

  String _semanticValue(double value) =>
      widget.semanticFormatterCallback?.call(value) ??
      (widget.max == widget.min
          ? '0%'
          : '${((value - widget.min) / (widget.max - widget.min) * 100).round()}%');

  double _stepped(int direction) {
    final range = widget.max - widget.min;
    final divisions = widget.divisions;
    final step = divisions != null && divisions > 0
        ? range / divisions
        : range * 0.1;
    return (widget.value + step * direction).clamp(widget.min, widget.max);
  }

  void _semanticAdjust(int direction) {
    final next = _stepped(direction);
    if (next == widget.value) return;
    widget.onChangeStart?.call(widget.value);
    widget.onChanged!(next);
    widget.onChangeEnd?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final enabled = widget.onChanged != null && widget.max > widget.min;
    final platformStyle = AppPlatformStyle.of(context);
    // Native sliders announce their own values. Keep the Flutter control when
    // the caller supplies a custom announcement (e.g. a page number).
    if (platformStyle == AppPlatformStyle.cupertinoGlass &&
        widget.max > widget.min &&
        widget.semanticFormatterCallback == null) {
      return CNSlider(
        value: widget.value,
        min: widget.min,
        max: widget.max,
        step: widget.divisions == null || widget.divisions! <= 0
            ? null
            : (widget.max - widget.min) / widget.divisions!,
        enabled: enabled,
        onChanged: (value) => widget.onChanged?.call(value),
        onChangeStart: widget.onChangeStart,
        onChangeEnd: widget.onChangeEnd,
        semanticLabel: widget.semanticLabel,
        color: colors.accent,
      );
    }
    if (platformStyle.isCupertino) {
      // CupertinoSlider 自己只播报百分比：排除它的语义，改用调用方的格式化回调
      // 播报当前值与增减后的值（如页码、字号），读屏的增减操作在这里处理。
      return Semantics(
        container: true,
        slider: true,
        enabled: enabled,
        label: widget.semanticLabel,
        value: _semanticValue(widget.value),
        increasedValue: enabled ? _semanticValue(_stepped(1)) : null,
        decreasedValue: enabled ? _semanticValue(_stepped(-1)) : null,
        onIncrease: enabled ? () => _semanticAdjust(1) : null,
        onDecrease: enabled ? () => _semanticAdjust(-1) : null,
        child: ExcludeSemantics(
          child: CupertinoSlider(
            value: widget.value,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            onChanged: enabled ? widget.onChanged : null,
            onChangeStart: (value) {
              widget.onChangeStart?.call(value);
            },
            onChangeEnd: (value) {
              widget.onChangeEnd?.call(value);
            },
            activeColor: colors.accent,
          ),
        ),
      );
    }
    final style = tsumugiSliderTheme(colors, Theme.of(context).brightness);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (value) => setState(() => _focused = value),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: enabled && _focused
                ? Border.all(color: colors.accent, width: 2)
                : null,
          ),
          child: SliderTheme(
            data: style.copyWith(
              thumbColor: enabled && _hovered
                  ? const Color(0xFFF3F3F3)
                  : Colors.white,
            ),
            child: SizedBox(
              height: _controlTarget(context),
              child: Slider(
                value: widget.value,
                min: widget.min,
                max: widget.max,
                divisions: widget.divisions,
                label: widget.semanticLabel,
                semanticFormatterCallback: widget.semanticFormatterCallback,
                onChanged: enabled ? widget.onChanged : null,
                onChangeStart: widget.onChangeStart,
                onChangeEnd: widget.onChangeEnd,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
