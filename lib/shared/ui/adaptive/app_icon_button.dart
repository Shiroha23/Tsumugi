part of 'adaptive.dart';

/// Exposes the action name as a label and shows the same text on hover.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.badgeCount = 0,
  });

  final String label;
  final Widget icon;
  final VoidCallback? onPressed;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final style = AppPlatformStyle.of(context);
    final iconData = _buttonIconData(icon);
    final accent = AppColors.of(context).accent;
    if (style == AppPlatformStyle.cupertinoGlass && iconData != null) {
      return CNButton.icon(
        customIcon: adaptiveIcon(context, iconData),
        semanticLabel: label,
        onPressed: onPressed,
        enabled: onPressed != null,
        tint: accent,
        badgeCount: badgeCount > 0 ? badgeCount : null,
        config: const CNButtonConfig(width: 44, minHeight: 44),
      );
    }
    final glyphWidget = switch (icon) {
      Icon(:final icon, :final size, :final color, :final semanticLabel)
          when style.isCupertino =>
        AppIcon(icon, size: size, color: color, semanticLabel: semanticLabel),
      final widget => widget,
    };
    final decoration = badgeCount == 0
        ? glyphWidget
        : Badge(label: Text('$badgeCount'), child: glyphWidget);
    return Semantics(
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: style.isCupertino
            ? CupertinoButton(
                minimumSize: const Size.square(44),
                padding: const EdgeInsets.all(8),
                foregroundColor: accent,
                onPressed: onPressed,
                child: decoration,
              )
            : IconButton(icon: decoration, onPressed: onPressed),
      ),
    );
  }
}

IconData? _buttonIconData(Widget? widget) => switch (widget) {
  AppIcon(:final icon) || Icon(:final icon) => icon,
  _ => null,
};
