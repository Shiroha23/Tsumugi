import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/rendering.dart' show BoxParentData, RenderShiftedBox;
import 'package:material_ui/material_ui.dart';

import 'app_icons.dart';

f.PaneDisplayMode fluentPaneMode(BuildContext context) =>
    switch (MediaQuery.sizeOf(context).width) {
      <= 640 => f.PaneDisplayMode.minimal,
      < f.kExpandedModeThresholdWidth => f.PaneDisplayMode.compact,
      _ => f.PaneDisplayMode.expanded,
    };

/// 页面标题行高（WinUI NavigationView 的 Header）与标题行到内容的间距。
const fluentHeaderHeight = 52.0;
const fluentHeaderGap = 24.0;
const fluentEmptyIconTop = 236.0;
const fluentContentMaxWidth = 1000.0;

/// WinUI 的 `FlyoutContentPadding`。
const fluentFlyoutPadding = EdgeInsets.fromLTRB(16, 15, 16, 17);
const fluentRepositionCurve = Cubic(.55, .55, 0, 1);

/// 内容边距照 WinUI NavigationView：24，Minimal 时 12。[EdgeInsets.top] 用于没有标题行的页面，
/// 有标题行时标题行贴着内容区顶部。
EdgeInsets fluentPageInsets(BuildContext context) =>
    fluentPaneMode(context) == f.PaneDisplayMode.minimal
    ? const EdgeInsets.fromLTRB(12, 12, 12, 0)
    : const EdgeInsets.fromLTRB(24, 24, 24, 0);

/// WinUI ListViewItem 与 NavigationViewItem 的底色：选中后悬停变浅，按下再恢复。
Color fluentListItemFill(
  f.ResourceDictionary colors,
  Set<WidgetState> states, {
  bool selected = false,
  Color? rest,
}) => states.isPressed
    ? selected
          ? colors.subtleFillColorSecondary
          : colors.subtleFillColorTertiary
    : states.isHovered
    ? selected
          ? colors.subtleFillColorTertiary
          : colors.subtleFillColorSecondary
    : selected
    ? colors.subtleFillColorSecondary
    : rest ?? colors.subtleFillColorTransparent;

/// WinUI ListViewItem 的选中竖条：3×16。选中时 83 ms 淡入、167 ms 从中间拉开，取消选中时
/// 83 ms 淡出；按下缩到 10，松开恢复，各 167 ms（ListViewBaseItemPresenter_Partial.cpp）。
class FluentSelectionIndicator extends StatefulWidget {
  const FluentSelectionIndicator({
    super.key,
    required this.selected,
    required this.pressed,
  });

  final bool selected;
  final bool pressed;

  @override
  State<FluentSelectionIndicator> createState() =>
      _FluentSelectionIndicatorState();
}

