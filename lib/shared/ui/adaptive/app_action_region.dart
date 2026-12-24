part of 'adaptive.dart';

/// Adds a keyboard focus outline and optional mouse context menu to a row or
/// card. Its child still owns the primary activation and traversal position.
class AppActionRegion extends StatefulWidget {
  const AppActionRegion({
    super.key,
    required this.child,
    this.onContextMenu,
    this.hoverOverlay,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
  });

  final Widget child;
  final void Function([Offset?])? onContextMenu;
  final Color? hoverOverlay;
  final BorderRadius borderRadius;

  @override
  State<AppActionRegion> createState() => _AppActionRegionState();
}

class _AppActionRegionState extends State<AppActionRegion> {
  bool _focused = false;
  bool _keyboard = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    final manager = FocusManager.instance;
    _keyboard = manager.highlightMode == FocusHighlightMode.traditional;
    manager.addHighlightModeListener(_updateHighlight);
  }

  void _updateHighlight(FocusHighlightMode mode) {
    setState(() => _keyboard = mode == FocusHighlightMode.traditional);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_updateHighlight);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final menu = widget.onContextMenu;
    final fluent = _fluent(context) && f.FluentTheme.maybeOf(context) != null;
    final focused = _focused && _keyboard;
    final content = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        color: _hovered ? widget.hoverOverlay : null,
        borderRadius: widget.borderRadius,
        // 安卓由子组件自己画焦点环（AppFocusRing、AppListTile）。
        border: focused && !fluent && !_material(context)
            ? Border.all(color: colors.focusColor, width: colors.focusWidth)
            : null,
      ),
      child: menu == null
          ? widget.child
          : GestureDetector(
              supportedDevices: _material(context)
                  ? null
                  : const {PointerDeviceKind.mouse},
              onLongPress: _material(context) ? menu : null,
              // 安卓：否则读屏会多停一个没有名字的可点区域；操作由子组件自己的语义提供。
              excludeFromSemantics: _material(context),
              behavior: HitTestBehavior.opaque,
              onSecondaryTapUp: (details) => menu(details.globalPosition),
              child: widget.child,
            ),
    );
    final region = Focus(
      canRequestFocus: false,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: fluent
          ? f.FocusBorder(
              focused: focused,
              renderOutside: false,
              child: content,
            )
          : content,
    );
    if (widget.hoverOverlay == null) return region;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: region,
    );
  }
}
