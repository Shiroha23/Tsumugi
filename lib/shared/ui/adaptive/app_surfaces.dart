part of 'adaptive.dart';

class AppListTile extends StatelessWidget {
  const AppListTile({
    super.key,
    this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.selected = false,
    this.isThreeLine = false,
    this.dense,
    this.shape,
    this.selectedTileColor,
    this.selectedColor,
    this.minTileHeight,
    this.titleAlignment,
    this.setting = false,
  });
  final Widget? title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final bool selected;
  final bool isThreeLine;
  final bool? dense;
  final ShapeBorder? shape;
  final Color? selectedTileColor;
  final Color? selectedColor;
  final double? minTileHeight;
  final bool setting;
  final ListTileTitleAlignment? titleAlignment;
  @override
  Widget build(BuildContext context) {
    if (_fluent(context) && setting) {
      return AppCard(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        child: f.ListTile(
          leading: AppIcons.widget(
            context,
            leading ?? const Icon(Icons.settings_outlined),
          ),
          title: title,
          subtitle: subtitle,
          trailing:
              trailing ??
              (onTap == null
                  ? null
                  : const Icon(f.FluentIcons.chevron_right, size: 12)),
          onPressed: enabled ? onTap : null,
        ),
      );
    }
    return _fluent(context)
        ? GestureDetector(
            onLongPress: enabled ? onLongPress : null,
            child: Semantics(
              selected: selected,
              enabled: enabled,
              child: f.ListTile(
                title: title,
                subtitle: subtitle,
                leading: leading == null
                    ? null
                    : AppIcons.widget(context, leading!),
                trailing: trailing == null
                    ? null
                    : AppIcons.widget(context, trailing!),
                tileColor: selected
                    ? WidgetStateColor.resolveWith(
                        (_) => AppColors.of(context).selected,
                      )
                    : null,
                onPressed: enabled ? onTap : null,
              ),
            ),
          )
        : ListTile(
            title: title,
            subtitle: subtitle,
            leading: leading,
            trailing: trailing,
            onTap: onTap,
            onLongPress: onLongPress,
            enabled: enabled,
            selected: selected,
            isThreeLine: isThreeLine,
            dense: dense,
            shape: shape,
            selectedTileColor: selectedTileColor,
            selectedColor: selectedColor,
            minTileHeight: minTileHeight,
            titleAlignment: titleAlignment,
          );
  }
}

class AppDivider extends StatelessWidget {
  const AppDivider({
    super.key,
    this.height,
    this.indent,
    this.endIndent,
    this.color,
  });
  final double? height;
  final double? indent;
  final double? endIndent;
  final Color? color;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? Padding(
          padding: EdgeInsetsDirectional.only(
            start: indent ?? 0,
            end: endIndent ?? 0,
          ),
          child: SizedBox(
            height: height ?? 16,
            child: Center(
              child: Container(
                height: 1,
                color: color ?? AppColors.of(context).divider,
              ),
            ),
          ),
        )
      : Divider(
          height: height,
          indent: indent,
          endIndent: endIndent,
          color: color,
        );
}

class AppChip extends StatelessWidget {
  const AppChip({super.key, required this.label, this.visualDensity});
  final Widget label;
  final VisualDensity? visualDensity;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.of(context).selected,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: AppColors.of(context).divider),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: label,
          ),
        )
      : Chip(label: label, visualDensity: visualDensity);
}

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.margin})
    : color = null,
      shape = null,
      clipBehavior = null,
      filled = false;
  const AppCard.filled({
    super.key,
    required this.child,
    this.margin,
    this.color,
    this.shape,
    this.clipBehavior,
  }) : filled = true;
  final Color? color;
  final ShapeBorder? shape;
  final Clip? clipBehavior;
  final bool filled;
  final Widget child;
  final EdgeInsetsGeometry? margin;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? Padding(
          padding: margin ?? const EdgeInsets.all(4),
          child: f.Card(
            borderRadius: BorderRadius.circular(8),
            padding: EdgeInsets.zero,
            child: child,
          ),
        )
      : filled
      ? Card.filled(
          color: color,
          shape: shape,
          clipBehavior: clipBehavior,
          margin: margin,
          child: child,
        )
      : Card(margin: margin, child: child);
}

