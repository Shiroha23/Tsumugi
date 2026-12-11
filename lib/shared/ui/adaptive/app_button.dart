part of 'adaptive.dart';

enum AppButtonVariant { primary, secondary, destructive, text }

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
      AppButtonVariant.secondary => (colors.text, colors.selected),
      AppButtonVariant.destructive => (Colors.white, tsumugiDestructive),
      AppButtonVariant.text => (colors.accent, Colors.transparent),
    };
    final content = icon == null
        ? child
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              IconTheme.merge(
                data: const IconThemeData(size: 18),
                child: icon!,
              ),
              Flexible(child: child),
            ],
          );
    final target = Size.square(_controlTarget(context));
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      const padding = EdgeInsets.symmetric(horizontal: 16, vertical: 8);
      if (variant == AppButtonVariant.text) {
        return CupertinoButton(
          onPressed: onPressed,
          foregroundColor: onPressed == null ? null : foreground,
          minimumSize: target,
          padding: padding,
          child: content,
        );
      }
      return CupertinoButton.filled(
        onPressed: onPressed,
        color: background,
        disabledColor: background.withValues(alpha: 0.4),
        foregroundColor: onPressed == null
            ? foreground.withValues(alpha: 0.4)
            : foreground,
        minimumSize: target,
        padding: padding,
        child: content,
      );
    }
    return TextButton(
      onPressed: onPressed,
      style:
          tsumugiButtonStyle(
            colors,
            foreground: foreground,
            background: background,
          ).copyWith(
            minimumSize: WidgetStatePropertyAll(target),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
      child: content,
    );
  }
}
