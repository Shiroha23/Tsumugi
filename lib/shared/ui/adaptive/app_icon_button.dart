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
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: IconButton(icon: icon, onPressed: onPressed),
    ),
  );
}
