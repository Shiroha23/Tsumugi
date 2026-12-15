part of 'adaptive.dart';

class AppSegment<T extends Object> {
  const AppSegment({required this.value, required this.label});

  final T value;
  final Widget label;
}

class FluentSelectorBar<T extends Object> extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          for (final segment in segments)
            Semantics(
              selected: segment.value == selected,
              inMutuallyExclusiveGroup: true,
              child: f.HoverButton(
                onPressed: onChanged == null
                    ? null
                    : () => onChanged!(segment.value),
                builder: (context, states) {
                  final active = segment.value == selected;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: states.isHovered
                          ? theme.resources.subtleFillColorSecondary
                          : null,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          DefaultTextStyle.merge(
                            style: theme.typography.body?.copyWith(
                              fontSize: 13,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: active
                                  ? theme.resources.textFillColorPrimary
                                  : theme.resources.textFillColorSecondary,
                            ),
                            child: segment.label,
                          ),
                          Container(
                            width: 16,
                            height: 3,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(2),
                              color: active ? theme.accentColor.normal : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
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
  });

  final List<AppSegment<T>> segments;
  final T selected;
  final ValueChanged<T>? onChanged;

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
      return SegmentedButton<T>(
        segments: [
          for (final s in segments)
            ButtonSegment(value: s.value, label: s.label),
        ],
        selected: {selected},
        onSelectionChanged: onChanged == null
            ? null
            : (values) {
                _selectionFeedback(context);
                onChanged!(values.single);
              },
      );
    }
    assert(segments.length >= 2);
    final colors = AppColors.of(context);
    final enabled = onChanged != null;
    final thumb = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF3A3A3A)
        : Colors.white;
    final selectedIndex = segments.indexWhere(
      (segment) => segment.value == selected,
    );
    final verticalInset = (_controlTarget(context) - 36) / 2;
    return _withOpacity(
      enabled,
      Stack(
        children: [
          Positioned.fill(
            top: verticalInset,
            bottom: verticalInset,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.selected,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          if (selectedIndex >= 0)
            Positioned.fill(
              top: verticalInset + 3,
              bottom: verticalInset + 3,
              left: 3,
              right: 3,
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
                    decoration: BoxDecoration(
                      color: thumb,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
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
                                radius: 10,
                              ).copyWith(
                                minimumSize: const WidgetStatePropertyAll(
                                  Size(0, 36),
                                ),
                                padding: const WidgetStatePropertyAll(
                                  EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 6,
                                  ),
                                ),
                                visualDensity: VisualDensity.standard,
                                tapTargetSize: _tapTargetSize(context),
                                foregroundColor: WidgetStatePropertyAll(
                                  segment.value == selected
                                      ? colors.text
                                      : colors.textSecondary,
                                ),
                                textStyle: WidgetStatePropertyAll(
                                  TextStyle(
                                    fontSize: 14,
                                    fontWeight: segment.value == selected
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                          child: segment.label,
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
