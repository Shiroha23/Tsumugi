import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import 'adaptive/adaptive.dart';
import 'app_icons.dart';
import 'bold_text.dart';
import 'cupertino_large_title.dart';
import 'cupertino_layout.dart';
import 'cupertino_pad.dart';
import 'cupertino_scroll_edge.dart';
import 'cupertino_search_bar.dart';
import 'fluent_layout.dart';
import 'page_refresh.dart';
import 'platform_style.dart';
import '../theme/app_tokens.dart';
import '../widgets/window_class.dart';
import '../../l10n/l10n.dart';

/// 标题栏操作。带角标的按钮、文字按钮和源菜单可以保留原控件。
class AppPageAction {
  const AppPageAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.overflow = false,
  }) : child = null,
       bar = null;

  /// [bar] 是同一个操作在 iOS 导航栏里的样子，用于 iOS 的页面必须给出。
  const AppPageAction.custom(Widget this.child, {this.bar})
    : icon = null,
      label = '',
      onPressed = null,
      overflow = false;

  /// 只有 iOS 的页面使用。
  const AppPageAction.bar(AppBarItem this.bar)
    : child = null,
      icon = null,
      label = '',
      onPressed = null,
      overflow = false;
  final IconData? icon;
  final String label;
  final VoidCallback? onPressed;
  final bool overflow;
  final Widget? child;
  final AppBarItem? bar;
}