class _FluentSelectionIndicatorState extends State<FluentSelectionIndicator>
    with TickerProviderStateMixin {
  static const _height = 16.0;
  static const _pressedHeight = 10.0;

  double get _target => widget.pressed ? _pressedHeight : _height;

  late final _opacity = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 83),
    value: widget.selected ? 1 : 0,
  );
  late final _stretch = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 167),
    value: 1,
  );
  late Animation<double> _extent = AlwaysStoppedAnimation(_target);

  @override
  void didUpdateWidget(FluentSelectionIndicator old) {
    super.didUpdateWidget(old);
    final appeared = widget.selected && !old.selected;
    if (!appeared &&
        widget.selected == old.selected &&
        widget.pressed == old.pressed) {
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _extent = AlwaysStoppedAnimation(_target);
      _opacity.value = widget.selected ? 1 : 0;
      return;
    }
    if (widget.selected) {
      _extent = Tween(begin: appeared ? 0.0 : _extent.value, end: _target)
          .animate(
            CurvedAnimation(
              parent: _stretch,
              curve: appeared
                  ? const Cubic(.167, .167, 0, 1)
                  : const Cubic(0, 0, 0, 1),
            ),
          );
      _stretch.forward(from: 0);
      _opacity.forward();
    } else {
      _opacity.reverse();
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    _stretch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    return IgnorePointer(
      child: FadeTransition(
        opacity: _opacity,
        child: SizedBox(
          width: 3,
          height: _height,
          child: AnimatedBuilder(
            animation: _stretch,
            builder: (context, child) => Center(
              child: SizedBox(width: 3, height: _extent.value, child: child),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: theme.accentColor.defaultBrushFor(theme.brightness),
                borderRadius: BorderRadius.circular(1.5),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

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

class FluentEmptyPosition extends SingleChildRenderObjectWidget {
  const FluentEmptyPosition({
    super.key,
    required Widget super.child,
    this.top = fluentEmptyIconTop,
    this.centerWhenShort = false,
    this.reserveTop = false,
    this.centerOffset,
  });

  final double top;

  /// 高度不够时让内容居中，而不是贴着底边（安卓的空状态）。
  final bool centerWhenShort;

  /// 放在滚动内容里（高度不受限）时也空出 [top]，否则内容贴着上方。
  final bool reserveTop;

  /// 不为 null 时代替 [top]：内容在本区域居中，再下移这个值的一半（负数为上移）。
  final double? centerOffset;

  @override
  RenderShiftedBox createRenderObject(BuildContext context) =>
      _EmptyLayout(top, centerWhenShort, reserveTop, centerOffset);

  @override
  void updateRenderObject(BuildContext context, RenderShiftedBox renderObject) {
    (renderObject as _EmptyLayout)
      ..top = top
      ..centerWhenShort = centerWhenShort
      ..reserveTop = reserveTop
      ..centerOffset = centerOffset;
  }
}

// SliverFillRemaining queries the child's intrinsic height before laying it out.
class _EmptyLayout extends RenderShiftedBox {
  _EmptyLayout(
    this._top,
    this._centerWhenShort,
    this._reserveTop,
    this._centerOffset,
  ) : super(null);

  double? _centerOffset;

  set centerOffset(double? value) {
    if (value == _centerOffset) return;
    _centerOffset = value;
    markNeedsLayout();
  }

  double _top;

  set top(double value) {
    if (value == _top) return;
    _top = value;
    markNeedsLayout();
  }

  bool _centerWhenShort;

  set centerWhenShort(bool value) {
    if (value == _centerWhenShort) return;
    _centerWhenShort = value;
    markNeedsLayout();
  }

  bool _reserveTop;

  set reserveTop(bool value) {
    if (value == _reserveTop) return;
    _reserveTop = value;
    markNeedsLayout();
  }

  Size _viewportSize(BoxConstraints constraints, Size childSize) =>
      constraints.constrain(
        Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : childSize.width,
          constraints.hasBoundedHeight
              ? constraints.maxHeight
              : childSize.height + (_reserveTop ? _top : 0),
        ),
      );

  @override
  Size computeDryLayout(BoxConstraints constraints) => _viewportSize(
    constraints,
    child?.getDryLayout(constraints.loosen()) ?? Size.zero,
  );

  @override
  void performLayout() {
    final content = child;
    content?.layout(constraints.loosen(), parentUsesSize: true);
    final childSize = content?.size ?? Size.zero;
    size = _viewportSize(constraints, childSize);
    if (content != null) {
      final spare = size.height - childSize.height;
      final center = _centerOffset;
      (content.parentData! as BoxParentData).offset = Offset(
        (size.width - childSize.width) / 2,
        center != null
            ? ((spare + center) / 2).clamp(0.0, spare)
            : _top.clamp(
                0.0,
                _centerWhenShort && constraints.hasBoundedHeight
                    ? spare / 2
                    : spare,
              ),
      );
    }
  }
}

class FluentGroupHeading extends StatelessWidget {
  const FluentGroupHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    return Text(
      title,
      style: theme.typography.bodyStrong?.copyWith(
        color: theme.resources.textFillColorPrimary,
      ),
    );
  }
}

class FluentAppMark extends StatelessWidget {
  const FluentAppMark({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    return Container(
      width: compact ? 16 : 40,
      height: compact ? 16 : 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.accentColor.defaultBrushFor(theme.brightness),
        borderRadius: BorderRadius.circular(compact ? 4 : 8),
      ),
      child: Text(
        'T',
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: compact ? 10 : 20,
          fontWeight: FontWeight.bold,
          color: const f.ResourceDictionary.dark().textFillColorPrimary,
        ),
      ),
    );
  }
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
    final navigationChevron =
        trailing is Icon && trailing.icon == f.WindowsIcons.chevron_right;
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
            if (trailing case final action? when !navigationChevron)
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
            if (navigationChevron) trailing,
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
    final colors = theme.resources;
    Widget surface(Color fill, Color border) => f.Card(
      backgroundColor: fill,
      borderColor: border,
      borderRadius: BorderRadius.circular(radius),
      padding: EdgeInsets.zero,
      child: content,
    );
    // SettingsCard：悬停、按下换成控件的底色与描边，按下时文字为次要色。
    final card = onPressed == null
        ? surface(
            colors.cardBackgroundFillColorDefault,
            colors.cardStrokeColorDefault,
          )
        : f.HoverButton(
            onPressed: onPressed,
            builder: (context, states) => states.isPressed
                ? DefaultTextStyle.merge(
                    style: TextStyle(color: colors.textFillColorSecondary),
                    child: IconTheme.merge(
                      data: IconThemeData(color: colors.textFillColorSecondary),
                      child: surface(
                        colors.controlFillColorTertiary,
                        colors.controlStrokeColorDefault,
                      ),
                    ),
                  )
                : states.isHovered
                ? surface(
                    colors.controlFillColorSecondary,
                    colors.controlStrokeColorDefault,
                  )
                : surface(
                    colors.cardBackgroundFillColorDefault,
                    colors.cardStrokeColorDefault,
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
      child: f.Card(
        backgroundColor: _hovered
            ? colors.cardBackgroundFillColorSecondary
            : colors.cardBackgroundFillColorDefault,
        borderColor: colors.cardStrokeColorDefault,
        borderRadius: _corners,
        padding: EdgeInsets.zero,
        child: widget.child,
      ),
    );
  }
}
