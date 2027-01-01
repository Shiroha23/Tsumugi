import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;

import '../theme/app_tokens.dart';
import '../ui/adaptive/adaptive.dart';
import '../ui/bold_text.dart';
import '../ui/cupertino_large_title.dart';
import '../ui/cupertino_pad.dart';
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

/// iOS 的空状态与出错页（docs/design/ios.md §4.6）：图标 48、标题 22 Semibold、说明
/// 22 Medium。在屏幕顶到底部按钮（没有时为内容区底边）之间居中，内容太高时可滚动。
/// 手机上 [primary] 固定在底部。
class CupertinoStatusView extends StatelessWidget {
  const CupertinoStatusView({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.primary,
    this.actions = const [],
    this.areaTop,
    this.top,
    this.inline = false,
  });

  final IconData icon;
  final String title;
  final String? description;

  /// 主按钮。
  final Widget? primary;

  /// 其余按钮，纯文字。有主按钮时排在它下面。
  final List<Widget> actions;

  /// 本区域顶部在屏幕上的位置，缺省为导航栏或大标题的下缘。
  final double? areaTop;

  /// 上方还有其他内容时，图标到本区域顶部的距离，不再按屏幕居中。
  final double? top;

  /// 放在高度不受限的列表里：主按钮跟在说明后面，不固定在底部。
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final window = MediaQuery.sizeOf(context);
    final pinned =
        primary != null &&
        !inline &&
        window.height >= 480 &&
        !CupertinoPadScope.fits(window);
    TextStyle style(FontWeight weight, Color color) => TextStyle(
      fontSize: 22,
      height: 26 / 22,
      letterSpacing: appleTracking(context, 22),
      fontWeight: systemWeight(context, weight),
      color: color,
    );
    final below = pinned ? const <Widget>[] : [?primary, ...actions];
    final above =
        areaTop ??
        CupertinoContentTop.of(context) ??
        MediaQuery.viewPaddingOf(context).top + kToolbarHeight;
    final content = FluentEmptyPosition(
      top: top ?? 0,
      // 底部按钮上方留了 8；没有按钮时，内容区可能伸到标签栏下面。
      centerOffset: top != null
          ? null
          : pinned
          ? 8 - above
          : -above - MediaQuery.paddingOf(context).bottom,
      centerWhenShort: true,
      reserveTop: top != null,
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(horizontal: 52),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: 48, color: colors.textSecondary),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: style(FontWeight.w600, colors.text),
            ),
            if (description case final description?)
              Text(
                description,
                textAlign: TextAlign.center,
                style: style(FontWeight.w500, colors.textSecondary),
              ),
            if (below.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Column(children: below),
              ),
          ],
        ),
      ),
    );
    if (!pinned) return content;
    return Column(
      children: [
        Expanded(child: content),
        Padding(
          padding: EdgeInsets.fromLTRB(
            36,
            8,
            36,
            // 标签栏上方 16；系统玻璃标签栏的安全区已含上方 14 的空位。
            math.max(
              36,
              MediaQuery.paddingOf(context).bottom +
                  (AppNativeControls.of(context) ? 2 : 16),
            ),
          ),
          child: Column(
            spacing: 8,
            children: [
              CupertinoBottomAction(child: primary!),
              ...actions,
            ],
          ),
        ),
      ],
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
    // 没有单独的说明时，首个换行之后的文字是说明。
    final split = description == null ? message.indexOf('\n') : -1;
    final title = split < 0 ? message : message.substring(0, split);
    final details = split < 0 ? description : message.substring(split + 1);
    return AppPlatformStyle.of(context) == AppPlatformStyle.material
        ? MaterialStatusView(
            icon: icon,
            title: title,
            description: details,
            actions: [?action],
          )
        : CupertinoStatusView(
            icon: icon,
            title: title,
            description: details,
            actions: [?action],
          );
  }
}
