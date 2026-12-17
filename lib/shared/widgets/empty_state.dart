import 'package:material_ui/material_ui.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;

import '../ui/adaptive/adaptive.dart';
import '../ui/platform_style.dart';
import '../ui/fluent_layout.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.description,
    this.action,
  });

  final IconData icon;
  final String message;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final theme = f.FluentTheme.of(context);
      return FluentEmptyPosition(
        top:
            fluentEmptyIconTop -
            fluentPageInsets(context).top -
            fluentHeaderHeight -
            20,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              AppIcon(
                icon,
                size: 48,
                color: theme.resources.textFillColorSecondary,
              ),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.typography.subtitle,
              ),
              if (description case final details?)
                Text(
                  details,
                  textAlign: TextAlign.center,
                  style: theme.typography.body?.copyWith(
                    color: theme.resources.textFillColorSecondary,
                  ),
                ),
              ?action,
            ],
          ),
        ),
      );
    }
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: 56, color: color),
            const SizedBox(height: 12),
            Text(
              description == null ? message : '$message\n$description',
              textAlign: TextAlign.center,
              style: TextStyle(color: color),
            ),
            ?action,
          ],
        ),
      ),
    );
  }
}
