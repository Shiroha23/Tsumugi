import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// WinUI 的 InfoBar（docs/design/windows.md §4）：撑满所在内容区，没有最大宽。
///
/// 标题、说明与按钮放得下时排成一行，按钮靠右；放不下或任一项比 48 高时上下排列
/// （`InfoBarPanel`）。
class FluentInfoBar extends StatelessWidget {
  const FluentInfoBar({
    super.key,
    required this.severity,
    this.title,
    this.message,
    this.actions = const [],
    this.onClose,
  });

  final f.InfoBarSeverity severity;
  final String? title;
  final String? message;
  final List<Widget> actions;

  /// 不为 null 时右侧显示关闭按钮。
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    final colors = theme.resources;
    final accent = theme.accentColor;
    final (background, fill, glyph) = switch (severity) {
      f.InfoBarSeverity.info => (
        colors.systemFillColorAttentionBackground,
        // SystemFillColorAttentionBrush：浅色为强调色本身，深色为 Light2。
        theme.brightness == Brightness.dark ? accent.lighter : accent.normal,
        f.FluentIcons.status_circle_info,
      ),
      f.InfoBarSeverity.success => (
        colors.systemFillColorSuccessBackground,
        colors.systemFillColorSuccess,
        f.FluentIcons.status_circle_checkmark,
      ),
      f.InfoBarSeverity.warning => (
        colors.systemFillColorCautionBackground,
        colors.systemFillColorCaution,
        f.FluentIcons.status_circle_exclamation,
      ),
      f.InfoBarSeverity.error => (
        colors.systemFillColorCriticalBackground,
        colors.systemFillColorCritical,
        f.FluentIcons.status_circle_error_x,
      ),
    };
    final message = this.message;
    final onClose = this.onClose;
    final closeLabel = f.FluentLocalizations.of(context).closeButtonLabel;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsetsDirectional.only(start: 16),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: colors.cardStrokeColorDefault),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(0, 16, 14, 14),
            child: ExcludeSemantics(
              child: Stack(
                children: [
                  Icon(
                    f.FluentIcons.status_circle_outer,
                    size: 16,
                    color: fill,
                  ),
                  Icon(glyph, size: 16, color: colors.textFillColorInverse),
                ],
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 16),
              child: _InfoBarPanel(
                hasAction: actions.isNotEmpty,
                children: [
                  if (title case final title?)
                    Text(title, style: theme.typography.bodyStrong),
                  if (message != null && message.isNotEmpty)
                    Text(message, style: theme.typography.body),
                  if (actions.isNotEmpty)
                    Wrap(spacing: 8, runSpacing: 8, children: actions),
                ],
              ),
            ),
          ),
          if (onClose != null)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(0, 4, 4, 4),
              child: SizedBox.square(
                dimension: 38,
                child: f.Tooltip(
                  message: closeLabel,
                  excludeFromSemantics: true,
                  child: f.IconButton(
                    icon: Icon(
                      f.WindowsIcons.cancel,
                      size: 16,
                      semanticLabel: closeLabel,
                    ),
                    onPressed: onClose,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InfoBarPanel extends MultiChildRenderObjectWidget {
  const _InfoBarPanel({required this.hasAction, required super.children});

  /// 最后一项是按钮，横排时靠右。
  final bool hasAction;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderInfoBarPanel(hasAction, Directionality.of(context));

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderInfoBarPanel renderObject,
  ) => renderObject
    ..hasAction = hasAction
    ..direction = Directionality.of(context);
}

class _PanelData extends ContainerBoxParentData<RenderBox> {}

class _RenderInfoBarPanel extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PanelData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _PanelData> {
  _RenderInfoBarPanel(this._hasAction, this._direction);

  // InfoBar*OrientationMargin 与 InfoBarPanelVerticalOrientationPadding。
  static const _textTop = 14.0;
  static const _actionTop = 8.0;
  static const _messageGap = 12.0;
  static const _actionGap = 16.0;
  static const _bottom = 18.0;
  static const _verticalMessageGap = 4.0;
  static const _verticalActionGap = 12.0;
  static const _minHeight = 48.0;

  bool _hasAction;
  set hasAction(bool value) {
    if (value == _hasAction) return;
    _hasAction = value;
    markNeedsLayout();
  }

  TextDirection _direction;
  set direction(TextDirection value) {
    if (value == _direction) return;
    _direction = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PanelData) child.parentData = _PanelData();
  }

  bool _isAction(RenderBox child) => _hasAction && child == lastChild;

  Size _layout(
    BoxConstraints constraints,
    Size Function(RenderBox, BoxConstraints) measure, {
    bool place = false,
  }) {
    final loose = BoxConstraints(maxWidth: constraints.maxWidth);
    final children = getChildrenAsList();
    final sizes = [for (final child in children) measure(child, loose)];
    var width = 0.0;
    var tallest = 0.0;
    for (final (i, size) in sizes.indexed) {
      final action = _isAction(children[i]);
      width += size.width + (i == 0 ? 0 : (action ? _actionGap : _messageGap));
      tallest = math.max(
        tallest,
        size.height + (action ? _actionTop : _textTop),
      );
    }
    void position(int i, double x, double y) {
      if (!place) return;
      (children[i].parentData! as _PanelData).offset = Offset(
        _direction == TextDirection.ltr
            ? x
            : constraints.maxWidth - x - sizes[i].width,
        y,
      );
    }

    if (children.length == 1 ||
        width > constraints.maxWidth ||
        tallest > _minHeight) {
      var y = _textTop;
      for (final (i, size) in sizes.indexed) {
        if (i > 0) {
          y += _isAction(children[i])
              ? _verticalActionGap
              : _verticalMessageGap;
        }
        position(i, 0, y);
        y += size.height;
      }
      return constraints.constrain(Size(constraints.maxWidth, y + _bottom));
    }
    var x = 0.0;
    for (final (i, size) in sizes.indexed) {
      if (_isAction(children[i])) {
        position(i, constraints.maxWidth - size.width, _actionTop);
      } else {
        if (i > 0) x += _messageGap;
        position(i, x, _textTop);
        x += size.width;
      }
    }
    return constraints.constrain(Size(constraints.maxWidth, tallest));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, (child, c) => child.getDryLayout(c));

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) {
    var width = 0.0;
    for (final (i, child) in getChildrenAsList().indexed) {
      width +=
          child.getMaxIntrinsicWidth(double.infinity) +
          (i == 0 ? 0 : (_isAction(child) ? _actionGap : _messageGap));
    }
    return width;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      getDryLayout(BoxConstraints(maxWidth: width)).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  void performLayout() {
    size = _layout(constraints, (child, c) {
      child.layout(c, parentUsesSize: true);
      return child.size;
    }, place: true);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
