import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// {@macro flutter.widgets.Scrollbar}
class Scrollbar extends RawScrollbar {
  /// Creates a windows-styled scrollbar that wraps the given [child].
  ///
  /// The [child], or a descendant of the [child], should be a source of
  /// [ScrollNotification] notifications, typically a [Scrollable] widget.
  ///
  /// The [child], [fadeDuration], [pressDuration], and [timeToFade] arguments
  /// must not be null.
  const Scrollbar({
    required super.child,
    super.key,
    super.controller,
    // Tsumugi patch: reveal the indicator on scroll or mouse hover.
    super.thumbVisibility = false,
    this.style,
    // Tsumugi patch: WinUI ScrollBarOpacityChangeDuration and
    // ScrollViewerSeparatorContractDelay.
    super.fadeDuration = const Duration(milliseconds: 83),
    super.timeToFade = const Duration(seconds: 2),
    super.interactive,
    super.notificationPredicate,
    super.scrollbarOrientation,
    super.pressDuration,
    super.minOverscrollLength,
  });

  /// The style applied to the scroll bar. If non-null, it's mescled
  /// with [FluentThemeData.scrollbarThemeData]
  final ScrollbarThemeData? style;

  @override
  RawScrollbarState<Scrollbar> createState() => _ScrollbarState();
}

// Tsumugi patch: the state follows WinUI ScrollBar_themeresources.xaml. The bar
// expands 0.4 s after the pointer reaches it and contracts 0.5 s after it
// leaves; the track and the arrow buttons fade in 83 ms while the thumb widens.
class _ScrollbarState extends RawScrollbarState<Scrollbar> {
  /// ScrollBarSize: the width of the expanded bar and of each arrow button.
  static const _barSize = 12.0;
  static const _expandDelay = Duration(milliseconds: 400);
  static const _trackFade = Duration(milliseconds: 83);
  static const _thumbCurve = Cubic(0, 0, 0, 1);

  /// ScrollViewerLineDelta, and the RepeatButton delay and interval.
  static const _lineDelta = 16.0;
  static const _repeatDelay = Duration(milliseconds: 500);
  static const _repeatInterval = Duration(milliseconds: 50);

  late AnimationController _expand;
  late ScrollbarThemeData _scrollbarTheme;
  Timer? _expandTimer;
  Timer? _repeatTimer;
  bool _dragIsActive = false;
  bool _pointerOverBar = false;

  /// The arrow under the pointer and the pressed one: -1 is the leading arrow.
  final _hoveredArrow = ValueNotifier<int?>(null);
  final _pressedArrow = ValueNotifier<int?>(null);

