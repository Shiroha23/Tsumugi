part of 'adaptive.dart';

/// 下拉菜单中的值与显示文字。
class AppDropdownItem<T> {
  const AppDropdownItem({required this.value, required this.label});
  final T value;
  final String label;
}

/// 下拉选择。提供表单装饰时沿用表单字段的布局与状态。
class AppDropdown<T> extends StatelessWidget {
  const AppDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.semanticLabel,
    this.decoration,
    this.hint,
    this.isExpanded = false,
    this.overflow,
  });
  final T? value;
  final List<AppDropdownItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String? semanticLabel;
  final InputDecoration? decoration;
  final Widget? hint;
  final bool isExpanded;
  final TextOverflow? overflow;
  @override
  Widget build(BuildContext context) {
    if (_fluent(context)) {
      final combo = Semantics(
        label: semanticLabel,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 160),
          child: f.ComboBox<T>(
            value: value,
            onChanged: onChanged,
            placeholder: hint,
            isExpanded: isExpanded || decoration != null,
            items: [
              for (final item in items)
                f.ComboBoxItem<T>(
                  value: item.value,
                  child: Text(item.label, overflow: overflow),
                ),
            ],
          ),
        ),
      );
      return decoration?.labelText == null
          ? combo
          : AppFieldHeader(label: decoration!.labelText!, child: combo);
    }
    if (_material(context)) {
      final menu = DropdownMenu<T>(
        initialSelection: value,
        enabled: onChanged != null,
        expandedInsets: isExpanded || decoration != null
            ? EdgeInsets.zero
            : null,
        label: decoration?.labelText == null
            ? null
            : Text(decoration!.labelText!),
        hintText: hint is Text ? (hint as Text).data : null,
        requestFocusOnTap: false,
        onSelected: onChanged,
        dropdownMenuEntries: [
          for (final item in items)
            DropdownMenuEntry(value: item.value, label: item.label),
        ],
      );
      return semanticLabel == null
          ? menu
          : Semantics(label: semanticLabel, child: menu);
    }
    final entries = [
      for (final item in items)
        DropdownMenuItem<T>(
          value: item.value,
          child: Text(item.label, overflow: overflow),
        ),
    ];
    final button = decoration == null
        ? DropdownButton<T>(
            value: value,
            items: entries,
            onChanged: onChanged,
            isExpanded: isExpanded,
            hint: hint,
            elevation: 0,
          )
        : DropdownButtonFormField<T>(
            initialValue: value,
            items: entries,
            onChanged: onChanged,
            isExpanded: isExpanded,
            decoration: decoration!,
            hint: hint,
            elevation: 0,
          );
    return semanticLabel == null
        ? button
        : Semantics(label: semanticLabel, child: button);
  }
}

/// 单选项，可附带说明与右侧控件。
class AppRadioOption<T> {
  const AppRadioOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.trailing,
  });
  final T value;
  final String label;
  final String? subtitle;
  final Widget? trailing;
}

/// 垂直单选列表，回调为空时整组禁用。
class AppRadioGroup<T> extends StatelessWidget {
  const AppRadioGroup({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final T value;
  final List<AppRadioOption<T>> options;
  final ValueChanged<T?>? onChanged;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? RadioGroup<T>(
          groupValue: value,
          onChanged: onChanged ?? (_) {},
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              for (final option in options)
                Row(
                  children: [
                    Expanded(
                      child: f.RadioButton<T>(
                        value: option.value,
                        enabled: onChanged != null,
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(option.label),
                            if (option.subtitle != null)
                              Text(
                                option.subtitle!,
                                style: AppTypography.of(context).caption,
                              ),
                          ],
                        ),
                      ),
                    ),
                    ?option.trailing,
                  ],
                ),
            ],
          ),
        )
      : RadioGroup<T>(
          groupValue: value,
          onChanged: onChanged ?? (_) {},
          child: Column(
            children: [
              for (final option in options)
                RadioListTile<T>(
                  contentPadding: _material(context) ? null : EdgeInsets.zero,
                  enabled: onChanged != null,
                  value: option.value,
                  title: Text(option.label),
                  subtitle: option.subtitle == null
                      ? null
                      : Text(option.subtitle!),
                  secondary: option.trailing,
                ),
            ],
          ),
        );
}
