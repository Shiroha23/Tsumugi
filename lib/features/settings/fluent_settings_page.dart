import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../me/me_routes.dart';

class FluentSettingsPage extends StatelessWidget {
  const FluentSettingsPage({super.key, this.section, required this.children});

  final String? section;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    return AppPage(
      title: section == null ? '设置' : null,
      titleWidget: section == null
          ? null
          : Wrap(
              key: const ValueKey('settings-breadcrumb'),
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                f.HyperlinkButton(
                  style: f.ButtonStyle(
                    foregroundColor: WidgetStatePropertyAll(
                      theme.resources.textFillColorSecondary,
                    ),
                    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                    textStyle: WidgetStatePropertyAll(theme.typography.title),
                  ),
                  onPressed: () => context.go(MeRoutes.root),
                  child: const Text('设置'),
                ),
                Icon(
                  f.WindowsIcons.chevron_right,
                  size: 12,
                  color: theme.resources.textFillColorTertiary,
                ),
                Text(
                  section!,
                  style: theme.typography.title?.copyWith(
                    color: theme.resources.textFillColorPrimary,
                  ),
                ),
              ],
            ),
      fluentCaptionBackOnly: true,
      fluentBodyInsets: true,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          FluentContentWidth(
            child: Column(
              spacing: 4,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}