class AppTooltip extends StatelessWidget {
  const AppTooltip({super.key, required this.child, required this.message});
  final Widget child;
  final String message;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? f.Tooltip(message: message, child: child)
      : Tooltip(message: message, child: child);
}

class AppProgressRing extends StatelessWidget {
  const AppProgressRing({super.key, this.value, this.color, this.strokeWidth});
  final double? value;
  final Color? color;
  final double? strokeWidth;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? f.ProgressRing(
          value: value == null ? null : value! * 100,
          activeColor: color,
          strokeWidth: strokeWidth ?? 4.5,
        )
      : CircularProgressIndicator(
          value: value,
          color: color,
          strokeWidth: strokeWidth,
        );
}

class AppProgressBar extends StatelessWidget {
  const AppProgressBar({super.key, this.value, this.minHeight});
  final double? value;
  final double? minHeight;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? f.ProgressBar(
          value: value == null ? null : value! * 100,
          strokeWidth: minHeight ?? 4.5,
        )
      : LinearProgressIndicator(value: value, minHeight: minHeight);
}

void showAppMessage(
  BuildContext context, {
  required Widget content,
  Duration duration = const Duration(seconds: 4),
  bool replace = false,
}) {
  if (_fluent(context)) {
    f.displayInfoBar(
      context,
      duration: duration,
      builder: (_, close) => f.InfoBar(title: content, onClose: close),
    );
    return;
  }
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (replace) messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(content: content, duration: duration));
}

class AppActionChip extends StatelessWidget {
  const AppActionChip({
    super.key,
    required this.label,
    required this.onPressed,
  });
  final Widget label;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? f.Button(onPressed: onPressed, child: label)
      : ActionChip(label: label, onPressed: onPressed);
}

class AppExpansionTile extends StatelessWidget {
  const AppExpansionTile({
    super.key,
    required this.title,
    this.subtitle,
    this.shape,
    required this.children,
  });
  final Widget title;
  final Widget? subtitle;
  final ShapeBorder? shape;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? f.Expander(
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, ?subtitle],
          ),
          content: Column(mainAxisSize: MainAxisSize.min, children: children),
        )
      : ExpansionTile(
          title: title,
          subtitle: subtitle,
          shape: shape,
          children: children,
        );
}

class AppVerticalDivider extends StatelessWidget {
  const AppVerticalDivider({super.key, required this.width});
  final double width;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? Container(width: width, color: AppColors.of(context).divider)
      : VerticalDivider(width: width);
}

class AppRefreshIndicator extends StatefulWidget {
  const AppRefreshIndicator({
    super.key,
    this.indicatorKey,
    required this.onRefresh,
    required this.child,
  });
  final GlobalKey<RefreshIndicatorState>? indicatorKey;
  final RefreshCallback onRefresh;
  final Widget child;
  @override
  State<AppRefreshIndicator> createState() => _AppRefreshIndicatorState();
}

class _AppRefreshIndicatorState extends State<AppRefreshIndicator> {
  bool refreshing = false;
  @override
  Widget build(BuildContext context) {
    if (!_fluent(context)) {
      return RefreshIndicator(
        key: widget.indicatorKey,
        onRefresh: widget.onRefresh,
        child: widget.child,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        RefreshIndicator.noSpinner(
          key: widget.indicatorKey,
          onRefresh: widget.onRefresh,
          onStatusChange: (status) {
            final active = status == RefreshIndicatorStatus.refresh;
            if (mounted && refreshing != active) {
              setState(() => refreshing = active);
            }
          },
          child: widget.child,
        ),
        if (refreshing)
          const Positioned(left: 0, right: 0, top: 0, child: f.ProgressBar()),
      ],
    );
  }
}

/// Standalone status and content icons keep their original glyph outside Windows.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
  });
  final IconData? icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;
  @override
  Widget build(BuildContext context) => Icon(
    _fluent(context) ? AppIcons.of(context, icon) : icon,
    size: size,
    color: color,
    semanticLabel: semanticLabel,
  );
}
