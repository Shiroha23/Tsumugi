import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import 'app_icons.dart';

EdgeInsets fluentPageInsets(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final horizontal = width < 480
      ? 16.0
      : width < 1008
      ? 24.0
      : 36.0;
  return EdgeInsets.fromLTRB(horizontal, 28, horizontal, 0);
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
  const FluentSourceIcon(this.name, {super.key, this.size = 32});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    return Container(
      alignment: Alignment.center,
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: theme.resources.subtleFillColorSecondary,
        borderRadius: BorderRadius.circular(size == 20 ? 4 : 6),
      ),
      child: Text(
        name.characters.firstOrNull ?? '?',
        style: theme.typography.bodyStrong?.copyWith(
          fontSize: size == 20 ? 11 : 14,
        ),
      ),
    );
  }
}

class FluentCardRow extends StatelessWidget {
  const FluentCardRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onPressed,
    this.height = 68,
    this.radius = 4,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onPressed;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          spacing: 16,
          children: [
            if (leading case final icon?) AppIcons.widget(context, icon),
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
            ?trailing,
          ],
        ),
      ),
    );
    return f.Card(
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
  }
}
