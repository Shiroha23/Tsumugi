import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import 'app_icons.dart';

f.PaneDisplayMode fluentPaneMode(BuildContext context) =>
    switch (MediaQuery.sizeOf(context).width) {
      <= 640 => f.PaneDisplayMode.minimal,
      < 1008 => f.PaneDisplayMode.compact,
      _ => f.PaneDisplayMode.expanded,
    };

const fluentHeaderHeight = 36.0;
const fluentContentMaxWidth = 900.0;
const fluentRepositionCurve = Cubic(.55, .55, 0, 1);

EdgeInsets fluentPageInsets(BuildContext context) =>
    fluentPaneMode(context) == f.PaneDisplayMode.expanded
    ? const EdgeInsets.fromLTRB(36, 28, 36, 0)
    : const EdgeInsets.fromLTRB(24, 24, 24, 0);

class FluentContentWidth extends StatelessWidget {
  const FluentContentWidth({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: fluentContentMaxWidth),
      child: child,
    ),
  );
}

class FluentEmptyPosition extends StatelessWidget {
  const FluentEmptyPosition({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.hasBoundedHeight
        ? CustomSingleChildLayout(delegate: const _EmptyLayout(), child: child)
        : Center(child: child),
  );
}

class _EmptyLayout extends SingleChildLayoutDelegate {
  const _EmptyLayout();

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    (size.width - childSize.width) / 2,
    (size.height * .35 - childSize.height / 2).clamp(
      0.0,
      size.height - childSize.height,
    ),
  );

  @override
  bool shouldRelayout(_EmptyLayout oldDelegate) => false;
}

class FluentSectionHeading extends StatelessWidget {
  const FluentSectionHeading(this.title, {super.key, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Expanded(
        child: Text(
          title,
          style: f.FluentTheme.of(context).typography.subtitle,
        ),
      ),
      ?action,
    ],
  );
}

class FluentSourceIcon extends StatelessWidget {
  const FluentSourceIcon(
    this.name, {
    super.key,
    this.size = 32,
    this.backgroundColor,
  });

  final String name;
  final double size;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    return Container(
      alignment: Alignment.center,
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor ?? theme.resources.controlFillColorSecondary,
        borderRadius: BorderRadius.circular(size == 20 ? 4 : 6),
        border: Border.all(color: theme.resources.controlStrokeColorDefault),
      ),
      child: Text(
        name.characters.firstOrNull ?? '?',
        style: theme.typography.bodyStrong?.copyWith(
          fontSize: size == 20 ? 11 : 14,
          color: theme.resources.textFillColorPrimary,
        ),
      ),
    );
  }
}

class FluentCardRow extends StatefulWidget {
  const FluentCardRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onPressed,
    this.height = 68,
    this.radius = 4,
    this.contentCard = false,
    this.listRow = false,
    this.trailingAction,
    this.trailingActionAlwaysVisible = false,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onPressed;
  final double height;
  final double radius;
  final bool contentCard;
  final bool listRow;
  final Widget? trailingAction;
  final bool trailingActionAlwaysVisible;

  @override
  State<FluentCardRow> createState() => _FluentCardRowState();
}

