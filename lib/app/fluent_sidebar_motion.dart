import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../shared/ui/fluent_control_motion.dart';

const _paneCurve = Cubic(0, .35, .15, 1);

/// NavigationView reads its pane theme after changing its internal open state.
/// Supply the duration then, including when it closes via Escape or its barrier.
class FluentSidebarPaneTheme extends f.NavigationPaneThemeData {
  const FluentSidebarPaneTheme({
    required super.backgroundColor,
    required this.view,
    required this.reduce,
  }) : super(animationCurve: _paneCurve);

  final GlobalKey<f.NavigationViewState> view;
  final bool reduce;

  @override
  Duration get animationDuration => reduce
      ? Duration.zero
      : Duration(
          milliseconds: view.currentState?.isPaneOpen == true ? 200 : 100,
        );
}

/// Keeps the overlay at its open position for the entire accessibility fade,
/// including the frames after NavigationView has marked the pane closed.
class FluentReducedMotionPane extends f.NavigationPaneWidget {
  FluentReducedMotionPane({required this.onOpenSearch});

  final VoidCallback onOpenSearch;

  @override
  Widget build(BuildContext context, f.NavigationPaneWidgetData data) =>
      Builder(
        builder: (context) {
          final view = f.NavigationView.dataOf(context);
          return _ReducedPane(
            open: view.isMinimalPaneOpen || view.isCompactOverlayOpen,
            data: data,
            onOpenSearch: onOpenSearch,
          );
        },
      );
}

class _ReducedPane extends StatefulWidget {
  const _ReducedPane({
    required this.open,
    required this.data,
    required this.onOpenSearch,
  });

  final bool open;
  final f.NavigationPaneWidgetData data;
  final VoidCallback onOpenSearch;

  @override
  State<_ReducedPane> createState() => _ReducedPaneState();
}

