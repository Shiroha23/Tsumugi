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

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final caption = AppTypography.of(context).caption;
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(10)),
      borderSide: BorderSide.none,
    );
    final field = _fluent(context)
        ? _FluentTextBox(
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
            placeholder: hintText,
            prefix: prefix == null ? null : AppIcons.widget(context, prefix!),
            suffix: suffix,
          )
        : TextField(
            controller: controller,
            contextMenuBuilder: _textSelectionMenu,
            selectionControls: materialTextSelectionHandleControls,
            focusNode: focusNode,
            enabled: enabled,
            autofocus: autofocus,
            obscureText: obscureText,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            textAlignVertical: TextAlignVertical.center,
            onSubmitted: onSubmitted,
            onChanged: onChanged,
            minLines: minLines,
            maxLines: maxLines,
            style: style,
            inputFormatters: inputFormatters,
            decoration: _material(context)
                ? InputDecoration(
                    filled: true,
                    labelText: labelText,
                    hintText: hintText,
                    errorText: errorText,
                    errorMaxLines: 3,
                    helperText: helperText,
                    helperMaxLines: 4,
                    prefixIcon: prefix,
                    suffixIcon: suffix,
                    isDense: compact,
                  )
                : InputDecoration(
                    hintText: hintText,
                    hintStyle: TextStyle(color: colors.textSecondary),
                    errorText: errorText,
                    errorMaxLines: 3,
                    prefixIcon: prefix,
                    suffixIcon: suffix,
                    isDense: compact,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: compact ? 8 : 12,
                    ),
                    filled: true,
                    fillColor: colors.field,
                    border: border,
                    enabledBorder: border,
                    disabledBorder: border,
                    errorBorder: border,
                    focusedErrorBorder: border,
                    focusedBorder: border.copyWith(
                      borderSide: BorderSide(
                        color: colors.focusColor,
                        width: colors.highContrast ? colors.focusWidth : 1.5,
                      ),
                    ),
                    constraints: BoxConstraints(
                      minHeight: _controlTarget(context),
                    ),
                  ),
          );
    if (_material(context)) return field;
    final supportingText = errorText == null
        ? helperText
        : _fluent(context)
        ? errorText
        : null;
    if (labelText == null && supportingText == null) return field;

    final labelled = labelText == null
        ? field
        : _fluent(context)
        ? AppFieldHeader(label: labelText!, child: field)
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              ExcludeSemantics(child: Text(labelText!, style: caption)),
              Semantics(label: labelText, child: field),
            ],
          );
    if (supportingText == null) return labelled;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        labelled,
        Text(
          supportingText,
          style: errorText == null
              ? caption
              : caption.copyWith(color: Theme.of(context).colorScheme.error),
        ),
      ],
    );
  }
}

/// Fluent 的 `TextBox`。清除按钮照 WinUI `TextBox` 的 `CanInvokeDeleteButton`：
/// 只在聚焦且有内容时显示，失焦后即使有内容也隐藏（docs/design/windows.md §4）。
class _FluentTextBox extends StatefulWidget {
  const _FluentTextBox({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.autofocus,
    required this.obscureText,
    required this.keyboardType,
    required this.textInputAction,
    required this.onSubmitted,
    required this.onChanged,
    required this.minLines,
    required this.maxLines,
    required this.style,
    required this.inputFormatters,
    required this.placeholder,
    required this.prefix,
    required this.suffix,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool enabled;
  final bool autofocus;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final int? minLines;
  final int? maxLines;
  final TextStyle? style;
  final List<TextInputFormatter>? inputFormatters;
  final String? placeholder;
  final Widget? prefix;
  final Widget? suffix;

  @override
  State<_FluentTextBox> createState() => _FluentTextBoxState();
}

class _FluentTextBoxState extends State<_FluentTextBox> {
  FocusNode? _ownFocus;

  FocusNode get _focus =>
      widget.focusNode ?? (_ownFocus ??= FocusNode(debugLabel: 'AppTextField'));

  @override
  void didUpdateWidget(_FluentTextBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusNode != null && _ownFocus != null) {
      _ownFocus!.dispose();
      _ownFocus = null;
    }
  }

  @override
  void dispose() {
    _ownFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final focus = _focus;
    return f.TextBox(
      controller: controller,
      textAlignVertical: TextAlignVertical.center,
      focusNode: focus,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      obscureText: widget.obscureText,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      onSubmitted: widget.onSubmitted,
      onChanged: widget.onChanged,
      minLines: widget.minLines,
      maxLines: widget.maxLines,
      style: widget.style,
      inputFormatters: widget.inputFormatters,
      placeholder: widget.placeholder,
      prefix: widget.prefix,
      suffix: controller == null || !widget.enabled
          ? widget.suffix
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListenableBuilder(
                  listenable: Listenable.merge([controller, focus]),
                  builder: (context, _) =>
                      controller.text.isEmpty || !focus.hasFocus
                      ? const SizedBox.shrink()
                      // WinUI 的清除按钮不是 Tab 停靠点，点击也不夺走输入框的焦点。
                      : ExcludeFocus(
                          child: AppIconButton(
                            label: context.l10n.clearText,
                            icon: const Icon(Icons.close, size: 12),
                            onPressed: () {
                              controller.clear();
                              widget.onChanged?.call('');
                            },
                          ),
                        ),
                ),
                ?widget.suffix,
              ],
            ),
    );
  }
}

