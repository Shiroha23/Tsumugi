part of 'adaptive.dart';

/// 把导航控件的参数传给第三方包（android.md §3）。
///
/// 包不识别「移除动画」：这时换成极硬的弹簧，一帧内到位。
class _ExpressiveNavigationTheme extends StatelessWidget {
  const _ExpressiveNavigationTheme({
    this.expanded = false,
    required this.child,
  });

  /// 导航轨是否为展开的样式。
  final bool expanded;
  final Widget child;

  static const _instant = m3e.M3ESpring(stiffness: 1e7, damping: 1);
  static const _spatial = m3e.M3ESpring(stiffness: 380, damping: 0.8);
  static const _effects = m3e.M3ESpring(stiffness: 1600, damping: 1);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final spatial = still ? _instant : _spatial;
    final effects = still ? _instant : _effects;
    return m3e.M3ETheme(
      data: m3e.M3EThemeData.fromMaterial(theme).copyWith(
        navigationBarTheme: m3e.M3ENavigationBarTheme(
          indicatorScaleSpring: spatial,
          indicatorFadeSpring: effects,
          activeLabelWeight: FontWeight.w600,
          focusRingThickness: 2,
          focusRingInset: 0,
          // 放大文字时栏变高，标签仍为一行，放不下时用省略号。
          scaledLabelMaxLines: 1,
          truncationTextScale: 0,
        ),
        navigationRailTheme: m3e.M3ENavigationRailTheme(
          indicatorScaleSpring: spatial,
          indicatorFadeSpring: effects,
          // 包另加的图标缩放，规范里没有。
          iconScaleSpring: _instant,
          expandedItemInset: 12,
          iconLabelGap: 12,
          indicatorFillsWidth: true,
          // 头部下方另有包固定的 8；加起来是画板的 20 与 12。
          destinationTopPadding: expanded ? 4 : 12,
          sectionHeaderSpacingTop: 16,
          labelFontSize: expanded ? 14 : 12,
          labelLineHeight: expanded ? 20 : 16,
          activeLabelWeight: FontWeight.w600,
          activeLabelColor: expanded
              ? scheme.onSecondaryContainer
              : scheme.onSurface,
          inactiveIconAndLabel: expanded
              ? scheme.onSurface
              : scheme.onSurfaceVariant,
          focusRingThickness: 2,
          focusRingInset: 0,
          truncationTextScale: 0,
        ),
      ),
      child: child,
    );
  }
}

