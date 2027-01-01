import 'dart:ui' show PointerDeviceKind;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../sources/model/cover_shape.dart';
import '../common/search_item_grid.dart';
import 'fluent_horizontal_scroll.dart';

class FluentCoverRow extends StatefulWidget {
  const FluentCoverRow({
    super.key,
    required this.header,
    required this.gutter,
    required this.limit,
    required this.itemCount,
    required this.selection,
    required this.itemBuilder,
    required this.shape,
  });

  final List<Widget> header;
  final double gutter;
  final int limit;
  final int? itemCount;
  final String? selection;
  final IndexedWidgetBuilder itemBuilder;
  final CoverShape shape;

  @override
  State<FluentCoverRow> createState() => _FluentCoverRowState();
}

class _FluentCoverRowState extends State<FluentCoverRow>
    with AutomaticKeepAliveClientMixin {
  static const _epsilon = 1e-6;
  late final _scroll = ScrollController()..addListener(_scheduleArrows);
  bool _hovered = false;
  bool _scheduled = false;
  bool _back = false;
  bool _forward = false;
  ({double offset, Object id})? _target;

  @override
  bool get wantKeepAlive => true;

  @override
  void didUpdateWidget(FluentCoverRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection != widget.selection) {
      _target = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
    _scheduleArrows();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _hover(bool value) {
    _hovered = value;
    _scheduleArrows();
  }

  void _scheduleArrows() {
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _updateArrows();
      return;
    }
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _updateArrows();
    });
  }

  void _updateArrows() {
    final position = _scroll.hasClients ? _scroll.position : null;
    final show =
        _hovered &&
        widget.itemCount != null &&
        position?.hasContentDimensions == true;
    final back = show && position!.extentBefore > .5;
    final forward = show && position!.extentAfter > .5;
    if (back == _back && forward == _forward) return;
    setState(() {
      _back = back;
      _forward = forward;
    });
  }

  Future<void> _move(bool forward, int columns, double step) async {
    final position = _scroll.position;
    final base = (_target?.offset ?? position.pixels) / step;
    final index = forward
        ? (base + _epsilon).floor() + columns
        : (base - _epsilon).ceil() - columns;
    final offset = (index * step).clamp(0.0, position.maxScrollExtent);
    if (offset == _target?.offset) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _target = null;
      position.jumpTo(offset);
      return;
    }
    final target = (offset: offset, id: Object());
    _target = target;
    await position.animateTo(
      offset,
      duration: const Duration(milliseconds: 250),
      curve: fluentRepositionCurve,
    );
    if (_target == target) _target = null;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return MouseRegion(
      onEnter: (event) {
        if (event.kind == PointerDeviceKind.mouse) _hover(true);
      },
      onExit: (event) {
        if (event.kind == PointerDeviceKind.mouse) _hover(false);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...widget.header,
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth - 2 * widget.gutter;
              final grid = fluentCoverGrid(context, width, shape: widget.shape);
              final columns = grid.crossAxisCount;
              final gap = grid.crossAxisSpacing;
              final cardWidth = gridColumnWidth(width, columns, gap);
              final step = cardWidth + gap;
              final loading = widget.itemCount == null;
              final count = (widget.itemCount ?? columns + 1).clamp(
                0,
                widget.limit,
              );
              final arrowTop = cardWidth / widget.shape.aspectRatio / 2 - 19;
              return SizedBox(
                height: grid.mainAxisExtent,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    NotificationListener<ScrollMetricsNotification>(
                      onNotification: (_) {
                        _scheduleArrows();
                        return false;
                      },
                      child: NotificationListener<UserScrollNotification>(
                        onNotification: (_) {
                          _target = null;
                          return false;
                        },
                        child: FluentHorizontalScroll(
                          child: ListView.builder(
                            controller: _scroll,
                            primary: false,
                            scrollDirection: Axis.horizontal,
                            physics: loading
                                ? const NeverScrollableScrollPhysics()
                                : const ClampingScrollPhysics(),
                            // 多建一屏，让焦点可以移到视口之外的下一张。
                            scrollCacheExtent: const ScrollCacheExtent.viewport(
                              1,
                            ),
                            // 固定步长，末张不带列距。
                            padding: EdgeInsets.symmetric(
                              horizontal: widget.gutter,
                            ),
                            itemExtentBuilder: (index, _) => index >= count
                                ? null
                                : index == count - 1
                                ? cardWidth
                                : step,
                            itemCount: count,
                            itemBuilder: (context, index) => Padding(
                              padding: EdgeInsetsDirectional.only(
                                end: index == count - 1 ? 0 : gap,
                              ),
                              child: widget.itemBuilder(context, index),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!loading && _back)
                      PositionedDirectional(
                        start: widget.gutter + 1,
                        top: arrowTop,
                        child: _CoverArrow(
                          forward: false,
                          onPressed: () => _move(false, columns, step),
                        ),
                      ),
                    if (!loading && _forward)
                      PositionedDirectional(
                        end: widget.gutter + 1,
                        top: arrowTop,
                        child: _CoverArrow(
                          forward: true,
                          onPressed: () => _move(true, columns, step),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CoverArrow extends StatelessWidget {
  const _CoverArrow({required this.forward, required this.onPressed});

  final bool forward;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    final colors = theme.resources;
    final contrast =
        AppColors.of(context).highContrast ||
        MediaQuery.highContrastOf(context);
    const radius = BorderRadius.all(Radius.circular(4));
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return ExcludeSemantics(
      child: f.HoverButton(
        focusEnabled: false,
        onPressed: onPressed,
        builder: (context, states) {
          final icon = Center(
            child: Transform.scale(
              scale: states.isPressed ? .875 : 1,
              child: Icon(
                forward != rtl
                    ? f.WindowsIcons.caret_right_solid8
                    : f.WindowsIcons.caret_left_solid8,
                size: 8,
                color: states.isHovered || states.isPressed || contrast
                    ? colors.textFillColorSecondary
                    : colors.controlStrongFillColorDefault,
              ),
            ),
          );
          return SizedBox(
            width: 16,
            height: 38,
            child: contrast
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.solidBackgroundFillColorBase,
                      borderRadius: radius,
                      border: Border.all(color: colors.textFillColorPrimary),
                    ),
                    child: icon,
                  )
                : f.Acrylic(
                    luminosityAlpha: theme.acrylicLuminosityOpacity,
                    shape: const RoundedRectangleBorder(borderRadius: radius),
                    child: icon,
                  ),
          );
        },
      ),
    );
  }
}
