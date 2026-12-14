import 'package:material_ui/material_ui.dart';

import 'adaptive/adaptive.dart';
import 'platform_style.dart';

/// 标题栏操作。带角标的按钮、文字按钮和源菜单可以保留原控件。
class AppPageAction {
  const AppPageAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.overflow = false,
  }) : child = null;
  const AppPageAction.custom(Widget this.child)
    : icon = null,
      label = '',
      onPressed = null,
      overflow = false;
  final IconData? icon;
  final String label;
  final VoidCallback? onPressed;
  final bool overflow;
  final Widget? child;
}

/// 页面声明标题和操作，框架统一生成普通或固定在滚动区顶部的标题栏。
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    this.title,
    this.titleWidget,
    this.actions = const [],
    this.leading,
    this.largeTitle = false,
    this.bottom,
    required Widget this.body,
    this.floatingActionButton,
    this.toolbarHeight,
    this.onRefresh,
    this.refreshEnabled = true,
    this.inlineBar = false,
  }) : slivers = null;
  const AppPage.sliver({
    super.key,
    this.title,
    this.titleWidget,
    this.actions = const [],
    this.leading,
    this.largeTitle = false,
    this.bottom,
    required List<Widget> this.slivers,
    this.floatingActionButton,
    this.toolbarHeight,
  }) : refreshEnabled = true,
       onRefresh = null,
       body = null,
       inlineBar = false;

  final String? title;

  /// 搜索框、源标题和加载骨架。
  final Widget? titleWidget;
  final List<AppPageAction> actions;
  final Widget? leading;
  final bool largeTitle;
  final PreferredSizeWidget? bottom;
  final Widget? body;
  final List<Widget>? slivers;
  final Widget? floatingActionButton;
  final double? toolbarHeight;

  /// 详情页宽屏和错误态原本将标题栏放在正文列中。
  final bool inlineBar;
  final RefreshCallback? onRefresh;
  final bool refreshEnabled;

  @override
  Widget build(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.material
      ? _materialFrame(context)
      : _currentFrame();

  Widget _materialFrame(BuildContext context) {
    final heading = titleWidget ?? (title == null ? null : Text(title!));
    final buttons = _buttons();
    Widget refresh(Widget child) => onRefresh == null
        ? child
        : RefreshIndicator(
            notificationPredicate: (notification) =>
                refreshEnabled &&
                defaultScrollNotificationPredicate(notification),
            onRefresh: onRefresh!,
            child: child,
          );
    Widget header() => largeTitle
        ? SliverAppBar.large(
            automaticallyImplyLeading: false,
            title: heading,
            leading: leading,
            actions: buttons,
            bottom: bottom,
          )
        : SliverAppBar(
            pinned: true,
            title: heading,
            leading: leading,
            actions: buttons,
            bottom: bottom,
            toolbarHeight: toolbarHeight ?? 64,
          );
    if (slivers != null) {
      return Scaffold(
        floatingActionButton: floatingActionButton,
        body: CustomScrollView(slivers: [header(), ...slivers!]),
      );
    }
    if (largeTitle) {
      return Scaffold(
        floatingActionButton: floatingActionButton,
        body: NestedScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          headerSliverBuilder: (_, _) => [header()],
          body: refresh(body!),
        ),
      );
    }
    return Scaffold(
      floatingActionButton: floatingActionButton,
      appBar: AppBar(
        title: heading,
        leading: leading,
        actions: buttons,
        bottom: bottom,
        toolbarHeight: toolbarHeight,
      ),
      body: refresh(body!),
    );
  }

  List<Widget>? _buttons() {
    final more = actions.where((a) => a.overflow);
    return actions.isEmpty
        ? null
        : <Widget>[
            for (final a in actions)
              if (!a.overflow)
                a.child ??
                    AppIconButton(
                      label: a.label,
                      icon: Icon(a.icon),
                      onPressed: a.onPressed,
                    ),
            if (more.isNotEmpty)
              AppMenuButton<AppPageAction>(
                tooltip: '更多',
                items: [
                  for (final a in more)
                    AppMenuItem(value: a, label: a.label, icon: a.icon),
                ],
                onSelected: (a) => a.onPressed?.call(),
              ),
          ];
  }

  Widget _currentFrame() {
    final heading = titleWidget ?? (title == null ? null : Text(title!));
    final buttons = _buttons();

    if (slivers != null) {
      return Scaffold(
        floatingActionButton: floatingActionButton,
        body: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              title: heading,
              leading: leading,
              actions: buttons,
              bottom: bottom,
              toolbarHeight: toolbarHeight ?? kToolbarHeight,
            ),
            ...slivers!,
          ],
        ),
      );
    }
    final bar = AppBar(
      title: heading,
      leading: leading,
      actions: buttons,
      bottom: bottom,
      toolbarHeight: toolbarHeight,
    );
    return Scaffold(
      appBar: inlineBar ? null : bar,
      floatingActionButton: floatingActionButton,
      body: inlineBar
          ? Column(
              children: [
                bar,
                Expanded(child: body!),
              ],
            )
          : body,
    );
  }
}
