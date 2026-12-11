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
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final enabled = widget.onChanged != null && widget.max > widget.min;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return MergeSemantics(
        child: Semantics(
          label: widget.semanticLabel,
          child: CupertinoSlider(
            value: widget.value,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            onChanged: enabled
                ? (value) {
                    // Cupertino 的读屏调整只触发 onChanged。
                    if (!_dragging) widget.onChangeStart?.call(widget.value);
                    widget.onChanged!(value);
                    if (!_dragging) widget.onChangeEnd?.call(value);
                  }
                : null,
            onChangeStart: (value) {
              _dragging = true;
              widget.onChangeStart?.call(value);
            },
            onChangeEnd: (value) {
              _dragging = false;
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
