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
    final style = AppPlatformStyle.of(context);
    final label = switch (child) {
      Text(:final data) => data,
      _ => null,
    };
    final iconData = _buttonIconData(icon);
    if (style == AppPlatformStyle.cupertinoGlass &&
        label != null &&
        (icon == null || iconData != null)) {
      return CNButton(
        label: label,
        customIcon: iconData == null ? null : adaptiveIcon(context, iconData),
        onPressed: onPressed,
        enabled: onPressed != null,
        tint: variant == AppButtonVariant.destructive
            ? tsumugiDestructive
            : colors.accent,
        config: CNButtonConfig(
          minHeight: target.height,
          labelFontWeight: MediaQuery.boldTextOf(context)
              ? FontWeight.bold
              : null,
          animateSizeChanges: !MediaQuery.disableAnimationsOf(context),
          style: switch (variant) {
            AppButtonVariant.primary ||
            AppButtonVariant.destructive => CNButtonStyle.prominentGlass,
            AppButtonVariant.secondary => CNButtonStyle.glass,
            AppButtonVariant.text => CNButtonStyle.plain,
          },
        ),
      );
    }
    if (style.isCupertino) {
      final cupertinoContent = iconData == null
          ? content
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                AppIcon(iconData, size: 18),
                Flexible(child: child),
              ],
            );
      const padding = EdgeInsets.symmetric(horizontal: 16, vertical: 8);
      if (variant == AppButtonVariant.text) {
        return CupertinoButton(
          onPressed: onPressed,
          foregroundColor: onPressed == null ? null : foreground,
          minimumSize: target,
          padding: padding,
          child: cupertinoContent,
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
        child: cupertinoContent,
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