class _ReducedPaneState extends State<_ReducedPane>
    with SingleTickerProviderStateMixin {
  late final _fade =
      AnimationController(
        vsync: this,
        value: widget.open ? 1 : 0,
        duration: fluentControlFadeDuration,
        animationBehavior: AnimationBehavior.preserve,
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed) setState(() {});
      });

  @override
  void didUpdateWidget(_ReducedPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open == oldWidget.open) return;
    if (widget.open) {
      _fade.forward();
    } else {
      _fade.reverse();
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  Widget _items(BuildContext context, {required bool compact}) {
    final pane = widget.data.pane;
    final parent = f.NavigationView.dataOf(context);
    final theme = f.NavigationPaneTheme.of(context);
    final mode = compact
        ? f.PaneDisplayMode.compact
        : f.PaneDisplayMode.expanded;
    return f.NavigationViewContext(
      displayMode: mode,
      isMinimalPaneOpen: parent.isMinimalPaneOpen,
      isCompactOverlayOpen: parent.isCompactOverlayOpen,
      pane: pane,
      previousItemIndex: parent.previousItemIndex,
      isTransitioning: false,
      toggleButtonPosition: parent.toggleButtonPosition,
      canPop: parent.canPop,
      child: Builder(
        builder: (context) {
          Widget tile(f.NavigationPaneItem item) {
            if (item is f.PaneItemWidgetAdapter) return item.build(context);
            final entry = item as f.PaneItem;
            final index = pane.effectiveIndexOf(entry);
            return entry.build(
              context: context,
              selected: index == pane.selected,
              onPressed: () => pane.changeTo(entry),
              displayMode: mode,
              itemIndex: index,
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (pane.toggleButton != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: pane.toggleButton!,
                ),
              if (compact && pane.autoSuggestBoxReplacement != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child:
                      f.PaneItem(
                        icon: pane.autoSuggestBoxReplacement!,
                        title: Text(
                          f.FluentLocalizations.of(context).clickToSearch,
                        ),
                        body: const SizedBox.shrink(),
                      ).build(
                        context: context,
                        selected: false,
                        onPressed: widget.onOpenSearch,
                        displayMode: mode,
                        itemIndex: -1,
                      ),
                ),
              if (!compact && pane.autoSuggestBox != null)
                Container(
                  height: 46,
                  padding: (theme.iconPadding ?? EdgeInsetsDirectional.zero)
                      .add(const EdgeInsets.only(top: 6, bottom: 8)),
                  child: pane.autoSuggestBox!,
                ),
              Expanded(
                child: FocusTraversalGroup(
                  child: ListView(
                    key: const PageStorageKey('reduced-sidebar-scroll'),
                    primary: false,
                    children: pane.items.map(tile).toList(),
                  ),
                ),
              ),
              for (final entry in pane.footerItems) tile(entry),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = f.NavigationView.of(context);
    final pane = widget.data.pane;
    final theme = f.NavigationPaneTheme.of(context);
    final minimal = pane.displayMode == f.PaneDisplayMode.minimal;
    final width = pane.size!.openPaneWidth;
    final compactWidth = pane.size!.compactWidth;
    return LayoutBuilder(
      builder: (context, constraints) {
        final overlay = minimal || constraints.maxWidth / 2.5 <= width;
        return Stack(
          children: [
            PositionedDirectional(
              start: minimal
                  ? 0
                  : (widget.open && !overlay ? width : compactWidth),
              end: 0,
              top: minimal && pane.toggleButton != null ? 38 : 0,
              bottom: 0,
              child: widget.data.content,
            ),
            if (widget.open && overlay)
              Positioned.fill(
                child: Semantics(
                  label: f.FluentLocalizations.of(context)
                      .modalBarrierDismissLabel,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: view.closePane,
                  ),
                ),
              ),
            if (!widget.open && _fade.isDismissed)
              if (minimal)
                PositionedDirectional(
                  start: 0,
                  top: 0,
                  child: pane.toggleButton ?? const SizedBox.shrink(),
                )
              else
                PositionedDirectional(
                  start: 0,
                  width: compactWidth,
                  top: 0,
                  bottom: 0,
                  child: _items(context, compact: true),
                ),
            if (!_fade.isDismissed || widget.open)
              PositionedDirectional(
                start: 0,
                width: width,
                top: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !widget.open,
                  child: ExcludeFocus(
                    excluding: !widget.open,
                    child: ExcludeSemantics(
                      excluding: !widget.open,
                      child: FadeTransition(
                        opacity: _fade,
                        // 覆盖式展开（LeftMinimal 与 LeftCompact）照 WinUI
                        // NavigationViewDefaultPaneBackground 用 Acrylic；
                        // 推开内容的展开窗格画在 Mica 上（docs/design/windows.md §1.2）。
                        child: overlay
                            ? f.Acrylic(
                                tint: theme.overlayBackgroundColor,
                                tintAlpha: .9,
                                blurAmount: 50,
                                // 阴影由 Acrylic 只画在形状外侧，同常规的覆盖式窗格。
                                elevation: 10,
                                shape: RoundedRectangleBorder(
                                  borderRadius:
                                      const BorderRadiusDirectional.horizontal(
                                        end: Radius.circular(8),
                                      ).resolve(Directionality.of(context)),
                                ),
                                child: _items(context, compact: false),
                              )
                            : f.Mica(
                                backgroundColor: theme.backgroundColor,
                                child: _items(context, compact: false),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Registers the actual item bounds. The painter can stretch across list items
/// and the footer even though Fluent lays those out in separate scroll views.
class FluentSidebarIndicatorAnchor extends f.NavigationIndicator {
  const FluentSidebarIndicatorAnchor({
    super.key,
    required this.anchors,
    required this.reduce,
    required super.color,
  });

  final Map<Key, GlobalKey> anchors;
  final bool reduce;

  @override
  f.NavigationIndicatorState<FluentSidebarIndicatorAnchor> createState() =>
      _FluentSidebarIndicatorAnchorState();
}

class _FluentSidebarIndicatorAnchorState
    extends f.NavigationIndicatorState<FluentSidebarIndicatorAnchor> {
  @override
  Widget build(BuildContext context) {
    if (itemIndex < 0) return const SizedBox.shrink();
    if (widget.reduce) {
      return IgnorePointer(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 6),
            child: isSelected
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.color,
                      borderRadius: BorderRadius.circular(1.5),
                    ),
                    child: const SizedBox(width: 3, height: 16),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      );
    }
    return SizedBox.expand(key: widget.anchors[item.key]);
  }
}

class FluentSidebarIndicator extends StatefulWidget {
  const FluentSidebarIndicator({
    super.key,
    required this.anchors,
    required this.selection,
    required this.scroll,
    required this.color,
    required this.child,
  });

  final Map<Key, GlobalKey> anchors;
  final Key? selection;
  final ScrollController scroll;
  final Color color;
  final Widget child;

  @override
  State<FluentSidebarIndicator> createState() => _FluentSidebarIndicatorState();
}

class _FluentSidebarIndicatorState extends State<FluentSidebarIndicator>
    with SingleTickerProviderStateMixin {
  final _surface = GlobalKey();
  late final _progress = AnimationController(
    duration: const Duration(milliseconds: 600),
    value: 1,
    vsync: this,
  );
  Key? _previous;

  @override
  void didUpdateWidget(FluentSidebarIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selection == oldWidget.selection) return;
    _previous = oldWidget.selection;
    if (_previous != null && widget.selection != null) {
      _progress.forward(from: 0);
    } else {
      _progress.value = 1;
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    key: _surface,
    foregroundPainter: _IndicatorPainter(
      surface: _surface,
      source: widget.anchors[_previous],
      target: widget.anchors[widget.selection],
      progress: _progress,
      scroll: widget.scroll,
      color: widget.color,
      rtl: Directionality.of(context) == TextDirection.rtl,
    ),
    child: widget.child,
  );
}

class _IndicatorPainter extends CustomPainter {
  _IndicatorPainter({
    required this.surface,
    required this.source,
    required this.target,
    required this.progress,
    required ScrollController scroll,
    required this.color,
    required this.rtl,
  }) : super(repaint: Listenable.merge([progress, scroll]));

  static const _stretch = Cubic(.9, .1, 1, .2);
  static const _contract = Cubic(.1, .9, .2, 1);
  static const _stretchFraction = 200 / 600;

  final GlobalKey surface;
  final GlobalKey? source;
  final GlobalKey? target;
  final Animation<double> progress;
  final Color color;
  final bool rtl;

  Rect? _bar(GlobalKey? key, RenderBox surfaceBox) {
    final box = key?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport is RenderBox) {
      final viewportBox = viewport as RenderBox;
      final rendered = MatrixUtils.transformRect(
        box.getTransformTo(viewport),
        Offset.zero & box.size,
      );
      if (!(Offset.zero & viewportBox.size).overlaps(rendered)) return null;
    }
    final center = box.localToGlobal(
      Offset(rtl ? box.size.width - 7.5 : 7.5, box.size.height / 2),
      ancestor: surfaceBox,
    );
    return Rect.fromCenter(center: center, width: 3, height: 16);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final surfaceBox = surface.currentContext!.findRenderObject()! as RenderBox;
    final next = _bar(target, surfaceBox);
    if (next == null) return;
    final t = progress.value;
    final old = t == 1 ? null : _bar(source, surfaceBox);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    void draw(Rect rect, [double opacity = 1]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(1.5)),
        Paint()..color = color.withValues(alpha: color.a * opacity),
      );
    }

    if (old == null) {
      draw(next);
    } else {
      final span = old.expandToInclude(next);
      if (t < _stretchFraction) {
        draw(Rect.lerp(old, span, _stretch.transform(t / _stretchFraction))!);
      } else {
        final phase = _contract.transform(
          (t - _stretchFraction) / (1 - _stretchFraction),
        );
        draw(old, 1 - phase);
        draw(Rect.lerp(span, next, phase)!);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IndicatorPainter oldDelegate) => true;
}
