import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import 'adaptive/adaptive.dart';
import 'app_icons.dart';
import 'fluent_layout.dart';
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
    this.autoSizeFluentHeader = false,
    this.fluentCaptionBackOnly = false,
    this.fluentBodyInsets = false,
    this.fluentTitleSelector,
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
       inlineBar = false,
       autoSizeFluentHeader = false,
       fluentCaptionBackOnly = false,
       fluentBodyInsets = false,
       fluentTitleSelector = null;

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
  final bool autoSizeFluentHeader;
  final bool fluentCaptionBackOnly;
  final bool fluentBodyInsets;

  /// Places the selector inside the title's trailing space.
  final Widget? fluentTitleSelector;
  final RefreshCallback? onRefresh;
  final bool refreshEnabled;

  @override
  Widget build(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.material
      ? _materialFrame(context)
      : _currentFrame(
          context,
          WindowCaptionScope.maybeOf(context)?.hasBack ?? false,
        );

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

  Widget _commands(BuildContext context) {
    const letters = 'ABCFJKNOPVX';
    f.CommandBarItem command(int index, AppPageAction action) {
      final letter = index < letters.length ? letters[index] : null;
      if (action.child case final child?) {
        return f.CommandBarBuilderItem(
          wrappedItem: const f.CommandBarButton(onPressed: null),
          builder: (_, _, _) =>
              letter == null ? child : CommandKey(letter: letter, child: child),
        );
      }
      final icon = Icon(
        AppIcons.of(context, action.icon),
        semanticLabel: action.overflow ? null : action.label,
      );
      return f.CommandBarButton(
        icon: letter == null
            ? icon
            : KeyTipScope.wrap(context, letter, action.onPressed, icon),
        tooltip: action.overflow ? null : action.label,
        label: Text(action.label),
        onPressed: action.onPressed,
      );
    }

    return f.CommandBar(
      isCompact: true,
      overflowBehavior: f.CommandBarOverflowBehavior.noWrap,
      primaryItems: [
        for (final (i, a) in actions.indexed)
          if (!a.overflow) command(i, a),
      ],
      secondaryItems: [
        for (final (i, a) in actions.indexed)
          if (a.overflow) command(i, a),
      ],
      overflowItemBuilder: (show) => f.CommandBarButton(
        tooltip: '更多',
        icon: KeyTipScope.wrap(
          context,
          'M',
          show,
          const Icon(f.WindowsIcons.more, semanticLabel: '更多'),
        ),
        onPressed: show,
      ),
    );
  }

  Widget _currentFrame(BuildContext context, bool captionBack) {
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final pageLeading = switch (leading) {
      AppIconButton(icon: Icon(icon: Icons.arrow_back)) when captionBack =>
        null,
      _ => leading,
    };
    final heading = titleWidget ?? (title == null ? null : Text(title!));
    final buttons = fluent && actions.isNotEmpty
        ? [_commands(context)]
        : _buttons();
    final style = fluent ? f.FluentTheme.of(context).typography.title : null;

    if (fluent && slivers == null && heading != null && !inlineBar) {
      final insets = fluentPageInsets(context);
      final title = DefaultTextStyle.merge(style: style, child: heading);
      // 旧版标题栏没有返回按钮：可返回时在页头补一个，与 AppBar 的默认行为一致。
      final headerLeading =
          pageLeading ??
          (!fluentCaptionBackOnly && !captionBack && Navigator.canPop(context)
              ? AppIconButton(
                  label: '返回',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => Navigator.maybePop(context),
                )
              : null);
      final customActions =
          actions.isNotEmpty && actions.every((action) => action.child != null);
      final commands = customActions
          ? <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.end,
                children: [
                  for (final (index, action) in actions.indexed)
                    CommandKey(
                      letter: 'ABCFJKNOPVX'[index % 11],
                      child: action.child!,
                    ),
                ],
              ),
            ]
          : buttons ?? const <Widget>[];
      const headerGap = 20.0;
      const selectorTopGap = 1.0;
      // The canvas puts the first section right under the SelectorBar; the
      // section itself brings its own top spacing.
      const selectorBottomGap = 2.0;
      final selector = fluentTitleSelector;
      return Scaffold(
        floatingActionButton: floatingActionButton,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: insets.copyWith(
                bottom: selector != null ? selectorTopGap : headerGap,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final stacked =
                      commands.isNotEmpty && constraints.maxWidth < 480;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: fluentHeaderHeight,
                        ),
                        child: Row(
                          spacing: 8,
                          children: [
                            ?headerLeading,
                            Expanded(child: title),
                            if (!stacked)
                              for (final command in commands)
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: constraints.maxWidth * .75,
                                  ),
                                  child: Align(
                                    widthFactor: 1,
                                    alignment: Alignment.centerRight,
                                    child: command,
                                  ),
                                ),
                          ],
                        ),
                      ),
                      if (stacked) ...commands,
                    ],
                  );
                },
              ),
            ),
            if (selector != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  insets.left,
                  0,
                  insets.right,
                  selectorBottomGap,
                ),
                child: selector,
              ),
            ?bottom,
            Expanded(
              child: fluentBodyInsets
                  ? Padding(
                      padding: EdgeInsets.symmetric(horizontal: insets.left),
                      child: body!,
                    )
                  : body!,
            ),
          ],
        ),
      );
    }
    if (slivers != null) {
      return Scaffold(
        floatingActionButton: floatingActionButton,
        body: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              title: heading,
              titleTextStyle: style,
              automaticallyImplyLeading: !captionBack,
              leading: pageLeading,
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
      titleTextStyle: style,
      automaticallyImplyLeading: !captionBack,
      leading: pageLeading,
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
