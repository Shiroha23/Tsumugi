import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../me/me_routes.dart';
import '../../l10n/l10n.dart';

class FluentSettingsPage extends StatelessWidget {
  const FluentSettingsPage({
    super.key,
    this.section,
    this.sectionMaxLines,
    this.parents,
    this.actions = const [],
    this.selector,
    this.fill,
    this.children = const [],
    this.itemCount = 0,
    this.itemBuilder,
  }) : assert(itemBuilder == null || fill == null);

  final String? section;
  final int? sectionMaxLines;

  /// 面包屑里 [section] 前面的层级：显示文字与点击后去的路由；缺省为「设置」。
  final List<(String, String)>? parents;

  /// 标题行右侧的控件（如筛选框）。
  final List<AppPageAction> actions;
  final Widget? selector;
  final List<Widget> children;

  /// 内容末尾需要占满可见区域的控件，例如空状态。
  final Widget? fill;

  /// 跟在 [children] 后面、按需构建的长列表项：只构建可见的行。
  final int itemCount;
  final IndexedWidgetBuilder? itemBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    final insets = fluentPageInsets(context).copyWith(top: 0);
    final content = FluentContentWidth(
      child: Column(
        spacing: 4,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
    return AppPage(
      title: section == null ? context.l10n.settings : null,
      titleWidget: section == null
          ? null
          : Wrap(
              key: const ValueKey('settings-breadcrumb'),
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final (label, route)
                    in parents ?? [(context.l10n.settings, MeRoutes.root)]) ...[
                  // WinUI BreadcrumbBarItem：没有底色，悬停、按下只改文字颜色。
                  f.HyperlinkButton(
                    style: f.ButtonStyle(
                      foregroundColor: WidgetStateProperty.resolveWith(
                        (states) => states.isPressed
                            ? theme.resources.textFillColorTertiary
                            : states.isHovered
                            ? theme.resources.textFillColorSecondary
                            : theme.resources.textFillColorPrimary,
                      ),
                      backgroundColor: const WidgetStatePropertyAll(
                        Colors.transparent,
                      ),
                      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                      textStyle: WidgetStatePropertyAll(theme.typography.title),
                    ),
                    onPressed: () => context.go(route),
                    child: Text(label),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(
                      f.FluentIcons.chevron_right_med,
                      size: 12,
                      color: theme.resources.textFillColorPrimary,
                    ),
                  ),
                ],
                Text(
                  section!,
                  maxLines: sectionMaxLines,
                  overflow: sectionMaxLines == null
                      ? null
                      : TextOverflow.ellipsis,
                  style: theme.typography.title?.copyWith(
                    color: theme.resources.textFillColorPrimary,
                  ),
                ),
              ],
            ),
      actions: actions,
      fluentCaptionBackOnly: true,
      fluentTitleSelector: selector,
      body: itemBuilder != null
          ? ListView.builder(
              padding: insets.copyWith(bottom: 24),
              itemCount: itemCount + (children.isEmpty ? 0 : 1),
              itemBuilder: (context, index) {
                if (children.isNotEmpty) {
                  if (index == 0) return content;
                  index--;
                }
                // 与 [content] 里 Column 的行距 4 一致。
                return FluentContentWidth(
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: index == 0 && children.isEmpty ? 0 : 4,
                    ),
                    child: itemBuilder!(context, index),
                  ),
                );
              },
            )
          : fill == null
          ? ListView(padding: insets.copyWith(bottom: 24), children: [content])
          : CustomScrollView(
              slivers: [
                if (children.isNotEmpty)
                  SliverPadding(
                    padding: insets,
                    sliver: SliverToBoxAdapter(child: content),
                  ),
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: insets,
                    child: FluentContentWidth(child: fill!),
                  ),
                ),
              ],
            ),
    );
  }
}
