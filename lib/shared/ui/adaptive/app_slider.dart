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
    this.showFluentTickMarks = true,
    this.semanticLabel,
    this.semanticFormatterCallback,
  });

  final double value;
  final double min;
  final double max;
  final int? divisions;
  final bool showFluentTickMarks;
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

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final enabled = widget.onChanged != null && widget.max > widget.min;
    if (_fluent(context)) {
      return Semantics(
        label: widget.semanticLabel,
        value: widget.semanticFormatterCallback?.call(widget.value),
        child: f.Slider(
          value: widget.value,
          min: widget.min,
          max: widget.max,
          divisions: widget.divisions,
          showTickMarks: widget.showFluentTickMarks,
          onChanged: enabled ? widget.onChanged : null,
          onChangeStart: widget.onChangeStart,
          onChangeEnd: widget.onChangeEnd,
        ),
      );
    }
    if (_material(context)) {
      return Slider(
        // ignore: deprecated_member_use
        year2023: false,
        value: widget.value,
        min: widget.min,
        max: widget.max,
        divisions: widget.divisions,
        label: widget.semanticLabel,
        semanticFormatterCallback: widget.semanticFormatterCallback,
        onChanged: enabled ? widget.onChanged : null,
        onChangeStart: widget.onChangeStart,
        onChangeEnd: widget.onChangeEnd,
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
                ? Border.all(color: colors.focusColor, width: colors.focusWidth)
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