class _FluentCardRowState extends State<FluentCardRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final FluentCardRow(
      :title,
      :subtitle,
      :leading,
      :trailing,
      :onPressed,
      :height,
      :radius,
      :contentCard,
      :listRow,
      :trailingAction,
      :trailingActionAlwaysVisible,
    ) = widget;
    final theme = f.FluentTheme.of(context);
    final settingsRow = height == 68 && !contentCard && !listRow;
    final revealTrailingAction =
        trailingAction != null && !trailingActionAlwaysVisible;
    final actionVisible = _hovered || _focused;
    final content = ConstrainedBox(
      // f.Card 在外面再加 1px 描边；WinUI 的最小高度含描边，这里先减掉。
      constraints: BoxConstraints(minHeight: contentCard ? height : height - 2),
      child: Padding(
        padding: contentCard
            ? const EdgeInsets.all(10)
            : EdgeInsets.symmetric(
                horizontal: 16,
                vertical: settingsRow
                    ? 16
                    : listRow
                    ? 9
                    : 8,
              ),
        child: Row(
          spacing: settingsRow ? 20 : 16,
          children: [
            if (leading case final icon?)
              IconTheme.merge(
                data: const IconThemeData(size: 20),
                child: AppIcons.widget(context, icon),
              ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle.merge(
                    style: theme.typography.body,
                    child: title,
                  ),
                  if (subtitle case final description?)
                    DefaultTextStyle.merge(
                      style: theme.typography.caption?.copyWith(
                        color: theme.resources.textFillColorSecondary,
                      ),
                      child: description,
                    ),
                ],
              ),
            ),
            if (trailing case final action?)
              if (settingsRow && action is! Icon)
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 120),
                  child: Align(
                    widthFactor: 1,
                    alignment: AlignmentDirectional.centerEnd,
                    child: action,
                  ),
                )
              else
                action,
            if (revealTrailingAction)
              ExcludeSemantics(
                excluding: !actionVisible,
                child: IgnorePointer(
                  ignoring: !actionVisible,
                  child: Opacity(
                    opacity: actionVisible ? 1 : 0,
                    child: trailingAction,
                  ),
                ),
              )
            else
              ?trailingAction,
          ],
        ),
      ),
    );
    if (contentCard) {
      return FluentContentCard(
        child: onPressed == null
            ? content
            : f.HoverButton(onPressed: onPressed, builder: (_, _) => content),
      );
    }
    final card = f.Card(
      backgroundColor: theme.resources.cardBackgroundFillColorDefault,
      borderRadius: BorderRadius.circular(radius),
      padding: EdgeInsets.zero,
      child: onPressed == null
          ? content
          : f.HoverButton(
              onPressed: onPressed,
              builder: (context, states) => DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  color: states.isPressed
                      ? theme.resources.subtleFillColorTertiary
                      : states.isHovered
                      ? theme.resources.subtleFillColorSecondary
                      : null,
                ),
                child: content,
              ),
            ),
    );
    if (!revealTrailingAction) return card;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: card,
      ),
    );
  }
}

class FluentContentCard extends StatefulWidget {
  const FluentContentCard({super.key, required this.child});

  final Widget child;

  @override
  State<FluentContentCard> createState() => _FluentContentCardState();
}

class _FluentContentCardState extends State<FluentContentCard> {
  static const _corners = BorderRadius.all(Radius.circular(8));
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    final colors = theme.resources;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: CustomPaint(
        painter: MediaQuery.highContrastOf(context)
            ? null
            : _ContentCardShadow(
                colors.smokeFillColorDefault.withValues(
                  alpha: theme.brightness == Brightness.light ? .14 : .26,
                ),
                _corners,
              ),
        child: f.Card(
          backgroundColor: _hovered
              ? colors.cardBackgroundFillColorSecondary
              : colors.cardBackgroundFillColorDefault,
          borderColor: colors.cardStrokeColorDefault,
          borderRadius: _corners,
          padding: EdgeInsets.zero,
          child: widget.child,
        ),
      ),
    );
  }
}

class _ContentCardShadow extends CustomPainter {
  const _ContentCardShadow(this.color, this.corners);

  final Color color;
  final BorderRadius corners;

  @override
  void paint(Canvas canvas, Size size) {
    const offset = Offset(0, 4);
    final outline = corners.toRRect(Offset.zero & size);
    canvas.save();
    // Keep the shadow outside the translucent card fill.
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(outline.outerRect.inflate(32))
        ..addRRect(outline),
    );
    const shadow = BoxShadow(blurRadius: 8);
    canvas.drawRRect(
      outline.shift(offset),
      Paint()
        ..color = color
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, shadow.blurSigma),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ContentCardShadow oldDelegate) =>
      color != oldDelegate.color || corners != oldDelegate.corners;
}
