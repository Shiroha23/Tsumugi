import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'fluent_page_motion.dart';

const _handoff = 150;
const _duration = 450;

typedef _Pose = ({double opacity, double x});

/// Slides the content beneath a Fluent selector bar when its selection changes.
class FluentSelectorTransition extends StatefulWidget {
  const FluentSelectorTransition({
    super.key,
    required this.index,
    this.selection,
    required this.child,
  }) : _sliver = false;

  /// For content in a vertical viewport below stationary header slivers.
  const FluentSelectorTransition.sliver({
    super.key,
    required this.index,
    this.selection,
    required Widget sliver,
  }) : child = sliver,
       _sliver = true;

  /// The current position in the selector, or null when the selector is hidden.
  final int? index;

  /// Optional stable identity when the list of selector items can change.
  final Object? selection;
  final Widget child;
  final bool _sliver;

  @override
  State<FluentSelectorTransition> createState() =>
      _FluentSelectorTransitionState();
}

class _FluentSelectorTransitionState extends State<FluentSelectorTransition>
    with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final AnimationController _clock =
      AnimationController(
        vsync: this,
        value: 1,
        animationBehavior: AnimationBehavior.preserve,
      )..addListener(() {
        if (_clock.value == 1) _clearSnapshot();
      });

  ui.Image? _snapshot;
  Size _snapshotSize = Size.zero;
  bool _reduced = false;
  double _direction = 1;

  @override
  void didUpdateWidget(FluentSelectorTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.index;
    final next = widget.index;
    if (next == null || previous == null) {
      _clock.value = 1;
      return;
    }
    if ((widget.selection ?? next) == (oldWidget.selection ?? previous) ||
        next == previous) {
      return;
    }

    // Use the last painted frame, including any unfinished transition. The
    // live content keeps its element tree and scroll positions.
    final render = _boundary.currentContext?.findRenderObject();
    final layer = switch (render) {
      _RenderSelectorBox() => render.snapshotLayer,
      _RenderSelectorSliver() => render.snapshotLayer,
      _ => null,
    };
    final bounds = render?.paintBounds ?? Rect.zero;
    _clearSnapshot();
    if (layer is! OffsetLayer ||
        bounds.isEmpty ||
        !layer.supportsRasterization()) {
      _clock.value = 1;
      return;
    }
    _snapshot = layer.toImageSync(
      bounds,
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    _snapshotSize = bounds.size;
    _direction = next > previous ? 1 : -1;
    _reduced = MediaQuery.disableAnimationsOf(context);
    _clock.duration = Duration(
      milliseconds: _reduced ? FluentPageMotion.reducedMilliseconds : _duration,
    );
    _clock.forward(from: 0);
  }

  void _clearSnapshot() {
    // The previous render tree may still refer to this image until it updates.
    final image = _snapshot;
    _snapshot = null;
    if (image != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => image.dispose());
    }
  }

  _Pose _pose({required bool entering}) {
    if (_snapshot == null) return (opacity: entering ? 1 : 0, x: 0);
    final value = _clock.value;
    if (_reduced) return (opacity: entering ? value : 1 - value, x: 0);
    final elapsed = value * _duration;
    if (entering) {
      final t = ((elapsed - _handoff) / (_duration - _handoff)).clamp(0.0, 1.0);
      return (
        opacity: elapsed < _handoff ? 0 : 1,
        x: _direction * 200 * (1 - const Cubic(.1, .9, .2, 1).transform(t)),
      );
    }
    final t = (elapsed / _handoff).clamp(0.0, 1.0);
    return (
      opacity: elapsed < _handoff ? 1 : 0,
      x: -_direction * 150 * const Cubic(.7, 0, 1, .5).transform(t),
    );
  }

  @override
  void dispose() {
    _clearSnapshot();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    child: widget.child,
    builder: (context, child) {
      final entering = _pose(entering: true);
      final exiting = _pose(entering: false);
      final hidden = entering.opacity == 0;
      if (widget._sliver) {
        return _SelectorSliver(
          key: _boundary,
          entering: entering,
          exiting: exiting,
          snapshot: _snapshot,
          snapshotSize: _snapshotSize,
          child: ExcludeFocus(excluding: hidden, child: child!),
        );
      }
      return _SelectorBox(
        key: _boundary,
        child: ClipRect(
          clipBehavior: _snapshot == null ? Clip.none : Clip.hardEdge,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              IgnorePointer(
                ignoring: hidden,
                child: ExcludeFocus(
                  excluding: hidden,
                  child: Opacity(
                    opacity: entering.opacity,
                    child: Transform.translate(
                      offset: Offset(entering.x, 0),
                      child: child,
                    ),
                  ),
                ),
              ),
              if (_snapshot case final snapshot?)
                Positioned(
                  top: 0,
                  left: 0,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: exiting.opacity,
                      child: Transform.translate(
                        offset: Offset(exiting.x, 0),
                        child: RawImage(
                          image: snapshot,
                          width: _snapshotSize.width,
                          height: _snapshotSize.height,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _SelectorBox extends RepaintBoundary {
  const _SelectorBox({super.key, required super.child});

  @override
  _RenderSelectorBox createRenderObject(BuildContext context) =>
      _RenderSelectorBox();
}

class _RenderSelectorBox extends RenderRepaintBoundary {
  OffsetLayer? get snapshotLayer => layer as OffsetLayer?;
}

class _SelectorSliver extends SingleChildRenderObjectWidget {
  const _SelectorSliver({
    super.key,
    required this.entering,
    required this.exiting,
    required this.snapshot,
    required this.snapshotSize,
    required Widget super.child,
  });

  final _Pose entering;
  final _Pose exiting;
  final ui.Image? snapshot;
  final Size snapshotSize;

  @override
  _RenderSelectorSliver createRenderObject(BuildContext context) =>
      _RenderSelectorSliver()..update(this);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSelectorSliver renderObject,
  ) => renderObject.update(this);
}

class _RenderSelectorSliver extends RenderProxySliver {
  _Pose _entering = (opacity: 1, x: 0);
  _Pose _exiting = (opacity: 0, x: 0);
  ui.Image? _snapshot;
  Size _snapshotSize = Size.zero;

  @override
  bool get isRepaintBoundary => true;

  OffsetLayer? get snapshotLayer => layer as OffsetLayer?;

  void update(_SelectorSliver widget) {
    if (_entering == widget.entering &&
        _exiting == widget.exiting &&
        _snapshot == widget.snapshot) {
      return;
    }
    if ((_exiting.opacity == 0) != (widget.exiting.opacity == 0) ||
        _snapshotSize != widget.snapshotSize) {
      markNeedsLayout();
    }
    if ((_entering.opacity == 0) != (widget.entering.opacity == 0)) {
      markNeedsSemanticsUpdate();
    }
    _entering = widget.entering;
    _exiting = widget.exiting;
    _snapshot = widget.snapshot;
    _snapshotSize = widget.snapshotSize;
    markNeedsPaint();
  }

  @override
  void performLayout() {
    super.performLayout();
    final live = geometry!;
    if (_exiting.opacity == 0 || live.scrollOffsetCorrection != null) return;
    // Reserve paint space for the previous frame without changing scroll extent.
    final extent = math.min(
      _snapshotSize.height,
      constraints.remainingPaintExtent - live.paintOrigin,
    );
    if (extent > live.paintExtent) {
      geometry = live.copyWith(
        paintExtent: extent,
        maxPaintExtent: math.max(live.maxPaintExtent, extent),
        visible: true,
        hasVisualOverflow: true,
      );
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_snapshot == null) {
      super.paint(context, offset);
      return;
    }
    context.pushClipRect(needsCompositing, offset, paintBounds, (
      context,
      offset,
    ) {
      if (_exiting.opacity > 0) {
        final image = _snapshot!;
        context.canvas.drawImageRect(
          image,
          Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
          (offset + Offset(_exiting.x, 0)) & _snapshotSize,
          Paint()
            ..color = Color.from(
              alpha: _exiting.opacity,
              red: 1,
              green: 1,
              blue: 1,
            )
            ..filterQuality = FilterQuality.low,
        );
      }
      if (_entering.opacity == 0 || !child!.geometry!.visible) return;
      final shifted = offset + Offset(_entering.x, 0);
      if (_entering.opacity == 1) {
        super.paint(context, shifted);
      } else {
        context.pushOpacity(
          shifted,
          (_entering.opacity * 255).round(),
          super.paint,
        );
      }
    });
  }

  @override
  void applyPaintTransform(RenderSliver child, Matrix4 transform) {
    transform.translateByDouble(_entering.x, 0, 0, 1);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_entering.opacity > 0) super.visitChildrenForSemantics(visitor);
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final x = crossAxisPosition - _entering.x;
    if (_entering.opacity == 0 || x < 0 || x >= constraints.crossAxisExtent) {
      return false;
    }
    return result.addWithAxisOffset(
      paintOffset: Offset(_entering.x, 0),
      mainAxisOffset: 0,
      crossAxisOffset: _entering.x,
      mainAxisPosition: mainAxisPosition,
      crossAxisPosition: crossAxisPosition,
      hitTest: super.hitTestChildren,
    );
  }
}
