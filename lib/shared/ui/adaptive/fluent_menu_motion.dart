part of 'adaptive.dart';

Future<T?> _showFluentMenu<T>(
  f.FlyoutController controller,
  BuildContext context,
  RelativeRect anchor,
  WidgetBuilder builder,
) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  // FlyoutController uses Flutter's default, which runs at 5% of the
  // configured duration when the platform disables animations.
  final fade = SemanticsBinding.instance.disableAnimations
      ? fluentControlFadeDuration * 20
      : fluentControlFadeDuration;
  // Keep the route's outer opacity at 1 while the menu reveals itself.
  // The route supplies the linear exit fade.
  return controller.showFlyout<T>(
    builder: builder,
    placementMode: anchor.top >= anchor.bottom
        ? f.FlyoutPlacementMode.topCenter
        : f.FlyoutPlacementMode.bottomCenter,
    transitionDuration: reduce ? fade : Duration.zero,
    reverseTransitionDuration: fade,
    transitionCurve: Curves.linear,
    transitionBuilder: (context, _, placement, child) {
      if (reduce) return child;
      final animation = ModalRoute.of(context)!.animation!;
      final opensUp = switch (placement) {
        f.FlyoutPlacementMode.topCenter ||
        f.FlyoutPlacementMode.topLeft ||
        f.FlyoutPlacementMode.topRight => true,
        _ => false,
      };
      return _FluentMenuReveal(
        animation: animation,
        opensUp: opensUp,
        child: child,
      );
    },
  );
}

class _FluentMenuReveal extends StatefulWidget {
  const _FluentMenuReveal({
    required this.animation,
    required this.opensUp,
    required this.child,
  });

  final Animation<double> animation;
  final bool opensUp;
  final Widget child;

  @override
  State<_FluentMenuReveal> createState() => _FluentMenuRevealState();
}

class _FluentMenuRevealState extends State<_FluentMenuReveal>
    with SingleTickerProviderStateMixin {
  late final _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  )..forward();

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_onRouteStatus);
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse) _reveal.stop();
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onRouteStatus);
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _reveal,
    child: widget.child,
    builder: (context, child) => _FluentMenuFrame(
      progress: fluentControlEntranceCurve.transform(_reveal.value),
      opensUp: widget.opensUp,
      child: child!,
    ),
  );
}

class _FluentMenuFrame extends InheritedWidget {
  const _FluentMenuFrame({
    required this.progress,
    required this.opensUp,
    required super.child,
  });

  final double progress;
  final bool opensUp;

  @override
  bool updateShouldNotify(_FluentMenuFrame oldWidget) =>
      progress != oldWidget.progress || opensUp != oldWidget.opensUp;
}

class _FluentMenuSurface extends StatelessWidget {
  const _FluentMenuSurface({required this.items});

  final List<f.MenuFlyoutItemBase> items;

  @override
  Widget build(BuildContext context) {
    final frame = context
        .dependOnInheritedWidgetOfExactType<_FluentMenuFrame>();
    final progress = frame?.progress ?? 1.0;
    final opensUp = frame?.opensUp ?? false;
    final shape = _FluentMenuShape(
      verticalScale: .5 + .5 * progress,
      opensUp: opensUp,
      side: BorderSide(
        color: f.FluentTheme.of(context).resources.surfaceStrokeColorFlyout,
      ),
    );
    // The list moves inside the Acrylic clip while its border scales around
    // the anchored edge.
    final fraction = (opensUp ? .5 : -.5) * (1 - progress);
    return PhysicalShape(
      clipper: ShapeBorderClipper(shape: shape),
      color: Colors.transparent,
      elevation: 8,
      child: f.MenuFlyout(
        elevation: 0,
        shape: shape,
        itemMargin: EdgeInsets.zero,
        items: [
          f.MenuFlyoutItemBuilder(
            builder: (context) => _MenuContentTranslation(
              fraction: fraction,
              surface: context
                  .findAncestorRenderObjectOfType<RenderPhysicalShape>()!,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in items)
                    Padding(
                      padding: f.kDefaultMenuItemMargin,
                      child: item.build(context),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// A scrollable menu's content can be taller than the presenter. Use the
// actual clipped menu height when calculating the translation.
class _MenuContentTranslation extends SingleChildRenderObjectWidget {
  const _MenuContentTranslation({
    required this.fraction,
    required this.surface,
    required super.child,
  });

  final double fraction;
  final RenderPhysicalShape surface;

  @override
  _RenderMenuContentTranslation createRenderObject(BuildContext context) =>
      _RenderMenuContentTranslation(surface, Offset(0, fraction));

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMenuContentTranslation renderObject,
  ) {
    renderObject.translation = Offset(0, fraction);
  }
}

class _RenderMenuContentTranslation extends RenderFractionalTranslation {
  _RenderMenuContentTranslation(this._surface, Offset offset)
    : super(translation: offset);

  final RenderPhysicalShape _surface;

  @override
  Offset get translation {
    if (!hasSize || size.height == 0 || !_surface.hasSize) return Offset.zero;
    return Offset(0, super.translation.dy * _surface.size.height / size.height);
  }
}

class _FluentMenuShape extends RoundedRectangleBorder {
  const _FluentMenuShape({
    required this.verticalScale,
    required this.opensUp,
    required super.side,
  }) : super(borderRadius: const BorderRadius.all(Radius.circular(8)));

  final double verticalScale;
  final bool opensUp;

  double _origin(Rect rect) => opensUp ? rect.bottom : rect.top;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final origin = _origin(rect);
    final transform = Matrix4.identity()
      ..translateByDouble(0, origin * (1 - verticalScale), 0, 1)
      ..scaleByDouble(1, verticalScale, 1, 1);
    return super
        .getOuterPath(rect, textDirection: textDirection)
        .transform(transform.storage);
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    canvas.save();
    canvas.translate(0, _origin(rect) * (1 - verticalScale));
    canvas.scale(1, verticalScale);
    super.paint(canvas, rect, textDirection: textDirection);
    canvas.restore();
  }

  @override
  bool operator ==(Object other) =>
      other is _FluentMenuShape &&
      side == other.side &&
      verticalScale == other.verticalScale &&
      opensUp == other.opensUp;

  @override
  int get hashCode => Object.hash(side, verticalScale, opensUp);
}
