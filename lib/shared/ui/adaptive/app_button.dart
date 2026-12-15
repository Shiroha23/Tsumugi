part of 'adaptive.dart';

enum AppButtonVariant {
  primary,
  secondary,
  destructive,
  text,
  outlined,
  subtle,
  dangerText,
}

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.variant = AppButtonVariant.primary,
    this.icon,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final AppButtonVariant variant;
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final (foreground, background) = switch (variant) {
      AppButtonVariant.primary => (colors.onAccent, colors.accent),
      AppButtonVariant.secondary ||
      AppButtonVariant.outlined => (colors.text, colors.selected),
      AppButtonVariant.destructive => (Colors.white, tsumugiDestructive),
      AppButtonVariant.text ||
      AppButtonVariant.subtle ||
      AppButtonVariant.dangerText => (colors.accent, Colors.transparent),
    };
    final content = icon == null
        ? child
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              IconTheme.merge(
                data: IconThemeData(size: _fluent(context) ? 16 : 18),
                child: _material(context) || _fluent(context)
                    ? AppIcons.widget(context, icon!)
                    : icon!,
              ),
              Flexible(child: child),
            ],
          );
    if (_fluent(context)) {
      final theme = f.FluentTheme.of(context);
      final resources = theme.resources;
      final accent = theme.accentColor.defaultBrushFor(theme.brightness);
      return CommandKey.wrap(context, onPressed, switch (variant) {
        AppButtonVariant.primary ||
        AppButtonVariant.destructive => f.FilledButton(
          style: f.ButtonStyle(
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.isDisabled
                  ? resources.accentFillColorDisabled
                  : accent.withValues(
                      alpha: states.isPressed
                          ? .8
                          : states.isHovered
                          ? .9
                          : 1,
                    ),
            ),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.isDisabled
                  ? resources.textOnAccentFillColorDisabled
                  : states.isPressed
                  ? resources.textOnAccentFillColorSecondary
                  : resources.textOnAccentFillColorPrimary,
            ),
          ),
          onPressed: onPressed,
          child: content,
        ),
        AppButtonVariant.text ||
        AppButtonVariant.subtle ||
        AppButtonVariant.dangerText => f.HyperlinkButton(
          style: f.ButtonStyle(
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.isDisabled
                  ? resources.textFillColorDisabled
                  : switch (variant) {
                      AppButtonVariant.dangerText =>
                        resources.systemFillColorCritical,
                      AppButtonVariant.subtle => resources.textFillColorPrimary,
                      _ => accent,
                    },
            ),
          ),
          onPressed: onPressed,
          child: content,
        ),
        _ => f.Button(onPressed: onPressed, child: content),
      });
    }
    if (_material(context)) {
      final scheme = Theme.of(context).colorScheme;
      return switch (variant) {
        AppButtonVariant.primary => FilledButton(
          onPressed: onPressed,
          child: content,
        ),
        AppButtonVariant.secondary => FilledButton.tonal(
          onPressed: onPressed,
          child: content,
        ),
        AppButtonVariant.outlined => OutlinedButton(
          onPressed: onPressed,
          child: content,
        ),
        AppButtonVariant.destructive => FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: onPressed,
          child: content,
        ),
        AppButtonVariant.text ||
        AppButtonVariant.subtle ||
        AppButtonVariant.dangerText => TextButton(
          onPressed: onPressed,
          child: content,
        ),
      };
    }
    return TextButton(
      onPressed: onPressed,
      style:
          tsumugiButtonStyle(
            colors,
            foreground: foreground,
            background: background,
          ).copyWith(
            minimumSize: const WidgetStatePropertyAll(Size.square(36)),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
            visualDensity: VisualDensity.standard,
            tapTargetSize: _tapTargetSize(context),
          ),
      child: content,
    );
  }
}
