import 'package:material_ui/material_ui.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;

import '../ui/adaptive/adaptive.dart';
import '../ui/platform_style.dart';
import '../ui/fluent_layout.dart';

/// 安卓的空状态与出错页（android.md §5、画板 A2-1、A2-6）：图标容器 72、标题 22、说明 14，
/// 从内容区顶部往下 [top] 开始；高度不够时居中，再不够时可滚动。
class MaterialStatusView extends StatelessWidget {
  const MaterialStatusView({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.actions = const [],
    this.top = 160,
  });

  final IconData icon;
  final String title;
  final String? description;
  final List<Widget> actions;
  final double top;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return FluentEmptyPosition(
      top: top,
      centerWhenShort: true,
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(icon, size: 32, color: scheme.primary),
            ),
            Text(
              title,
              textAlign: TextAlign.center,
              style: text.titleLarge?.copyWith(color: scheme.onSurface),
            ),
            if (description case final description?)
              Text(
                description,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  height: 1.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            if (actions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: actions,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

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
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      // 没有单独的说明时，首个换行之后的文字是说明。
      final split = description == null ? message.indexOf('\n') : -1;
      return MaterialStatusView(
        icon: icon,
        title: split < 0 ? message : message.substring(0, split),
        description: split < 0 ? description : message.substring(split + 1),
        actions: [?action],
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
