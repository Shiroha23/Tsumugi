part of 'adaptive.dart';

class AppSegment<T extends Object> {
  const AppSegment({required this.value, required this.label});

  final T value;
  final Widget label;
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
    assert(segments.length >= 2);
    final colors = AppColors.of(context);
    final enabled = onChanged != null;
    final style = AppPlatformStyle.of(context);
    final selectedIndex = segments.indexWhere(
      (segment) => segment.value == selected,
    );
    final labels = [
      for (final segment in segments)
        if (segment.label case Text(data: final String label)) label,
    ];
    if (style == AppPlatformStyle.cupertinoGlass &&
        selectedIndex >= 0 &&
        labels.length == segments.length &&
        !MediaQuery.disableAnimationsOf(context) &&
        MediaQuery.textScalerOf(context).scale(14) <= 18) {
      return CNSegmentedControl(
        labels: labels,
        selectedIndex: selectedIndex,
        enabled: enabled,
        color: colors.accent,
        labelFontWeight: MediaQuery.boldTextOf(context)
            ? FontWeight.bold
            : null,
        onValueChanged: (index) {
          if (index != selectedIndex) onChanged?.call(segments[index].value);
        },
      );
    }
    final thumb = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF3A3A3A)
        : Colors.white;
    if (style.isCupertino && !MediaQuery.disableAnimationsOf(context)) {
      return SizedBox(
        width: double.infinity,
        child: CupertinoSlidingSegmentedControl<T>(
          groupValue: selected,
          backgroundColor: colors.selected,
          thumbColor: thumb,
          children: {
            for (final segment in segments) segment.value: segment.label,
          },
          disabledChildren: enabled
              ? const {}
              : {for (final segment in segments) segment.value},
          onValueChanged: (value) {
            if (value != null && value != selected) onChanged?.call(value);
          },
        ),
      );
    }

    return _withOpacity(
      enabled,
      DecoratedBox(
        decoration: BoxDecoration(
          color: colors.selected,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Stack(
            children: [
              if (selectedIndex >= 0)
                Positioned.fill(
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
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                ),
              Row(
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
                                  radius: 8,
                                ).copyWith(
                                  minimumSize: WidgetStatePropertyAll(
                                    Size(0, _controlTarget(context) - 6),
                                  ),
                                  padding: const WidgetStatePropertyAll(
                                    EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 6,
                                    ),
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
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
            ],
          ),
        ),
      ),
    );
  }
}