/// 短导航栏（android.md §3）：高 64，系统手势条的留白加在下方。
class _MaterialNavigationBar extends StatelessWidget {
  const _MaterialNavigationBar({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AppNavigationDestination> destinations;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainer;
    final labels = MaterialLocalizations.of(context);
    return Material(
      color: color,
      child: SafeArea(
        top: false,
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          child: _ExpressiveNavigationTheme(
            child: m3e.M3ENavigationBar(
              size: m3e.M3ENavBarSize.small,
              autoLayout: false,
              safeArea: false,
              backgroundColor: color,
              selectedIndex: selectedIndex,
              onDestinationSelected: onDestinationSelected,
              destinations: [
                for (final (i, d) in destinations.indexed)
                  m3e.M3ENavigationBarDestination(
                    icon: d.icon,
                    selectedIcon: d.selectedIcon,
                    label: d.label,
                    // 与官方导航栏一样读出「第几个，共几个」。
                    semanticLabel:
                        '${d.label}\n'
                        '${labels.tabLabel(tabIndex: i + 1, tabCount: destinations.length)}',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 导航轨在一种状态（收起或展开）下的内容。[search] 收起时为搜索按钮，展开时为搜索栏。
typedef AppRailContent = ({
  Widget search,
  List<({String? title, List<AppNavigationDestination> destinations})> sections,
  int? selectedIndex,
  ValueChanged<int> onDestinationSelected,
});

/// 安卓的导航轨（android.md §3）：收起宽 96，展开宽 280。
///
/// 切换时宽度用 Default Spatial 弹簧，旧内容先淡出，新内容再淡入。包自己的展开动画
/// 要等宽度到位才一次换成展开的内容，所以两种状态各用一个固定的导航轨。
class AppAdaptiveRail extends StatelessWidget {
  const AppAdaptiveRail({
    super.key,
    required this.expanded,
    required this.onToggle,
    required this.collapsedContent,
    required this.expandedContent,
  });

  static const collapsedWidth = 96.0;
  static const expandedWidth = 280.0;

  final bool expanded;
  final VoidCallback onToggle;
  final AppRailContent collapsedContent;
  final AppRailContent expandedContent;

  @override
  Widget build(BuildContext context) {
    final modal = context
        .dependOnInheritedWidgetOfExactType<_ModalRailAnimation>()
        ?.notifier;
    return SafeArea(
      right: false,
      child: modal == null
          ? _SpringTo(
              target: expanded ? 1 : 0,
              spring: Springs.expressiveDefaultSpatial,
              builder: (context, t) => _layers(context, t, expanded: expanded),
            )
          : _layers(context, modal.value, expanded: modal.isForwardOrCompleted),
    );
  }

  Widget _layers(BuildContext context, double t, {required bool expanded}) {
    final progress = t.clamp(0.0, 1.0);
    final passed = expanded ? progress : 1 - progress;
    // 旧内容在前 35% 淡出，之后新内容淡入（与顶层页切换的淡出淡入一致）。
    final leaving = (1 - passed / 0.35).clamp(0.0, 1.0);
    final entering = ((passed - 0.35) / 0.65).clamp(0.0, 1.0);
    Widget layer(AppRailContent content, {required bool wide}) {
      final current = wide == expanded;
      return Positioned(
        key: ValueKey(wide),
        left: 0,
        top: 0,
        bottom: 0,
        width: wide ? expandedWidth : collapsedWidth,
        child: IgnorePointer(
          ignoring: !current,
          child: ExcludeFocus(
            excluding: !current,
            child: ExcludeSemantics(
              excluding: !current,
              child: Opacity(
                opacity: current ? entering : leaving,
                child: _Rail(content: content, expanded: wide),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: collapsedWidth + (expandedWidth - collapsedWidth) * t,
      child: ClipRect(
        child: Stack(
          children: [
            if (!expanded || leaving > 0) layer(collapsedContent, wide: false),
            if (expanded || leaving > 0) layer(expandedContent, wide: true),
            // 按钮不随内容更换，切换后键盘焦点仍在它上面。
            Positioned(
              left: 24 - 12 * t,
              top: 44 + 4 * progress,
              child: AppIconButton(
                label: expanded
                    ? context.l10n.collapseNavigation
                    : context.l10n.expandNavigation,
                icon: const Icon(Icons.menu_rounded),
                onPressed: onToggle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 临时展开时由路由的动画决定导航轨的宽度。
class _ModalRailAnimation extends InheritedNotifier<Animation<double>> {
  const _ModalRailAnimation({
    required Animation<double> super.notifier,
    required super.child,
  });
}

class _Rail extends StatelessWidget {
  const _Rail({required this.content, required this.expanded});

  final AppRailContent content;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final muted = IconThemeData(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return _ExpressiveNavigationTheme(
      expanded: expanded,
      child: m3e.M3ENavigationRail(
        type: expanded
            ? m3e.M3ENavigationRailType.alwaysExpand
            : m3e.M3ENavigationRailType.alwaysCollapse,
        expandedWidth: AppAdaptiveRail.expandedWidth,
        background: Colors.transparent,
        scrollUnder: false,
        // 按钮的位置由外层放置，这里只留出高度（48 加间距 8；展开时 56 加 8）。
        leading: Padding(
          padding: expanded
              ? const EdgeInsets.fromLTRB(12, 64, 12, 0)
              : const EdgeInsets.only(top: 56),
          child: content.search,
        ),
        selectedIndex: content.selectedIndex ?? -1,
        onDestinationSelected: content.onDestinationSelected,
        sections: [
          for (final section in content.sections)
            m3e.M3ENavigationRailSection(
              header: switch (section.title) {
                final title? => Semantics(
                  header: true,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 12),
                    child: Text(title),
                  ),
                ),
                null => null,
              },
              destinations: [
                for (final d in section.destinations)
                  m3e.M3ENavigationRailDestination(
                    icon: IconTheme.merge(data: muted, child: d.icon),
                    selectedIcon: d.selectedIcon ?? d.icon,
                    label: d.label,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// 收起的导航轨上的搜索按钮：56、圆角 16、`primaryContainer`。
class AppRailSearchButton extends StatelessWidget {
  const AppRailSearchButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: context.l10n.search,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: context.l10n.search,
        child: _TapSurface(
          color: scheme.primaryContainer,
          foreground: scheme.onPrimaryContainer,
          shape: _rounded(16),
          onTap: onPressed,
          child: SizedBox.square(
            dimension: 56,
            child: Icon(Icons.search_rounded, color: scheme.onPrimaryContainer),
          ),
        ),
      ),
    );
  }
}

/// 展开的导航轨里的搜索栏：高 56、全圆角、`surfaceContainerHigh`、文字 14。
class AppRailSearchField extends StatelessWidget {
  const AppRailSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onSubmitted,
    this.focusNode,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hintText;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodyMedium;
    final bar = SearchBar(
      controller: controller,
      focusNode: focusNode,
      hintText: hintText,
      onSubmitted: onSubmitted,
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
      // 官方把同一份内边距用在整栏和输入框两处：4 + 12 = 16，图标后再隔 12。
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12),
      ),
      leading: Padding(
        padding: const EdgeInsetsDirectional.only(start: 4),
        child: Icon(Icons.search_rounded, color: scheme.onSurfaceVariant),
      ),
      textStyle: WidgetStatePropertyAll(style),
      hintStyle: WidgetStatePropertyAll(
        style?.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
    // 包的导航轨把方向键用于切换导航项，会先于输入框收到按键；在这里先交给输入框。
    return DefaultTextEditingShortcuts(child: bar);
  }
}

/// 中等宽度下临时展开的导航轨：从收起的宽度加宽，盖在页面上方。
///
/// [builder] 返回 [AppAdaptiveRail]，它的宽度跟随路由的动画。
///
/// 用独立的路由而不用包的模态：包的模态由页面内的 `PopScope` 拦截返回键，
/// 「我的」的二级页上会先退出页面而不是先收起导航轨。
Future<void> showAppModalRail({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push(
    _ModalRailRoute(
      builder: builder,
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      reduceMotion: MediaQuery.disableAnimationsOf(context),
    ),
  );
}

class _ModalRailRoute extends PopupRoute<void> with _SpringModalRoute<void> {
  _ModalRailRoute({
    required this.builder,
    required this.capturedThemes,
    required this.barrierLabel,
    required this.reduceMotion,
  });

  final WidgetBuilder builder;
  final CapturedThemes capturedThemes;

  @override
  final String barrierLabel;
  @override
  final bool reduceMotion;

  @override
  SpringDescription get enterSpring => Springs.expressiveFastSpatial;
  @override
  SpringDescription get exitSpring => Springs.expressiveFastSpatial;

  @override
  bool get barrierDismissible => true;

  @override
  Color get barrierColor => Colors.black.withValues(alpha: 0.32);

  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : const Duration(milliseconds: 300);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => capturedThemes.wrap(
    Align(
      alignment: Alignment.centerLeft,
      child: AnimatedBuilder(
        animation: animation,
        // 底色与阴影跟随宽度变化：弹簧停下前，收起的导航轨与下面的常驻导航轨看不出差别。
        builder: (context, child) {
          final scheme = Theme.of(context).colorScheme;
          return Material(
            color: Color.lerp(
              scheme.surface,
              scheme.surfaceContainer,
              animation.value,
            ),
            elevation: 3 * animation.value,
            animationDuration: Duration.zero,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: child,
          );
        },
        child: _ModalRailAnimation(
          notifier: animation,
          child: Builder(builder: builder),
        ),
      ),
    ),
  );
}

/// 顶层页的固定搜索栏区（android.md §3）：内容滚到下方时换底色。
class AppSearchHeader extends StatelessWidget {
  const AppSearchHeader({
    super.key,
    required this.hint,
    required this.onTap,
    required this.scrolledUnder,
    this.trailing,
  });

  final String hint;
  final VoidCallback onTap;
  final bool scrolledUnder;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _SpringTo(
      target: scrolledUnder ? 1 : 0,
      spring: Springs.expressiveDefaultEffects,
      builder: (context, t) => ColoredBox(
        color: Color.lerp(
          scheme.surface,
          scheme.surfaceContainer,
          t.clamp(0, 1),
        )!,
        child: SafeArea(
          bottom: false,
          child: AppSearchEntry(
            hint: hint,
            onTap: onTap,
            trailing: trailing,
            scrolledUnder: t.clamp(0, 1),
          ),
        ),
      ),
    );
  }
}

/// 搜索视图（android.md §4.4、画板 A1-2）：高 64 的头部为返回、输入框与清除按钮，下接 1 px 分隔线。
/// [fieldKey] 加在输入框上。
class AppSearchView extends StatelessWidget {
  const AppSearchView({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onSubmitted,
    required this.onBack,
    this.autofocus = false,
    required this.body,
  });

  final Key? fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final VoidCallback onSubmitted;
  final VoidCallback onBack;
  final bool autofocus;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodyLarge!;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        backgroundColor: scheme.surfaceContainerHigh,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leading: AppIconButton(
          label: context.l10n.back,
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: onBack,
        ),
        titleSpacing: 0,
        title: TextField(
          key: fieldKey,
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => onSubmitted(),
          style: style.copyWith(color: scheme.onSurface),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: style.copyWith(color: scheme.onSurfaceVariant),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
          ),
        ),
        actions: [
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.text.isEmpty
                ? const SizedBox.shrink()
                : AppIconButton(
                    label: context.l10n.clear,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      controller.clear();
                      focusNode.requestFocus();
                    },
                  ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: ColoredBox(
            color: scheme.outlineVariant,
            child: const SizedBox(height: 1, width: double.infinity),
          ),
        ),
      ),
      body: body,
    );
  }
}