/// 页面声明标题和操作，框架统一生成普通或固定在滚动区顶部的标题栏。
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    this.title,
    this.subtitle,
    this.titleWidget,
    this.actions = const [],
    this.leading,
    this.largeTitle = false,
    this.search,
    this.bottom,
    required Widget this.body,
    this.floatingActionButton,
    this.toolbarHeight,
    this.onRefresh,
    this.refreshEnabled = true,
    this.inlineBar = false,
    this.autoSizeFluentHeader = false,
    this.fluentCaptionBackOnly = false,
    this.fluentTitleSelector,
    this.sidebarRoot = false,
    this.grouped = false,
    this.phoneLargeTitle = false,
    this.padSearch,
    this.underBar = false,
    this.ownEdges = false,
    this.listSearch,
    this.toolbar,
    this.leadingBar,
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
  }) : search = null,
       sidebarRoot = false,
       grouped = false,
       phoneLargeTitle = false,
       padSearch = null,
       underBar = true,
       ownEdges = false,
       listSearch = null,
       toolbar = null,
       leadingBar = null,
       subtitle = null,
       refreshEnabled = true,
       onRefresh = null,
       body = null,
       inlineBar = false,
       autoSizeFluentHeader = false,
       fluentCaptionBackOnly = false,
       fluentTitleSelector = null;

  final String? title;

  /// 标题下的第二行，只在安卓显示（android.md §3：标题 18、副标题 13）。
  final String? subtitle;

  /// 搜索框、源标题和加载骨架。
  final Widget? titleWidget;
  final List<AppPageAction> actions;
  final Widget? leading;
  final bool largeTitle;

  /// 安卓顶层页：窄屏时用固定的搜索栏代替标题栏，[trailing] 为栏末尾的按钮。
  final ({String hint, VoidCallback onTap, Widget? trailing})? search;
  final PreferredSizeWidget? bottom;
  final Widget? body;
  final List<Widget>? slivers;
  final Widget? floatingActionButton;
  final double? toolbarHeight;

  /// 详情页宽屏和错误态原本将标题栏放在正文列中。
  final bool inlineBar;
  final bool autoSizeFluentHeader;
  final bool fluentCaptionBackOnly;

  /// iPad：侧边栏里有这一页的入口，侧边栏显示时不放返回按钮（ios.md §3.3）。
  final bool sidebarRoot;

  /// 只在 iPhone 上用大标题（ios.md §3.2）；[largeTitle] 已包含 iPhone。
  final bool phoneLargeTitle;

  /// iPad：大标题与 640 宽的分组列表对齐。
  final bool grouped;

  /// iPad：导航栏右侧的搜索入口；[field] 非空时正在搜索，原地换成输入框。
  final ({String label, VoidCallback onTap, Widget? field})? padSearch;

  /// iOS 26 起内容从导航栏下面滚过（ios.md §3.4）：[body] 要按 [CupertinoBarInset] 让出
  /// 顶部。大标题页与 [slivers] 总是如此。
  final bool underBar;

  /// [body] 自己放 [CupertinoScrollEdges]（几个标签各滚各的，或标签栏在 [body] 里）。
  final bool ownEdges;

  /// iOS 筛选本页列表的搜索框：iPhone 浮在底部，iPad 在导航栏右侧（ios.md §4.5）。
  final Widget? listSearch;

  /// iOS 页面底部的工具栏，代替标签栏（ios.md §3.5）；配合 [CupertinoTabBarVisibility]。
  final CupertinoToolbar? toolbar;

  /// iOS 导航栏左侧的按钮，代替返回。
  final AppBarItem? leadingBar;

  /// Places the selector inside the title's trailing space.
  final Widget? fluentTitleSelector;
  final RefreshCallback? onRefresh;
  final bool refreshEnabled;

  @override
  Widget build(BuildContext context) {
    final frame = _frame(context);
    final refresh = onRefresh;
    return refresh == null
        ? frame
        : PageRefresh(onRefresh: refreshEnabled ? refresh : null, child: frame);
  }

  Widget _frame(BuildContext context) => switch (AppPlatformStyle.of(context)) {
    AppPlatformStyle.material => _materialFrame(context),
    AppPlatformStyle.cupertino => _cupertinoFrame(context),
    AppPlatformStyle.fluent => _fluentFrame(
      context,
      WindowCaptionScope.maybeOf(context)?.hasBack ?? false,
    ),
  };

  /// 导航栏按钮的外观见 docs/design/ios.md §3.2。
  Widget _cupertinoFrame(BuildContext context) =>
      CupertinoBandBuilder(builder: _cupertinoBody);

  Widget _cupertinoBody(BuildContext context, ValueNotifier<Brightness?> band) {
    final native = AppNativeControls.of(context);
    final pad = CupertinoPadScope.of(context);
    final more = [
      for (final action in actions)
        if (action.overflow && action.onPressed != null)
          AppMenuItem<VoidCallback>(
            value: action.onPressed!,
            label: action.label,
            icon: action.icon,
          ),
    ];
    final items = [
      for (final action in actions)
        if (!action.overflow)
          action.bar ??
              AppBarItem(
                label: action.label,
                icon: action.icon,
                onPressed: action.onPressed,
              ),
      if (more.isNotEmpty)
        AppBarItem(
          label: context.l10n.more,
          icon: Icons.more_horiz,
          menu: more,
        ),
    ];
    final leadingItem = switch (leading) {
      _ when leadingBar != null => leadingBar,
      _ when sidebarRoot && (pad?.sidebar ?? false) => null,
      final AppIconButton button => AppBarItem.fromButton(button),
      _
          when !largeTitle &&
              (ModalRoute.of(context)?.impliesAppBarDismissal ?? false) =>
        AppBarItem(
          label: context.l10n.back,
          icon: Icons.arrow_back,
          onPressed: () => Navigator.maybePop(context),
        ),
      _ => null,
    };
    final under = native && underBar && !inlineBar;
    final plain = titleWidget ?? (title == null ? null : Text(title!));
    final heading = plain == null || !native
        ? plain
        : CupertinoBandContent(band: band, child: plain);
    if (pad != null) {
      return _padFrame(
        context,
        pad,
        leadingItem,
        items,
        native,
        heading,
        band,
        under,
      );
    }
    if ((largeTitle || phoneLargeTitle) &&
        heading != null &&
        slivers == null &&
        bottom == null &&
        CupertinoLargeTitlePage.fits(context)) {
      return CupertinoLargeTitlePage(
        title: heading,
        leading: leadingItem,
        items: items,
        band: band,
        floatingActionButton: floatingActionButton,
        body: body!,
      );
    }
    // iOS 26 起标题与按钮在上面一行，下面留白。
    const gap = NativeBarButtons.barHeight - NativeBarButtons.rowHeight;
    final height = native
        ? NativeBarButtons.rowHeight +
              (toolbarHeight ?? kToolbarHeight) -
              kToolbarHeight
        : toolbarHeight ?? kToolbarHeight;
    Widget? leadingSlot;
    var buttons = <Widget>[];
    if (native) {
      if (leadingItem != null) leadingSlot = const SizedBox.shrink();
      if (items.isNotEmpty) {
        buttons = [
          SizedBox(width: NativeBarButtons.trailingWidth(context, items)),
        ];
      }
    } else {
      if (leadingItem != null) leadingSlot = CupertinoBarButton(leadingItem);
      buttons = [for (final item in items) CupertinoBarButton(item)];
    }
    PreferredSizeWidget appBar(Brightness? value) => AppBar(
      backgroundColor: under ? Colors.transparent : null,
      systemOverlayStyle: under
          ? CupertinoBandContent.overlayStyle(context, value)
          : null,
      title: heading,
      automaticallyImplyLeading: false,
      leading: leadingSlot,
      leadingWidth: leadingBar == null
          ? (native ? NativeBarButtons.leadingWidth : null)
          : native
          ? NativeBarButtons.leadingWidthOf(context, leadingBar!)
          : CupertinoBarButton.rowWidth(context, [leadingBar!]) + 8,
      actions: buttons,
      bottom: !native
          ? bottom
          : PreferredSize(
              preferredSize: Size.fromHeight(
                gap + (bottom?.preferredSize.height ?? 0),
              ),
              child: Padding(
                padding: const EdgeInsets.only(top: gap),
                child: bottom,
              ),
            ),
      toolbarHeight: height,
    );
    var bar = appBar(null);
    if (native) {
      bar = PreferredSize(
        preferredSize: bar.preferredSize,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            ValueListenableBuilder(
              valueListenable: band,
              builder: (_, value, _) => appBar(value),
            ),
            // 系统控件叠在标题上面，标题不必画到系统控件的上层。
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: NativeBarButtons(
                leading: leadingItem,
                items: items,
                toolbarHeight: height,
              ),
            ),
          ],
        ),
      );
    }
    final content = slivers == null
        ? body!
        : CustomScrollView(slivers: [const SliverBarInset(), ...slivers!]);
    return Scaffold(
      extendBodyBehindAppBar: under,
      appBar: inlineBar ? null : bar,
      floatingActionButton: floatingActionButton,
      body: inlineBar
          ? Column(
              children: [
                bar,
                Expanded(child: content),
              ],
            )
          : _bottom(listSearch, _edges(native, under, band, content)),
    );
  }

  /// 底部浮着 [toolbar] 或 [search]。
  Widget _bottom(Widget? search, Widget child) => switch (toolbar ?? search) {
    // 分组页的工具栏会出现和消失，外层结构要一直相同，否则列表会重建、回到顶部。
    null when !grouped => child,
    final field => CupertinoBottomSearch(
      field: field,
      height: toolbar == null ? null : CupertinoToolbar.height,
      grouped: grouped && toolbar == null,
      child: child,
    ),
  };

  /// 内容区加上滚动边缘效果；[under] 时导航栏的高度改由 [CupertinoBarInset] 给出。
  Widget _edges(
    bool native,
    bool under,
    ValueNotifier<Brightness?> band,
    Widget child,
  ) => !native
      ? child
      : Builder(
          builder: (context) => CupertinoBarInset(
            top: under ? MediaQuery.paddingOf(context).top : 0,
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: CupertinoBandScope(
                band: band,
                child: ownEdges ? child : CupertinoScrollEdges(child: child),
              ),
            ),
          ),
        );

  /// iPad 的页面框架（ios.md §3.3）：导航栏一行，大标题在它下面。
  Widget _padFrame(
    BuildContext context,
    CupertinoPadScope pad,
    AppBarItem? leadingItem,
    List<AppBarItem> items,
    bool native,
    Widget? heading,
    ValueNotifier<Brightness?> band,
    bool under,
  ) {
    final theme = Theme.of(context);
    final insets = cupertinoPageInsets(context);
    final width = MediaQuery.sizeOf(context).width - pad.inset;
    // 有标签栏时，中间是标签栏，最左是展开侧边栏的按钮。
    final start =
        CupertinoPadScope.barEdge +
        (pad.sidebar ? 0 : CupertinoPadScope.toggleExtent);
    final side = pad.sidebar
        ? double.infinity
        : (width - pad.tabsWidth) / 2 - 12;
    double itemsWidth(List<AppBarItem> items) => items.isEmpty
        ? 0
        : native
        ? NativeBarButtons.trailingWidth(context, items) -
              NativeBarButtons.margin
        : CupertinoBarButton.rowWidth(context, items) + 8;
    final search =
        padSearch ??
        (listSearch == null
            ? null
            : (label: '', onTap: () {}, field: listSearch));
    final roomy =
        side - CupertinoPadScope.barEdge - itemsWidth(items) >=
        CupertinoBarSearchEntry.width;
    final barItems = [
      if (search != null && search.field == null && !roomy)
        AppBarItem(
          label: search.label,
          icon: Icons.search,
          onPressed: search.onTap,
        ),
      ...items,
    ];
    final trailing = CupertinoPadScope.barEdge + itemsWidth(barItems);
    final leadingEnd = leadingItem == null
        ? start
        : leadingBar == null
        ? start + 44 + 12
        : start + itemsWidth([leadingItem]) + 4;
    final scaler = MediaQuery.textScalerOf(context);
    const titleSize = 34.0;
    // 下面固定的分段控件自己上方有 6，合起来相距 26（ios.md §3.2）。
    final titleHeight = largeTitle && heading != null
        ? scaler.scale(titleSize) * 41 / titleSize +
              CupertinoLargeTitlePage.titleGap +
              (bottom == null ? 0 : 2)
        : 0.0;
    final below = search?.field != null && !roomy
        ? PreferredSize(
            preferredSize: const Size.fromHeight(52),
            child: Padding(
              padding: insets.copyWith(bottom: 8),
              child: search!.field,
            ),
          )
        : bottom;
    final inline = largeTitle || heading == null
        ? null
        : Semantics(
            header: true,
            child: DefaultTextStyle.merge(
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 15,
                height: 20 / 15,
                letterSpacing: appleTracking(context, 15),
                fontWeight: systemWeight(context, FontWeight.w600),
                color: theme.colorScheme.onSurface,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: heading,
              ),
            ),
          );
    final margin = math.max(leadingEnd, trailing);
    final row = Container(
      height: CupertinoPadScope.barHeight,
      padding: const EdgeInsets.only(
        bottom: CupertinoPadScope.barHeight - NativeBarButtons.rowHeight,
      ),
      child: Stack(
        // 系统工具栏自带的边距比 [CupertinoPadScope.barEdge] 宽，要伸出去。
        clipBehavior: Clip.none,
        children: [
          if (inline != null)
            pad.sidebar
                ? Positioned.fill(
                    left: margin,
                    right: margin,
                    child: Center(child: inline),
                  )
                : Positioned(
                    left: leadingEnd,
                    width: math.max(0, side - leadingEnd),
                    top: 0,
                    bottom: 0,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: inline,
                    ),
                  ),
          if (native)
            Positioned.fill(
              left: start - NativeBarButtons.margin,
              right: CupertinoPadScope.barEdge - NativeBarButtons.margin,
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: NativeBarButtons(
                  leading: leadingItem,
                  items: barItems,
                  toolbarHeight: NativeBarButtons.rowHeight,
                ),
              ),
            )
          else ...[
            if (leadingItem != null)
              Positioned(
                left: start,
                top: 0,
                bottom: 0,
                child: Center(child: CupertinoBarButton(leadingItem)),
              ),
            Positioned(
              right: CupertinoPadScope.barEdge,
              top: 0,
              bottom: 0,
              child: Row(
                children: [
                  for (final item in barItems) CupertinoBarButton(item),
                ],
              ),
            ),
          ],
          if (search != null && roomy)
            Positioned(
              right: trailing,
              width: CupertinoBarSearchEntry.width,
              top: 0,
              bottom: 0,
              child: Center(
                child:
                    search.field ??
                    CupertinoBarSearchEntry(
                      label: search.label,
                      onTap: search.onTap,
                    ),
              ),
            ),
        ],
      ),
    );
    // 根页的大标题随内容收起；下面固定着分段控件或搜索框的页，标题也固定。
    if (largeTitle &&
        heading != null &&
        titleWidget == null &&
        slivers == null &&
        below == null) {
      return CupertinoLargeTitlePage(
        title: heading,
        pad: (
          height: CupertinoPadScope.barHeight,
          start: pad.inset,
          inlineStart: pad.inset + (pad.sidebar ? margin : leadingEnd),
          inlineEnd: pad.sidebar ? margin : width - side,
          inlineAlignment: pad.sidebar
              ? Alignment.center
              : Alignment.centerLeft,
          bar: Padding(
            padding: EdgeInsets.only(left: pad.inset),
            child: SafeArea(bottom: false, child: row),
          ),
        ),
        band: band,
        floatingActionButton: floatingActionButton,
        body: body!,
      );
    }
    final bar = PreferredSize(
      preferredSize: Size.fromHeight(
        CupertinoPadScope.barHeight +
            titleHeight +
            (below?.preferredSize.height ?? 0),
      ),
      child: Material(
        type: under ? MaterialType.transparency : MaterialType.canvas,
        color: theme.appBarTheme.backgroundColor,
        child: Padding(
          padding: EdgeInsets.only(left: pad.inset),
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                row,
                if (titleHeight > 0)
                  Container(
                    height: titleHeight,
                    alignment: Alignment.topLeft,
                    padding: insets,
                    child: Semantics(
                      header: true,
                      child: DefaultTextStyle.merge(
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: titleSize,
                          height: 41 / titleSize,
                          letterSpacing: appleTracking(context, titleSize),
                          fontWeight: systemWeight(context, FontWeight.w700),
                          color: theme.colorScheme.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        child: heading!,
                      ),
                    ),
                  ),
                if (below != null)
                  SizedBox(height: below.preferredSize.height, child: below),
              ],
            ),
          ),
        ),
      ),
    );
    return Scaffold(
      extendBodyBehindAppBar: under,
      appBar: bar,
      floatingActionButton: floatingActionButton,
      body: Padding(
        padding: EdgeInsets.only(left: pad.inset),
        child: _bottom(
          null,
          _edges(
            native,
            under,
            band,
            slivers == null
                ? body!
                : CustomScrollView(
                    slivers: [const SliverBarInset(), ...slivers!],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _materialFrame(BuildContext context) {
    final heading =
        titleWidget ??
        switch ((title, subtitle)) {
          (final title?, final subtitle?) => AppPageTitle(title, subtitle),
          (final title?, _) => Text(title),
          _ => null,
        };
    // 返回按钮占 56，标题紧接其后；没有按钮时与下方的分组小标题对齐。
    final hasLeading =
        leading != null ||
        !largeTitle &&
            (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);
    final titleSpacing = hasLeading
        ? 0.0
        : WindowClass.of(context) == WindowClass.compact
        ? 20.0
        : 12.0;
    final buttons = _buttons(context);
    Widget refresh(Widget child) => onRefresh == null
        ? child
        : AppRefreshIndicator(
            enabled: refreshEnabled,
            onRefresh: onRefresh!,
            child: child,
          );
    if (slivers != null) {
      return Scaffold(
        floatingActionButton: floatingActionButton,
        body: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              automaticallyImplyLeading: !largeTitle,
              title: heading,
              titleSpacing: titleSpacing,
              leading: leading,
              actions: buttons,
              bottom: bottom,
              toolbarHeight: toolbarHeight ?? 64,
            ),
            ...slivers!,
          ],
        ),
      );
    }
    if (search != null) {
      // 搜索入口在窄屏的页面顶部，更宽时在导航轨里（docs/design/android.md §3）。
      if (WindowClass.of(context) == WindowClass.compact) {
        return _MaterialSearchPage(search: search!, body: refresh(body!));
      }
      if (buttons == null) {
        return Scaffold(body: SafeArea(bottom: false, child: refresh(body!)));
      }
    }
    return Scaffold(
      floatingActionButton: floatingActionButton,
      appBar: AppBar(
        automaticallyImplyLeading: !largeTitle,
        title: heading,
        titleSpacing: titleSpacing,
        leading: leading,
        actions: buttons,
        bottom: bottom,
        toolbarHeight: toolbarHeight,
      ),
      body: refresh(body!),
    );
  }

  List<Widget>? _buttons(BuildContext context) {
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
                tooltip: context.l10n.more,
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
        tooltip: context.l10n.more,
        icon: KeyTipScope.wrap(
          context,
          'M',
          show,
          Icon(f.WindowsIcons.more, semanticLabel: context.l10n.more),
        ),
        onPressed: show,
      ),
    );
  }

  Widget _fluentFrame(BuildContext context, bool captionBack) {
    final pageLeading = switch (leading) {
      AppIconButton(icon: Icon(icon: Icons.arrow_back)) when captionBack =>
        null,
      _ => leading,
    };
    final heading = titleWidget ?? (title == null ? null : Text(title!));
    final buttons = actions.isEmpty ? null : [_commands(context)];
    final style = f.FluentTheme.of(context).typography.title;

    if (slivers == null && heading != null && !inlineBar) {
      final insets = fluentPageInsets(context);
      final title = DefaultTextStyle.merge(style: style, child: heading);
      // 旧版标题栏没有返回按钮：可返回时在页头补一个，与 AppBar 的默认行为一致。
      final headerLeading =
          pageLeading ??
          (!fluentCaptionBackOnly &&
                  !captionBack &&
                  (ModalRoute.canPopOf(context) ?? false)
              ? AppIconButton(
                  label: context.l10n.back,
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
      // 标题行高 52：控件行至少 36，上下各 8。选择栏的点击区伸进标题行底部，
      // 让两行文字的中线相差 43（画板）。
      const headerPadding = 8.0;
      const selectorTopGap = 1.0;
      // The canvas puts the first section right under the SelectorBar; the
      // section itself brings its own top spacing.
      const selectorBottomGap = 0.0;
      final selector = fluentTitleSelector;
      return Scaffold(
        floatingActionButton: floatingActionButton,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: insets.copyWith(
                top: headerPadding,
                bottom: selector != null
                    ? selectorTopGap
                    : headerPadding + fluentHeaderGap,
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
                          minHeight: fluentHeaderHeight - 2 * headerPadding,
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
            Expanded(child: body!),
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

/// 安卓带副标题的标题（android.md §3）：标题 18，副标题 13。
class AppPageTitle extends StatelessWidget {
  const AppPageTitle(this.title, this.subtitle, {super.key});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 18, height: 1.33),
      ),
      Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.of(context).supporting,
      ),
    ],
  );
}

/// 安卓手机的顶层页：固定的搜索栏在上，内容在下。
class _MaterialSearchPage extends StatefulWidget {
  const _MaterialSearchPage({required this.search, required this.body});

  final ({String hint, VoidCallback onTap, Widget? trailing}) search;
  final Widget body;

  @override
  State<_MaterialSearchPage> createState() => _MaterialSearchPageState();
}

class _MaterialSearchPageState extends State<_MaterialSearchPage> {
  bool _scrolled = false;

  bool _update(ScrollMetrics metrics, int depth) {
    if (depth == 0 && metrics.axis == Axis.vertical) {
      final scrolled = metrics.extentBefore > 0;
      if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        AppSearchHeader(
          hint: widget.search.hint,
          onTap: widget.search.onTap,
          trailing: widget.search.trailing,
          scrolledUnder: _scrolled,
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            // 内容变短时没有滚动通知，只有尺寸变化的通知。
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (n) => _update(n.metrics, n.depth),
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) => _update(n.metrics, n.depth),
                child: widget.body,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
