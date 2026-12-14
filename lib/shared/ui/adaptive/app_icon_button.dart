part of 'adaptive.dart';

/// Exposes the action name as a label and shows the same text on hover.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final Widget icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (_fluent(context)) {
      return CommandKey.wrap(
        context,
        onPressed,
        f.Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: f.IconButton(
            onPressed: onPressed,
            icon: Semantics(
              label: label,
              child: AppIcons.widget(context, icon),
            ),
          ),
        ),
      );
    }
    if (_material(context)) {
      return IconButton(
        onPressed: onPressed,
        icon: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: Semantics(label: label, child: AppIcons.widget(context, icon)),
        ),
      );
    }
    final colors = AppColors.of(context);
    return IconButton(
      icon: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Semantics(
          label: label,
          child: SizedBox.square(dimension: 36, child: Center(child: icon)),
        ),
      ),
      onPressed: onPressed,
      style:
          tsumugiButtonStyle(
            colors,
            foreground: IconTheme.of(context).color ?? colors.text,
          ).copyWith(
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            minimumSize: const WidgetStatePropertyAll(Size.square(36)),
            visualDensity: VisualDensity.standard,
            tapTargetSize: _tapTargetSize(context),
          ),
    );
  }
}
