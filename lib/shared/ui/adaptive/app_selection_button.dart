part of 'adaptive.dart';

/// A selectable surface shared by navigation, tabs and filters.
class AppSelectionButton extends StatelessWidget {
  const AppSelectionButton({
    super.key,
    required this.selected,
    required this.onPressed,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    this.foreground,
    this.idleBackground = Colors.transparent,
    this.selectedBackground,
    this.textStyle,
    this.mutuallyExclusive = true,
  });

  final bool selected;
  final VoidCallback? onPressed;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? foreground;
  final Color idleBackground;
  final Color? selectedBackground;
  final TextStyle? textStyle;
  final bool mutuallyExclusive;

  @override
  Widget build(BuildContext context) {
    if (_fluent(context)) {
      return Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: mutuallyExclusive,
        child: f.ToggleButton(
          checked: selected,
          onChanged: onPressed == null ? null : (_) => onPressed!(),
          child: child,
        ),
      );
    }
    if (_material(context)) {
      return _MaterialChip(
        label: child,
        selected: selected,
        mutuallyExclusive: mutuallyExclusive,
        onTap: onPressed,
      );
    }
    final colors = AppColors.of(context);
    final selectedFill = selectedBackground;
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: mutuallyExclusive,
        child: TextButton(
          onPressed: onPressed,
          style:
              tsumugiButtonStyle(
                colors,
                foreground: foreground ?? colors.text,
              ).copyWith(
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.pressed)) {
                    return selected && selectedFill != null
                        ? Color.lerp(selectedFill, colors.divider, 0.16)
                        : colors.divider;
                  }
                  if (selected) return selectedFill ?? colors.selected;
                  if (states.contains(WidgetState.hovered)) {
                    return colors.selected.withValues(alpha: 0.55);
                  }
                  return idleBackground;
                }),
                overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                padding: WidgetStatePropertyAll(padding),
                minimumSize: const WidgetStatePropertyAll(Size.square(36)),
                visualDensity: VisualDensity.standard,
                tapTargetSize: _tapTargetSize(context),
                textStyle: WidgetStatePropertyAll(
                  (textStyle ?? Theme.of(context).textTheme.labelLarge!)
                      .copyWith(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                ),
              ),
          child: child,
        ),
      ),
    );
  }
}

class AppChoiceChip extends StatelessWidget {
  const AppChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.avatar,
    this.showCheckmark = true,
    this.dropdown = false,
  });

  final Widget label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final Widget? avatar;

  /// 安卓选中时是否加对勾；题材、状态、排序这类单选组传 false。
  final bool showCheckmark;

  /// 安卓在末尾加下拉图标，用于点开后再选择的芯片。
  final bool dropdown;

  @override
  Widget build(BuildContext context) => _FilterButton(
    label: label,
    selected: selected,
    onSelected: onSelected,
    avatar: avatar,
    showCheckmark: showCheckmark,
    dropdown: dropdown,
    mutuallyExclusive: true,
  );
}

class AppFilterChip extends StatelessWidget {
  const AppFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final Widget label;
  final bool selected;
  final ValueChanged<bool>? onSelected;

  @override
  Widget build(BuildContext context) => _FilterButton(
    label: label,
    selected: selected,
    onSelected: onSelected,
    mutuallyExclusive: false,
  );
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.label,
    required this.selected,
    required this.onSelected,
    required this.mutuallyExclusive,
    this.avatar,
    this.showCheckmark = true,
    this.dropdown = false,
  });

  final Widget label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final bool mutuallyExclusive;
  final Widget? avatar;
  final bool showCheckmark;
  final bool dropdown;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (_material(context)) {
      return _MaterialChip(
        label: label,
        avatar: avatar,
        selected: selected,
        mutuallyExclusive: mutuallyExclusive,
        showCheckmark: showCheckmark,
        dropdown: dropdown,
        onTap: onSelected == null ? null : () => onSelected!(!selected),
      );
    }
    if (!_fluent(context)) {
      return _CupertinoChip(
        label: label,
        avatar: avatar,
        selected: selected,
        mutuallyExclusive: mutuallyExclusive,
        onTap: onSelected == null ? null : () => onSelected!(!selected),
      );
    }
    return AppSelectionButton(
      selected: selected,
      mutuallyExclusive: mutuallyExclusive,
      foreground: selected ? colors.background : colors.text,
      idleBackground: colors.card,
      selectedBackground: colors.text,
      onPressed: onSelected == null ? null : () => onSelected!(!selected),
      textStyle: const TextStyle(fontSize: 13),
      child: avatar == null
          ? label
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                AppIcons.widget(context, avatar!),
                Flexible(child: label),
              ],
            ),
    );
  }
}
