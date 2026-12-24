part of 'adaptive.dart';

/// 图标按钮的外观，只影响安卓（android.md §4.1）。
enum AppIconButtonVariant {
  /// 顶栏等处的标准按钮：图标 24。
  standard,

  /// 列表行尾：图标 20。
  small,

  /// 色调圆形 40，图标 20。
  tonal,

  /// 色调圆形 48，图标 20。
  tonalLarge,

  /// 色调方形 56，圆角 16，图标 24。
  tonalSquare,
}

/// Exposes the action name as a label and shows the same text on hover.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.variant = AppIconButtonVariant.standard,
  });

  final String label;
  final Widget icon;
  final VoidCallback? onPressed;
  final AppIconButtonVariant variant;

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
      final square = variant == AppIconButtonVariant.tonalSquare;
      final glyph = Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Semantics(label: label, child: AppIcons.widget(context, icon)),
      );
      return _ButtonMotion(
        rest: square ? _rounded(16) : const StadiumBorder(),
        pressed: _rounded(square ? 12 : 8),
        builder: (states, motion) {
          final style = motion.copyWith(
            sizeVariant: square
                ? ButtonSizeVariant.medium
                : ButtonSizeVariant.small,
            iconSize: WidgetStatePropertyAll(
              square || variant == AppIconButtonVariant.standard ? 24 : 20,
            ),
            minimumSize: variant == AppIconButtonVariant.tonalLarge
                ? const WidgetStatePropertyAll(Size.square(48))
                : null,
          );
          return switch (variant) {
            AppIconButtonVariant.standard ||
            AppIconButtonVariant.small => IconButton(
              statesController: states,
              style: style,
              onPressed: onPressed,
              icon: glyph,
            ),
            _ => IconButton.filledTonal(
              statesController: states,
              style: style,
              onPressed: onPressed,
              icon: glyph,
            ),
          };
        },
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