  @override
  void initState() {
    super.initState();
    _expand = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 167),
    )..addListener(updateScrollbarPainter);
  }

  @override
  void didChangeDependencies() {
    assert(debugCheckHasFluentTheme(context));
    _scrollbarTheme = ScrollbarTheme.of(context).merge(widget.style);
    _expand.duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _scrollbarTheme.expandContractAnimationDuration ?? Duration.zero;
    super.didChangeDependencies();
  }

  bool get _contracting =>
      _expand.status == AnimationStatus.reverse ||
      _expand.status == AnimationStatus.dismissed;

  /// Both storyboards run their own ease-out instead of reversing each other.
  double get _thumbProgress => _contracting
      ? 1 - _thumbCurve.transform(1 - _expand.value)
      : _thumbCurve.transform(_expand.value);

  double get _trackOpacity {
    final total = (_expand.duration ?? Duration.zero).inMicroseconds;
    final scale = total / _trackFade.inMicroseconds;
    return _contracting
        ? 1 - ((1 - _expand.value) * scale).clamp(0.0, 1.0)
        : (_expand.value * scale).clamp(0.0, 1.0);
  }

  @override
  void updateScrollbarPainter() {
    assert(debugCheckHasDirectionality(context));
    assert(debugCheckHasMediaQuery(context));
    final direction = Directionality.of(context);
    final t = _thumbProgress;
    final track = _scrollbarTheme.backgroundColor ?? Colors.transparent;
    scrollbarPainter
      ..color =
          (_dragIsActive ? _scrollbarTheme.scrollbarPressingColor : null) ??
          _scrollbarTheme.scrollbarColor ??
          Colors.transparent
      ..trackColor = track.withValues(alpha: track.a * _trackOpacity)
      ..trackBorderColor =
          Color.lerp(
            _scrollbarTheme.trackBorderColor,
            _scrollbarTheme.hoveringTrackBorderColor,
            t,
          ) ??
          Colors.transparent
      ..trackRadius = const Radius.circular(6)
      ..textDirection = direction
      ..thickness = lerpDouble(
        _scrollbarTheme.thickness ?? 2.0,
        _scrollbarTheme.hoveringThickness ?? 6.0,
        t,
      )!
      ..radius = _expand.isDismissed
          ? _scrollbarTheme.radius
          : _scrollbarTheme.hoveringRadius
      ..crossAxisMargin = lerpDouble(
        _scrollbarTheme.crossAxisMargin ?? 0.0,
        _scrollbarTheme.hoveringCrossAxisMargin ?? 0.0,
        t,
      )!
      ..mainAxisMargin = lerpDouble(
        _scrollbarTheme.mainAxisMargin ?? 0.0,
        _scrollbarTheme.hoveringMainAxisMargin ?? 0.0,
        t,
      )!
      ..minLength = _scrollbarTheme.minThumbLength ?? 48.0
      ..minOverscrollLength =
          widget.minOverscrollLength ?? _scrollbarTheme.minThumbLength ?? 48.0
      ..padding =
          EdgeInsets.lerp(
            _scrollbarTheme.padding?.resolve(direction) ?? EdgeInsets.zero,
            _scrollbarTheme.hoveringPadding?.resolve(direction) ??
                EdgeInsets.zero,
            t,
          )! +
          MediaQuery.viewPaddingOf(context);
  }

  ScrollbarOrientation? get _orientation =>
      widget.scrollbarOrientation ??
      switch (getScrollbarDirection()) {
        null => null,
        Axis.horizontal => ScrollbarOrientation.bottom,
        Axis.vertical =>
          Directionality.of(context) == TextDirection.ltr
              ? ScrollbarOrientation.right
              : ScrollbarOrientation.left,
      };

  /// The strip of the expanded bar, in this widget's coordinates.
  Rect? get _barRect {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final view = MediaQuery.viewPaddingOf(
      context,
    ).deflateRect(Offset.zero & box.size);
    return switch (_orientation) {
      null => null,
      ScrollbarOrientation.left => Rect.fromLTWH(
        view.left,
        view.top,
        _barSize,
        view.height,
      ),
      ScrollbarOrientation.right => Rect.fromLTWH(
        view.right - _barSize,
        view.top,
        _barSize,
        view.height,
      ),
      ScrollbarOrientation.top => Rect.fromLTWH(
        view.left,
        view.top,
        view.width,
        _barSize,
      ),
      ScrollbarOrientation.bottom => Rect.fromLTWH(
        view.left,
        view.bottom - _barSize,
        view.width,
        _barSize,
      ),
    };
  }

  Offset _toLocal(Offset global) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(global);

  /// -1 and 1 for the leading and trailing arrow button.
  int? _arrowAt(Offset local) {
    final bar = _barRect;
    if (bar == null || !bar.contains(local)) return null;
    final vertical = getScrollbarDirection() == Axis.vertical;
    final leading = vertical ? local.dy - bar.top : local.dx - bar.left;
    final trailing = vertical ? bar.bottom - local.dy : bar.right - local.dx;
    return leading < _barSize
        ? -1
        : trailing <= _barSize
        ? 1
        : null;
  }

  @override
  bool isPointerOverScrollbar(
    Offset position,
    PointerDeviceKind kind, {
    bool forHover = false,
  }) {
    final bar = _barRect;
    if (bar == null || !bar.contains(_toLocal(position))) return false;
    // The painted track is narrower than the bar while it is contracted.
    final center = (context.findRenderObject()! as RenderBox).localToGlobal(
      bar.center,
    );
    return super.isPointerOverScrollbar(center, kind, forHover: true);
  }

  @override
  void handleThumbPressStart(Offset localPosition) {
    super.handleThumbPressStart(localPosition);
    if (mounted) setState(() => _dragIsActive = true);
  }

  @override
  void handleThumbPressEnd(Offset localPosition, Velocity velocity) {
    super.handleThumbPressEnd(localPosition, velocity);
    if (!mounted) return;
    setState(() => _dragIsActive = false);
    if (!_pointerOverBar) _scheduleExpansion(false);
  }

  @override
  void handleHover(PointerHoverEvent event) {
    super.handleHover(event);
    final over = isPointerOverScrollbar(event.position, event.kind);
    if (!over) _revealIndicator(event);
    _hoveredArrow.value = over ? _arrowAt(_toLocal(event.position)) : null;
    _setPointerOverBar(over);
  }

  /// ScrollViewer.OnPointerMoved shows the indicator for mouse input.
  void _revealIndicator(PointerHoverEvent event) {
    final box = context.findRenderObject();
    final bar = _barRect;
    if (box is! RenderBox || bar == null) return;
    super.handleHover(
      PointerHoverEvent(
        kind: event.kind,
        position: box.localToGlobal(bar.center),
      ),
    );
    super.handleHoverExit(PointerExitEvent(kind: event.kind));
  }

  @override
  void handleHoverExit(PointerExitEvent event) {
    super.handleHoverExit(event);
    _hoveredArrow.value = null;
    _setPointerOverBar(false);
  }

  void _setPointerOverBar(bool value) {
    if (!mounted || _pointerOverBar == value) return;
    _pointerOverBar = value;
    _scheduleExpansion(value);
  }

  void _scheduleExpansion(bool expand) {
    _expandTimer?.cancel();
    final delay = expand
        ? _expandDelay
        : _scrollbarTheme.contractDelay ?? Duration.zero;
    _expandTimer = Timer(delay, () {
      if (!mounted) return;
      if (expand) {
        _expand.forward();
      } else if (!_dragIsActive) {
        _expand.reverse();
      }
    });
  }

  @override
  void handleTrackTapDown(TapDownDetails details) {
    if (_arrowAt(details.localPosition) == null) {
      super.handleTrackTapDown(details);
    }
  }

  void _pressArrow(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons != kPrimaryButton ||
        _expand.isDismissed) {
      return;
    }
    final arrow = _arrowAt(event.localPosition);
    if (arrow == null) return;
    _pressedArrow.value = arrow;
    _scrollLine(arrow);
    _repeatTimer?.cancel();
    _repeatTimer = Timer(_repeatDelay, () {
      _repeatTimer = Timer.periodic(_repeatInterval, (_) => _scrollLine(arrow));
    });
  }

  void _releaseArrow() {
    _repeatTimer?.cancel();
    _repeatTimer = null;
    _pressedArrow.value = null;
  }

  void _scrollLine(int arrow) {
    final controller =
        widget.controller ?? PrimaryScrollController.maybeOf(context);
    if (controller == null || controller.positions.length != 1) return;
    final position = controller.position;
    if (!position.physics.shouldAcceptUserOffset(position)) return;
    final delta = axisDirectionIsReversed(position.axisDirection)
        ? -arrow * _lineDelta
        : arrow * _lineDelta;
    position.jumpTo(
      (position.pixels + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
  }

  Widget _arrow(int arrow, Rect bar) {
    final vertical = getScrollbarDirection() == Axis.vertical;
    final leading = arrow < 0;
    return Positioned.fromRect(
      rect: vertical
          ? Rect.fromLTWH(
              bar.left,
              leading ? bar.top : bar.bottom - _barSize,
              _barSize,
              _barSize,
            )
          : Rect.fromLTWH(
              leading ? bar.left : bar.right - _barSize,
              bar.top,
              _barSize,
              _barSize,
            ),
      child: Padding(
        // ScrollBarVerticalDecreaseMargin 0,4,0,0 and its counterparts.
        padding: vertical
            ? EdgeInsets.only(top: leading ? 4 : 0, bottom: leading ? 0 : 4)
            : EdgeInsets.only(left: leading ? 4 : 0, right: leading ? 0 : 4),
        child: ListenableBuilder(
          listenable: Listenable.merge([_hoveredArrow, _pressedArrow]),
          builder: (context, _) {
            final pressed = _pressedArrow.value == arrow;
            return Transform.scale(
              scale: pressed ? .875 : 1,
              child: Icon(
                vertical
                    ? leading
                          ? WindowsIcons.caret_up_solid8
                          : WindowsIcons.caret_down_solid8
                    : leading
                    ? WindowsIcons.caret_left_solid8
                    : WindowsIcons.caret_right_solid8,
                size: 8,
                color: pressed || _hoveredArrow.value == arrow
                    ? FluentTheme.of(context).resources.textFillColorSecondary
                    : _scrollbarTheme.scrollbarColor,
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _pressArrow,
      onPointerUp: (_) => _releaseArrow(),
      onPointerCancel: (_) => _releaseArrow(),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          super.build(context),
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: AnimatedBuilder(
                  animation: _expand,
                  builder: (context, _) {
                    final bar = _expand.isDismissed ? null : _barRect;
                    if (bar == null) return const SizedBox.shrink();
                    return FadeTransition(
                      opacity: scrollbarPainter.fadeoutOpacityAnimation,
                      child: Opacity(
                        opacity: _trackOpacity,
                        child: Stack(
                          children: [_arrow(-1, bar), _arrow(1, bar)],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _expandTimer?.cancel();
    _repeatTimer?.cancel();
    _hoveredArrow.dispose();
    _pressedArrow.dispose();
    _expand.dispose();
    super.dispose();
  }
}

/// An inherited widget that defines the configuration for
/// [Scrollbar]s in this widget's subtree.
///
/// Values specified here are used for [Scrollbar] properties that are not
/// given an explicit non-null value.
class ScrollbarTheme extends InheritedTheme {
  /// Creates a theme that controls how descendant [Scrollbar]s should look like.
  const ScrollbarTheme({required this.data, required super.child, super.key});

  /// The properties for descendant [Scrollbar] widgets.
  final ScrollbarThemeData data;

  /// Creates a theme that merges the nearest [ScrollbarTheme] with [data].
  static Widget merge({
    required ScrollbarThemeData data,
    required Widget child,
    Key? key,
  }) {
    return Builder(
      builder: (context) {
        return ScrollbarTheme(
          key: key,
          data: ScrollbarTheme.of(context).merge(data),
          child: child,
        );
      },
    );
  }

  /// Returns the closest [ScrollbarThemeData] which encloses the given context.
  ///
  /// Resolution order:
  /// 1. Defaults from [ScrollbarThemeData.standard]
  /// 2. Global theme from [FluentThemeData.scrollbarTheme]
  /// 3. Local [ScrollbarTheme] ancestor
  ///
  /// Typical usage is as follows:
  ///
  /// ```dart
  /// ScrollbarThemeData theme = ScrollbarTheme.of(context);
  /// ```
  static ScrollbarThemeData of(BuildContext context) {
    assert(debugCheckHasFluentTheme(context));
    final theme = FluentTheme.of(context);
    final inheritedTheme = context
        .dependOnInheritedWidgetOfExactType<ScrollbarTheme>();
    return ScrollbarThemeData.standard(
      theme,
    ).merge(theme.scrollbarTheme).merge(inheritedTheme?.data);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty<ScrollbarThemeData>('data', data));
  }

  @override
  Widget wrap(BuildContext context, Widget child) {
    return ScrollbarTheme(data: data, child: child);
  }

  @override
  bool updateShouldNotify(ScrollbarTheme oldWidget) => data != oldWidget.data;
}

@immutable
/// Theme data for [Scrollbar] widgets.
class ScrollbarThemeData with Diagnosticable {
  /// Thickness of the scrollbar in its cross-axis in logical
  /// pixels. If null, `2.0` is used
  final double? thickness;

  /// Thickness of the scrollbar in its cross-axis in logical
  /// pixels when the user is hovering or pressing it. If null,
  /// `16.0` is used
  final double? hoveringThickness;

  /// The background color of the scrollbar when the user is
  /// hovering or pressing it. If null, `Color(0xFFf8f8f8)` is
  /// used for light theme and `Color(0xFF292929)` is used for
  /// dark theme.
  final Color? backgroundColor;

  /// The color of the scrollbar thumb on its default state. If
  /// null, `Color(0xFF898989)` is used for light theme and
  /// `Color(0xFFa0a0a0)` is used for dark theme.
  final Color? scrollbarColor;

  /// The color of the scrollbar thumb when the user is hovering
  /// or pressing it. If null, `const Color(0xFF898989)` is used
  /// for light theme and `Color(0xFFa0a0a0)` is used for dark
  /// theme by default.
  final Color? scrollbarPressingColor;

  /// The default radius of the scrollbar. Defaults to
  /// `Radius.circular(100.0)`
  final Radius? radius;

  /// The radius of the scrollbar when the user is hovering or
  /// pressing. Defaults to `Radius.circular(0.0)`
  final Radius? hoveringRadius;

  /// Distance from the scrollbar's start and end to the edge of
  /// the viewport in logical pixels. It affects the amount of
  /// available paint area. Defaults to `2.0`
  final double? mainAxisMargin;

  /// Distance from the scrollbar's start and end to the edge of
  /// the viewport in logical pixels. It affects the amount of
  /// available paint area. Defaults to `0.0`
  final double? hoveringMainAxisMargin;

  /// Distance from the scrollbar's side to the nearest edge in
  /// logical pixels. Defaults to `0.0`
  final double? crossAxisMargin;

  /// Distance from the scrollbar's side to the nearest edge in
  /// logical pixels when the user is hovering or pressing.
  /// Defaults to `2.0`
  final double? hoveringCrossAxisMargin;

  /// Sets the preferred smallest size the scrollbar can shrink
  /// to when the total scrollable extent is large, the current
  /// visible viewport is small, and the viewport is not overscrolled.
  /// Defaults to `48.0`
  final double? minThumbLength;

  /// [Color] of the track border. Defaults to [Colors.transparent]
  final Color? trackBorderColor;

  /// [Color] of the track border when the user is hovering or pressing.
  /// Defaults to [Colors.transparent]
  final Color? hoveringTrackBorderColor;

  /// The duration of the expand-contract animation.
  ///
  /// Defaults to 100 milliseconds
  final Duration? expandContractAnimationDuration;

  /// The duration of the expand-contract animation.
  ///
  /// Defaults to 500 milliseconds
  final Duration? contractDelay;

  /// The padding around the scrollbar thumb
  final EdgeInsetsGeometry? padding;

  /// The padding around the scrollbar thumb when hovering
  final EdgeInsetsGeometry? hoveringPadding;

  /// Creates a scrollbar theme data.
  const ScrollbarThemeData({
    this.thickness,
    this.hoveringThickness,
    this.backgroundColor,
    this.scrollbarColor,
    this.scrollbarPressingColor,
    this.radius,
    this.hoveringRadius,
    this.mainAxisMargin,
    this.hoveringMainAxisMargin,
    this.crossAxisMargin,
    this.hoveringCrossAxisMargin,
    this.minThumbLength,
    this.trackBorderColor,
    this.hoveringTrackBorderColor,
    this.padding,
    this.hoveringPadding,
    this.expandContractAnimationDuration,
    this.contractDelay,
  });

  /// Creates the standard [ScrollbarThemeData] based on the given [theme].
  factory ScrollbarThemeData.standard(FluentThemeData theme) {
    final brightness = theme.brightness;
    return ScrollbarThemeData(
      scrollbarColor: switch (brightness) {
        Brightness.light => const Color(0xFF898989),
        Brightness.dark => const Color(0xFFa0a0a0),
      },
      thickness: 2,
      hoveringThickness: 6,
      backgroundColor: switch (brightness) {
        Brightness.light => const Color(0xFFf8f8f8),
        Brightness.dark => const Color(0xFF292929),
      },
      radius: const Radius.circular(100),
      hoveringRadius: const Radius.circular(100),
      crossAxisMargin: 0,
      hoveringCrossAxisMargin: 3,
      mainAxisMargin: 0,
      hoveringMainAxisMargin: 0,
      minThumbLength: 48,
      trackBorderColor: Colors.transparent,
      hoveringTrackBorderColor: Colors.transparent,
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 4,
        vertical: 4,
      ),
      hoveringPadding: const EdgeInsetsDirectional.symmetric(vertical: 4),
      expandContractAnimationDuration: theme.fasterAnimationDuration,
      contractDelay: const Duration(milliseconds: 500),
    );
  }

  /// Linearly interpolates between two [ScrollbarThemeData] objects.
  ///
  /// {@macro fluent_ui.lerp.t}
  static ScrollbarThemeData lerp(
    ScrollbarThemeData? a,
    ScrollbarThemeData? b,
    double t,
  ) {
    return ScrollbarThemeData(
      backgroundColor: Color.lerp(a?.backgroundColor, b?.backgroundColor, t),
      scrollbarColor: Color.lerp(a?.scrollbarColor, b?.scrollbarColor, t),
      scrollbarPressingColor: Color.lerp(
        a?.scrollbarPressingColor,
        b?.scrollbarPressingColor,
        t,
      ),
      thickness: lerpDouble(a?.thickness, b?.thickness, t),
      hoveringThickness: lerpDouble(
        a?.hoveringThickness,
        b?.hoveringThickness,
        t,
      ),
      radius: Radius.lerp(a?.radius, b?.radius, t),
      hoveringRadius: Radius.lerp(a?.hoveringRadius, b?.hoveringRadius, t),
      crossAxisMargin: lerpDouble(a?.crossAxisMargin, b?.crossAxisMargin, t),
      hoveringCrossAxisMargin: lerpDouble(
        a?.hoveringCrossAxisMargin,
        b?.hoveringCrossAxisMargin,
        t,
      ),
      mainAxisMargin: lerpDouble(a?.mainAxisMargin, b?.mainAxisMargin, t),
      hoveringMainAxisMargin: lerpDouble(
        a?.hoveringMainAxisMargin,
        b?.hoveringMainAxisMargin,
        t,
      ),
      minThumbLength: lerpDouble(a?.minThumbLength, b?.minThumbLength, t),
      trackBorderColor: Color.lerp(a?.trackBorderColor, b?.trackBorderColor, t),
      hoveringTrackBorderColor: Color.lerp(
        a?.hoveringTrackBorderColor,
        b?.hoveringTrackBorderColor,
        t,
      ),
      padding: EdgeInsetsGeometry.lerp(a?.padding, b?.padding, t),
      hoveringPadding: EdgeInsetsGeometry.lerp(
        a?.hoveringPadding,
        b?.hoveringPadding,
        t,
      ),
      expandContractAnimationDuration: lerpDuration(
        a?.expandContractAnimationDuration ?? Duration.zero,
        b?.expandContractAnimationDuration ?? Duration.zero,
        t,
      ),
      contractDelay: lerpDuration(
        a?.contractDelay ?? Duration.zero,
        b?.contractDelay ?? Duration.zero,
        t,
      ),
    );
  }

  /// Merges this [ScrollbarThemeData] with another, with the other taking
  /// precedence.
  ScrollbarThemeData merge(ScrollbarThemeData? style) {
    if (style == null) return this;
    return ScrollbarThemeData(
      backgroundColor: style.backgroundColor ?? backgroundColor,
      scrollbarColor: style.scrollbarColor ?? scrollbarColor,
      scrollbarPressingColor:
          style.scrollbarPressingColor ?? scrollbarPressingColor,
      hoveringThickness: style.hoveringThickness ?? hoveringThickness,
      thickness: style.thickness ?? thickness,
      radius: style.radius ?? radius,
      hoveringRadius: style.hoveringRadius ?? hoveringRadius,
      crossAxisMargin: style.crossAxisMargin ?? crossAxisMargin,
      hoveringCrossAxisMargin:
          style.hoveringCrossAxisMargin ?? hoveringCrossAxisMargin,
      mainAxisMargin: style.mainAxisMargin ?? mainAxisMargin,
      hoveringMainAxisMargin:
          style.hoveringMainAxisMargin ?? hoveringMainAxisMargin,
      minThumbLength: style.minThumbLength ?? minThumbLength,
      hoveringTrackBorderColor:
          style.hoveringTrackBorderColor ?? hoveringTrackBorderColor,
      trackBorderColor: style.trackBorderColor ?? trackBorderColor,
      padding: style.padding ?? padding,
      hoveringPadding: style.hoveringPadding ?? hoveringPadding,
      expandContractAnimationDuration:
          style.expandContractAnimationDuration ??
          expandContractAnimationDuration,
      contractDelay: style.contractDelay ?? contractDelay,
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ColorProperty('scrollbarColor', scrollbarColor))
      ..add(ColorProperty('scrollbarPressingColor', scrollbarPressingColor))
      ..add(ColorProperty('backgroundColor', backgroundColor))
      ..add(DoubleProperty('thickness', thickness, defaultValue: 2.0))
      ..add(
        DoubleProperty(
          'hoveringThickness',
          hoveringThickness,
          defaultValue: 16.0,
        ),
      )
      ..add(
        DiagnosticsProperty<Radius>(
          'radius',
          radius,
          defaultValue: const Radius.circular(100),
        ),
      )
      ..add(
        DiagnosticsProperty<Radius>(
          'hoveringRadius',
          hoveringRadius,
          defaultValue: Radius.zero,
        ),
      )
      ..add(DoubleProperty('mainAxisMargin', mainAxisMargin, defaultValue: 2.0))
      ..add(
        DoubleProperty(
          'hoveringMainAxisMargin',
          hoveringMainAxisMargin,
          defaultValue: 0.0,
        ),
      )
      ..add(
        DoubleProperty('crossAxisMargin', crossAxisMargin, defaultValue: 2.0),
      )
      ..add(
        DoubleProperty(
          'hoveringCrossAxisMargin',
          hoveringCrossAxisMargin,
          defaultValue: 0.0,
        ),
      )
      ..add(
        DoubleProperty('minThumbLength', minThumbLength, defaultValue: 48.0),
      )
      ..add(ColorProperty('trackBorderColor', trackBorderColor))
      ..add(ColorProperty('hoveringTrackBorderColor', hoveringTrackBorderColor))
      ..add(
        DiagnosticsProperty<Duration>(
          'expandContractAnimationDuration',
          expandContractAnimationDuration,
        ),
      )
      ..add(
        DiagnosticsProperty<Duration>(
          'contractDelay',
          contractDelay,
          defaultValue: const Duration(milliseconds: 500),
        ),
      )
      ..add(
        DiagnosticsProperty(
          'padding',
          padding,
          defaultValue: const EdgeInsetsDirectional.symmetric(
            horizontal: 2,
            vertical: 4,
          ),
        ),
      )
      ..add(
        DiagnosticsProperty(
          'hoveringPadding',
          hoveringPadding,
          defaultValue: const EdgeInsetsDirectional.symmetric(vertical: 4),
        ),
      );
  }
}

/// Provider an extension method to hide vertical scrollbar.
/// May this can help [SingleChildScrollView] looks better.
extension ScrollViewExtension on SingleChildScrollView {
  /// Use [ScrollConfiguration] as wrapper to hide vertical scrollbar.
  Widget hideVerticalScrollbar(
    BuildContext context, {
    ScrollBehavior? behavior,
  }) {
    behavior ??= ScrollConfiguration.of(context);
    final showScrollbar = scrollDirection != Axis.vertical;
    return ScrollConfiguration(
      behavior: behavior.copyWith(scrollbars: showScrollbar),
      child: this,
    );
  }
}