class AppSelectableText extends StatelessWidget {
  const AppSelectableText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => SelectableText(
    text,
    style: style,
    contextMenuBuilder: _fluent(context)
        ? f.TextBox.defaultContextMenuBuilder
        : _textSelectionMenu,
    selectionControls: _fluent(context)
        ? f.WindowsTextSelectionHandleControls()
        : materialTextSelectionHandleControls,
  );
}

Widget _textSelectionMenu(BuildContext context, EditableTextState field) {
  if (_material(context)) {
    return AdaptiveTextSelectionToolbar.editableText(editableTextState: field);
  }
  final items = field.contextMenuButtonItems;
  if (items.isEmpty) return const SizedBox.shrink();
  final colors = AppColors.of(context);
  final localizations = MaterialLocalizations.of(context);
  final anchors = field.contextMenuAnchors;
  return TextSelectionToolbar(
    anchorAbove: anchors.primaryAnchor,
    anchorBelow: anchors.secondaryAnchor ?? anchors.primaryAnchor,
    toolbarBuilder: (context, child) => Material(
      color: tsumugiSurface(colors, Theme.of(context).brightness),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: colors.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
    children: [
      for (final item in items)
        AppButton(
          onPressed: item.onPressed,
          variant: AppButtonVariant.text,
          child: Text(
            item.label ??
                switch (item.type) {
                  ContextMenuButtonType.cut => localizations.cutButtonLabel,
                  ContextMenuButtonType.copy => localizations.copyButtonLabel,
                  ContextMenuButtonType.paste => localizations.pasteButtonLabel,
                  ContextMenuButtonType.selectAll =>
                    localizations.selectAllButtonLabel,
                  ContextMenuButtonType.delete =>
                    localizations.deleteButtonTooltip,
                  ContextMenuButtonType.lookUp =>
                    localizations.lookUpButtonLabel,
                  ContextMenuButtonType.searchWeb =>
                    localizations.searchWebButtonLabel,
                  ContextMenuButtonType.share => localizations.shareButtonLabel,
                  ContextMenuButtonType.liveTextInput =>
                    localizations.scanTextButtonLabel,
                  ContextMenuButtonType.custom => '',
                },
          ),
        ),
    ],
  );
}

class AppSearchEntry extends StatelessWidget {
  const AppSearchEntry({
    super.key,
    required this.hint,
    required this.onTap,
    this.trailing,
    this.scrolledUnder = 0,
  });
  final String hint;
  final VoidCallback onTap;

  /// 安卓搜索栏末尾的图标按钮。
  final Widget? trailing;

  /// 安卓：内容滚到搜索栏下方的程度（0–1），底色随之变深。
  final double scrolledUnder;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: _fluent(context)
          ? f.TextBox(
              key: const ValueKey('search-entry'),
              readOnly: true,
              placeholder: hint,
              prefix: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(f.WindowsIcons.search, size: 16),
              ),
              onTap: onTap,
            )
          : _material(context)
          ? _materialEntry(context)
          : Material(
              color: scheme.surfaceContainerHigh,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('search-entry'),
                onTap: onTap,
                child: SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      const SizedBox(width: 16),
                      Icon(Icons.search, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          hint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  /// 搜索栏（android.md §4.4）：高 56、全圆角，图标 24，间距 12，文字 16。
  Widget _materialEntry(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      child: _TapSurface(
        key: const ValueKey('search-entry'),
        color: Color.lerp(
          scheme.surfaceContainerHigh,
          scheme.surfaceContainerHighest,
          scrolledUnder,
        )!,
        foreground: scheme.onSurface,
        shape: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: 16,
              end: trailing == null ? 16 : 4,
            ),
            child: Row(
              spacing: 12,
              children: [
                Icon(Icons.search_rounded, color: scheme.onSurfaceVariant),
                Expanded(
                  child: Text(
                    hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
