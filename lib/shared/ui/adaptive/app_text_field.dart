part of 'adaptive.dart';

class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    this.labelText,
    this.hintText,
    this.controller,
    this.focusNode,
    this.enabled = true,
    this.autofocus = false,
    this.obscureText = false,
    this.keyboardType,
    this.textInputAction,
    this.errorText,
    this.helperText,
    this.onSubmitted,
    this.onChanged,
    this.prefix,
    this.suffix,
    this.minLines,
    this.maxLines = 1,
    this.style,
    this.inputFormatters,
    this.compact = false,
    this.fillColor,
  });

  final String? labelText;
  final String? hintText;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool enabled;
  final bool autofocus;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final String? errorText;
  final String? helperText;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final Widget? prefix;
  final Widget? suffix;
  final int? minLines;
  final int? maxLines;
  final TextStyle? style;
  final List<TextInputFormatter>? inputFormatters;
  final bool compact;
  final Color? fillColor;

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.tsumugi) {
      return TextField(
        controller: controller,
        focusNode: focusNode,
        enabled: enabled,
        autofocus: autofocus,
        obscureText: obscureText,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        onSubmitted: onSubmitted,
        onChanged: onChanged,
        minLines: minLines,
        maxLines: maxLines,
        style: style,
        inputFormatters: inputFormatters,
        decoration: InputDecoration(
          labelText: labelText,
          hintText: hintText,
          errorText: errorText,
          errorMaxLines: 3,
          helperText: helperText,
          helperMaxLines: 3,
          prefixIcon: prefix,
          suffixIcon: suffix,
          isDense: compact,
          fillColor: fillColor,
        ),
      );
    }
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final error = theme.colorScheme.error;
    final supportingText = errorText ?? helperText;
    final field = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasFocus;
          return _withOpacity(
            enabled,
            Semantics(
              label: labelText,
              child: CupertinoTextField(
                controller: controller,
                focusNode: focusNode,
                enabled: enabled,
                autofocus: autofocus,
                obscureText: obscureText,
                keyboardType: keyboardType,
                textInputAction: textInputAction,
                onSubmitted: onSubmitted,
                onChanged: onChanged,
                minLines: minLines,
                maxLines: maxLines,
                style: (theme.textTheme.bodyLarge ?? const TextStyle()).merge(
                  style,
                ),
                inputFormatters: inputFormatters,
                placeholder: hintText,
                placeholderStyle: TextStyle(color: colors.textSecondary),
                prefix: prefix == null
                    ? null
                    : Padding(
                        padding: const EdgeInsetsDirectional.only(start: 8),
                        child: prefix,
                      ),
                suffix: suffix,
                suffixMode: OverlayVisibilityMode.always,
                cursorColor: colors.accent,
                padding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: compact ? 8 : 12,
                ),
                decoration: BoxDecoration(
                  color: fillColor ?? colors.field,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: errorText != null
                        ? error
                        : focused
                        ? colors.accent
                        : colors.divider,
                    width: focused ? 1.5 : 1,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (labelText == null && supportingText == null) return field;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        if (labelText case final label?)
          ExcludeSemantics(
            child: Text(label, style: theme.textTheme.labelLarge),
          ),
        field,
        if (supportingText != null)
          Semantics(
            liveRegion: errorText != null,
            child: Text(
              supportingText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: errorText == null ? colors.textSecondary : error,
              ),
            ),
          ),
      ],
    );
  }
}
