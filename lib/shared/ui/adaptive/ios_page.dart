import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import 'adaptive.dart';
import 'apple_native.dart';

bool isIosInterface(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.iOS ||
    AppPlatformStyle.of(context) == AppPlatformStyle.cupertinoGlass;

Color iosGroupedBackground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF000000)
    : const Color(0xFFF2F2F7);

Color iosGroupSurface(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF1C1C1E)
    : Colors.white;

bool usesIpadSidebar(BuildContext context) =>
    isIosInterface(context) && MediaQuery.sizeOf(context).shortestSide >= 600;

class IpadSidebarScope extends InheritedWidget {
  const IpadSidebarScope({
    super.key,
    required this.expanded,
    required this.toggle,
    required super.child,
  });

  final bool expanded;
  final VoidCallback toggle;

  static IpadSidebarScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<IpadSidebarScope>();

  @override
  bool updateShouldNotify(IpadSidebarScope oldWidget) =>
      expanded != oldWidget.expanded || toggle != oldWidget.toggle;
}

class IpadSidebarButton extends StatelessWidget {
  const IpadSidebarButton({super.key});

  @override
  Widget build(BuildContext context) {
    final sidebar = IpadSidebarScope.of(context);
    if (sidebar == null) return const SizedBox.shrink();
    return AppIconButton(
      label: sidebar.expanded ? '隐藏侧栏' : '显示侧栏',
      icon: const Icon(CupertinoIcons.sidebar_left),
      onPressed: sidebar.toggle,
    );
  }
}

class IosGroup extends StatelessWidget {
  const IosGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!isIosInterface(context)) return Column(children: children);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: iosGroupSurface(context),
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, child) in children.indexed) ...[
              if (index != 0)
                const Divider(height: 0.5, thickness: 0.5, indent: 16),
              child,
            ],
          ],
        ),
      ),
    );
  }
}

/// Joins lazily built rows into an inset grouped card.
class IosGroupedRow extends StatelessWidget {
  const IosGroupedRow({
    super.key,
    required this.first,
    required this.last,
    required this.child,
  });

  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!isIosInterface(context)) return child;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: iosGroupSurface(context),
        borderRadius: BorderRadius.vertical(
          top: first ? const Radius.circular(10) : Radius.zero,
          bottom: last ? const Radius.circular(10) : Radius.zero,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!first) const Divider(height: 0.5, thickness: 0.5, indent: 16),
            child,
          ],
        ),
      ),
    );
  }
}

/// Sliver navigation with a single primary scroll view on iOS.
class AppListPage extends StatelessWidget {
  const AppListPage({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.header,
    this.grouped = true,
  });

  final Widget title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? header;
  final bool grouped;

  @override
  Widget build(BuildContext context) {
    if (!isIosInterface(context)) {
      return Scaffold(
        appBar: AppBar(
          leading: appBarBackButton(context),
          title: title,
          actions: actions,
        ),
        body: body,
      );
    }
    final colors = AppColors.of(context);
    final background = grouped
        ? iosGroupedBackground(context)
        : colors.background;
    final sidebar = IpadSidebarScope.of(context);
    final trailing = [
      if (sidebar != null) const IpadSidebarButton(),
      ...?actions,
    ];
    return ValueListenableBuilder<bool>(
      valueListenable: CNAccessibility.reduceTransparency,
      builder: (context, opaque, _) => CupertinoTheme(
        data: CupertinoTheme.of(context).copyWith(
          brightness: Theme.of(context).brightness,
          primaryColor: colors.accent,
        ),
        child: _PaneStatusBarScroll(
          child: CupertinoPageScaffold(
            backgroundColor: background,
            child: Material(
              type: MaterialType.transparency,
              child: CustomScrollView(
                key: body.key,
                primary: true,
                physics: MediaQuery.disableAnimationsOf(context)
                    ? const ClampingScrollPhysics()
                    : const BouncingScrollPhysics(),
                slivers: [
                  CupertinoSliverNavigationBar(
                    backgroundColor: background.withValues(
                      alpha: opaque ? 1 : 0.75,
                    ),
                    previousPageTitle: '返回',
                    largeTitle: title,
                    trailing: trailing.isEmpty
                        ? null
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: trailing,
                          ),
                    transitionBetweenRoutes: false,
                  ),
                  if (header != null)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      sliver: SliverToBoxAdapter(child: header),
                    ),
                  ...switch (body) {
                    CustomScrollView(:final slivers) => slivers,
                    ListView(:final childrenDelegate, :final padding) => [
                      SliverPadding(
                        padding: padding ?? EdgeInsets.zero,
                        sliver: SliverList(delegate: childrenDelegate),
                      ),
                    ],
                    _ => [SliverFillRemaining(child: body)],
                  },
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: MediaQuery.paddingOf(context).bottom,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Flutter's default status-bar handler hit-tests at the screen origin.
/// A sidebar or navigation rail shifts the active scroll view away from it.
class _PaneStatusBarScroll extends StatefulWidget {
  const _PaneStatusBarScroll({required this.child});

  final Widget child;

  @override
  State<_PaneStatusBarScroll> createState() => _PaneStatusBarScrollState();
}

class _PaneStatusBarScrollState extends State<_PaneStatusBarScroll>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void deactivate() {
    WidgetsBinding.instance.removeObserver(this);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void handleStatusBarTap() {
    final controller = PrimaryScrollController.maybeOf(context);
    final box = context.findRenderObject();
    if (controller == null ||
        !controller.hasClients ||
        box is! RenderBox ||
        !box.hasSize) {
      return;
    }
    final origin = box.localToGlobal(Offset.zero);
    if (origin.dx.abs() < 1) return;
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      hit,
      box.localToGlobal(const Offset(1, 1)),
      View.of(context).viewId,
    );
    if (!hit.path.any((entry) => identical(entry.target, box))) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpTo(0);
    } else {
      controller.animateTo(
        0,
        duration: const Duration(milliseconds: 500),
        curve: Curves.linearToEaseOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
