import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/foundation.dart';

/// Eyeballed value from Windows Home 11.
const kFlyoutMinConstraints = BoxConstraints(minWidth: 118);

/// The content of the flyout
///
/// See also:
///
///   * [FlyoutTarget], which the flyout is displayed attached to
///   * [FlyoutListTile], a list tile adapted to flyouts
class FlyoutContent extends StatelessWidget {
  /// Creates a flyout content
  const FlyoutContent({
    required this.child,
    super.key,
    this.color,
    this.shape,
    this.padding = const EdgeInsetsDirectional.all(18),
    this.shadowColor = Colors.black,
    this.elevation = 8.0,
    this.constraints = kFlyoutMinConstraints,
    this.useAcrylic = true,
  });

  /// The content of the flyout
  final Widget child;

  /// The background color of the box.
  ///
  /// An optional source-over overlay above the theme's Acrylic material.
  /// If null, no extra fill is applied. Opaque colors hide the translucency.
  final Color? color;

  /// The shape to fill the [color] of the box.
  final ShapeBorder? shape;

  /// Empty space to inscribe around the [child]
  ///
  /// Defaults to 8.0 on each side
  final EdgeInsetsGeometry padding;

  /// The color of the shadow. Not used if [elevation] is 0.0.
  ///
  /// Defaults to black.
  final Color shadowColor;

  /// The z-coordinate relative to the box at which to place this physical
  /// object.
  ///
  /// See also:
  ///
  ///  * [shadowColor], the color of the elevation shadow.
  final double elevation;

  /// Constraints to apply to the child.
  ///
  /// Defaults to [kFlyoutMinConstraints].
  final BoxConstraints constraints;

  /// Whether the background will be an [Acrylic].
  final bool useAcrylic;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ColorProperty('color', color))
      ..add(DiagnosticsProperty<ShapeBorder>('shape', shape))
      ..add(DiagnosticsProperty<EdgeInsetsGeometry>('padding', padding))
      ..add(
        ColorProperty('shadowColor', shadowColor, defaultValue: Colors.black),
      )
      ..add(DoubleProperty('elevation', elevation, defaultValue: 8.0))
      ..add(DiagnosticsProperty<BoxConstraints>('constraints', constraints))
      ..add(
        FlagProperty(
          'useAcrylic',
          value: useAcrylic,
          defaultValue: true,
          ifFalse: 'acrylic disabled',
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    assert(debugCheckHasFluentTheme(context));
    assert(debugCheckHasDirectionality(context));
    final theme = FluentTheme.of(context);
    final textDirection = Directionality.of(context);

    final resolvedShape =
        shape ??
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: theme.resources.surfaceStrokeColorFlyout),
        );

    final content = Acrylic(
      shape: resolvedShape,
      // Flyout presenters use the explicit transient brush resource, not
      // Acrylic's backwards-compatible automatic luminosity calculation.
      luminosityAlpha: theme.acrylicLuminosityOpacity,
      child: Container(
        constraints: constraints,
        color: color,
        // ShapeDecoration previously supplied this border inset implicitly.
        padding: padding.add(resolvedShape.dimensions),
        child: DefaultTextStyle.merge(
          style: theme.typography.body,
          child: child,
        ),
      ),
    );

    final result = useAcrylic ? content : DisableAcrylic(child: content);

    if (elevation > 0.0) {
      return CustomPaint(
        painter: _FlyoutShadowPainter(
          shape: resolvedShape,
          elevation: elevation,
          shadowColor: shadowColor,
          textDirection: textDirection,
        ),
        child: result,
      );
    }

    return result;
  }
}

class _FlyoutShadowPainter extends CustomPainter {
  const _FlyoutShadowPainter({
    required this.shape,
    required this.elevation,
    required this.shadowColor,
    required this.textDirection,
  });

  final ShapeBorder shape;
  final double elevation;
  final Color shadowColor;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final path = shape.getOuterPath(rect, textDirection: textDirection);
    final extent = math.max(64.0, elevation * 8);
    // Tsumugi patch: Acrylic's BackdropFilter samples beneath the surface, so draw the shadow only outside it.
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect.inflate(extent))
        ..addPath(path, Offset.zero),
    );
    canvas.drawShadow(path, shadowColor, elevation, true);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlyoutShadowPainter oldDelegate) =>
      shape != oldDelegate.shape ||
      elevation != oldDelegate.elevation ||
      shadowColor != oldDelegate.shadowColor ||
      textDirection != oldDelegate.textDirection;
}

/// A tile that is used inside of [FlyoutContent].
///
/// See also:
///
///  * [FlyoutTarget], which the flyout is displayed attached to
///  * [FlyoutContent], the content of the flyout
class FlyoutListTile extends StatelessWidget {
  /// Creates a flyout list tile.
  const FlyoutListTile({
    required this.text,
    super.key,
    this.onPressed,
    this.onLongPress,
    this.tooltip,
    this.icon,
    this.trailing,
    this.focusNode,
    this.autofocus = false,
    this.semanticLabel,
    this.margin = const EdgeInsetsDirectional.only(bottom: 5),
    this.selected = false,
    this.showSelectedIndicator = true,
  });

  /// Called when the tile is tapped or otherwise activated.
  final VoidCallback? onPressed;

  /// Called when the tile is long-pressed.
  final VoidCallback? onLongPress;

  /// The tile tooltip text
  final String? tooltip;

  /// The leading widget.
  ///
  /// Usually an [Icon]
  final Widget? icon;

  /// The title widget.
  ///
  /// Usually a [Text]
  final Widget text;

  /// The leading widget.
  final Widget? trailing;

  /// {@macro flutter.widgets.Focus.focusNode}
  final FocusNode? focusNode;

  /// {@macro flutter.widgets.Focus.autofocus}
  final bool autofocus;

  /// {@macro fluent_ui.controls.inputs.HoverButton.semanticLabel}
  final String? semanticLabel;

  /// The margin around the tile.
  final EdgeInsetsGeometry margin;

  /// Whether this tile is currently selected.
  final bool selected;

  /// Whether to show the selection indicator when [selected] is true.
  final bool showSelectedIndicator;

  /// Whether this tile is enabled.
  bool get isEnabled => onPressed != null;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ObjectFlagProperty.has('onPressed', onPressed))
      ..add(ObjectFlagProperty.has('onLongPress', onLongPress))
      ..add(ObjectFlagProperty.has('icon', icon))
      ..add(ObjectFlagProperty.has('trailing', trailing))
      ..add(ObjectFlagProperty.has('focusNode', focusNode))
      ..add(
        FlagProperty(
          'autofocus',
          value: autofocus,
          defaultValue: false,
          ifTrue: 'autofocus',
        ),
      )
      ..add(
        FlagProperty(
          'selected',
          value: selected,
          defaultValue: false,
          ifTrue: 'selected',
        ),
      )
      ..add(
        FlagProperty(
          'showSelectedIndicator',
          value: showSelectedIndicator,
          defaultValue: true,
          ifFalse: 'selection indicator hidden',
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    assert(debugCheckHasFluentTheme(context));

    return HoverButton(
      key: key,
      onPressed: onPressed,
      onLongPress: onLongPress,
      focusNode: focusNode,
      autofocus: autofocus,
      semanticLabel: semanticLabel,
      builder: (context, states) {
        final theme = FluentTheme.of(context);
        final radius = BorderRadius.circular(4);

        if (selected) {
          states = {WidgetState.hovered};
        }

        // Tsumugi patch: a pressed WinUI menu item keeps its text color.
        final foregroundColor = states.isDisabled
            ? theme.resources.textFillColorDisabled
            : theme.resources.textFillColorPrimary;

        Widget content = Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                color: ButtonThemeData.uncheckedInputColor(
                  theme,
                  states,
                  transparentWhenNone: true,
                ),
                borderRadius: radius,
              ),
              padding: const EdgeInsetsDirectional.only(
                // Tsumugi patch: MenuFlyoutItemThemePaddingNarrow, the padding
                // WinUI uses for a menu opened with the mouse.
                top: 4,
                bottom: 5,
                start: 11,
                end: 11,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null)
                    Padding(
                      // Tsumugi patch: WinUI places the text 28 from the icon.
                      padding: const EdgeInsetsDirectional.only(end: 12),
                      child: IconTheme.merge(
                        data: IconThemeData(size: 16, color: foregroundColor),
                        child: icon!,
                      ),
                    ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        end: trailing == null ? 0 : 10,
                      ),
                      child: DefaultTextStyle.merge(
                        style: TextStyle(fontSize: 14, color: foregroundColor),
                        child: text,
                      ),
                    ),
                  ),
                  if (trailing != null)
                    DefaultTextStyle.merge(
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.resources.controlStrokeColorDefault,
                        height: 0.7,
                      ),
                      child: trailing!,
                    ),
                ],
              ),
            ),
            if (selected && showSelectedIndicator)
              PositionedDirectional(
                top: 0,
                bottom: 0,
                child: Container(
                  margin: const EdgeInsetsDirectional.symmetric(vertical: 6),
                  width: 2.5,
                  decoration: BoxDecoration(
                    color: theme.accentColor.defaultBrushFor(theme.brightness),
                    borderRadius: BorderRadius.circular(100),
                  ),
                ),
              ),
          ],
        );

        if (tooltip != null) {
          content = Tooltip(message: tooltip, child: content);
        }

        return Padding(
          padding: margin,
          child: FocusBorder(
            focused: states.isFocused,
            renderOutside: true,
            style: FocusThemeData(borderRadius: radius),
            child: content,
          ),
        );
      },
    );
  }
}
