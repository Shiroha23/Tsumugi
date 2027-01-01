import 'package:cupertino_ui/cupertino_ui.dart' as c;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/explore/explore_controller.dart';
import '../features/me/me_routes.dart';
import '../features/search/search_page.dart' show SearchFieldFocus;
import '../features/search/search_routes.dart';
import '../features/source_home/source_home_routes.dart';
import '../features/sources/sources_routes.dart';
import '../shared/theme/app_tokens.dart';
import '../shared/theme/cupertino_tokens.dart';
import '../shared/ui/adaptive/adaptive.dart';
import '../shared/ui/cupertino_motion.dart';
import '../shared/ui/cupertino_pad.dart';
import '../shared/ui/scroll_to_top.dart';
import '../shared/ui/bold_text.dart';
import '../shared/widgets/app_route_page.dart';
import 'sidebar.dart';
import '../sources/repository/providers.dart';
import '../l10n/l10n.dart';

/// 用户对侧边栏的切换，横屏与竖屏各记一个；没有切换过时为 null。只在本次运行内有效。
final padSidebarProvider =
    NotifierProvider<PadSidebar, ({bool? landscape, bool? portrait})>(
      PadSidebar.new,
    );

class PadSidebar extends Notifier<({bool? landscape, bool? portrait})> {
  @override
  ({bool? landscape, bool? portrait}) build() =>
      (landscape: null, portrait: null);

  void show(bool value, {required bool landscape}) => state = landscape
      ? (landscape: value, portrait: state.portrait)
      : (landscape: state.landscape, portrait: value);
}

/// 侧边栏里的一项；`source` 带源的 id。
typedef PadEntry = ({PadItem item, String? source});

enum PadItem {
  search,
  library,
  source,
  manage,
  launcher,
  history,
  downloads,
  me,
}

/// 地址对应的导航项；作品详情等下级页为 null。
@visibleForTesting
PadEntry? padEntryOf(String path) {
  if (sidebarSourceOf(path) case final source?) {
    return (item: PadItem.source, source: source);
  }
  final item = path == SearchRoutes.path || path == SearchRoutes.tab
      ? PadItem.search
      : switch (sidebarSelection(path)) {
          SidebarItem.library => PadItem.library,
          SidebarItem.history => PadItem.history,
          SidebarItem.downloads => PadItem.downloads,
          SidebarItem.settings => PadItem.me,
          SidebarItem.sources =>
            path.startsWith(SourcesRoutes.manage)
                ? PadItem.manage
                : PadItem.launcher,
          null => null,
        };
  return item == null ? null : (item: item, source: null);
}

/// [path] 正好是某一项的首页时的那一项；下级页为 null。
PadEntry? _rootEntryOf(String path) {
  final entry = padEntryOf(path);
  return switch (entry?.item) {
        PadItem.source => path == SourceHomeRoutes.path(entry!.source!),
        PadItem.manage => path == SourcesRoutes.manage,
        PadItem.downloads => path == MeRoutes.downloads,
        PadItem.me => path == MeRoutes.root,
        null => false,
        _ => true,
      }
      ? entry
      : null;
}

Iterable<String> _paths(List<RouteMatchBase> matches) sync* {
  for (final match in matches) {
    yield* switch (match) {
      ShellRouteMatch() => _paths(match.matches),
      ImperativeRouteMatch() => [match.matches.uri.path],
      _ => [match.matchedLocation],
    };
  }
}

/// iPad 的外壳（ios.md §3.3）：侧边栏与顶部标签栏固定不动，[child] 是内容的导航器。
/// 手机布局原样显示 [child]。
class CupertinoPadFrame extends ConsumerStatefulWidget {
  const CupertinoPadFrame({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<CupertinoPadFrame> createState() => _CupertinoPadFrameState();
}

class _CupertinoPadFrameState extends ConsumerState<CupertinoPadFrame> {
  /// 各项离开时的滚动位置。换到另一项时原来的页面会被移除，回来后滚到这里（§3.3）。
  final _offsets = <PadEntry, double>{};

  /// 正在等内容加载的那一次恢复；换项或手指按下就作废。
  Object? _restoring;

  /// 离开 [from]、进入 [location] 之前调用。[from] 停在下级页时为 null。
  void _switchScroll(PadEntry? from, String location) {
    final leaving = visibleScrollPosition(context, inner: true);
    if (from != null) _offsets[from] = leaving?.pixels ?? 0;
    _restoring = null;
    final to = padEntryOf(location);
    final offset = _offsets[to] ?? 0;
    if (to == null || to == from || offset <= 0) return;
    final token = _restoring = Object();
    final waited = Stopwatch()..start();
    void restore(Duration _) {
      if (!mounted || _restoring != token) return;
      final position = visibleScrollPosition(context, inner: true);
      if (position != null &&
          position != leaving &&
          position.hasContentDimensions &&
          position.maxScrollExtent >= offset) {
        position.jumpTo(offset);
        _restoring = null;
      } else if (waited.elapsed < const Duration(seconds: 3)) {
        // 内容还没加载出来，等下一次有画面更新时再试。
        WidgetsBinding.instance.addPostFrameCallback(restore);
      }
    }

    WidgetsBinding.instance.addPostFrameCallback(restore);
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    final window = MediaQuery.sizeOf(context);
    if (!CupertinoPadScope.fits(window)) return child;

    final landscape = window.width > window.height;
    final tiles = CupertinoPadScope.tiles(window);
    final choice = ref.watch(padSidebarProvider);
    final open =
        (landscape ? choice.landscape : choice.portrait) ??
        (landscape && tiles);
    void show(bool value) =>
        ref.read(padSidebarProvider.notifier).show(value, landscape: landscape);
    // 下级页不对应任何一项，沿页面栈找来时的那一项。
    PadEntry? entry;
    final paths = _paths(
      GoRouter.of(context).routerDelegate.currentConfiguration.matches,
    ).toList();
    for (final path in paths.reversed) {
      entry = padEntryOf(path);
      if (entry != null) break;
    }
    // 浮在内容上的侧边栏选完就收起。
    void pick(String location) {
      if (!tiles && open) show(false);
      _switchScroll(paths.isEmpty ? null : _rootEntryOf(paths.last), location);
      AppPageRoute.switchPages(() => context.go(location));
    }

    void search() {
      if (entry?.item == PadItem.search) {
        SearchFieldFocus.request();
      } else {
        context.push(SearchRoutes.path);
      }
    }

    final top = MediaQuery.paddingOf(context).top;
    final tabsWidth = _PadTabs.widthOf(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): search,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): search,
      },
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: open ? 1 : 0),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : CupertinoMotion.settle,
        curve: CupertinoMotion.curve,
        builder: (context, shown, content) => Stack(
          fit: StackFit.expand,
          children: [
            CupertinoPadScope(
              sidebar: open && tiles,
              inset: tiles ? CupertinoPadScope.contentStart * shown : 0,
              tabsWidth: tabsWidth,
              child: ExcludeSemantics(
                excluding: open && !tiles,
                child: Listener(
                  onPointerDown: (_) => _restoring = null,
                  child: content,
                ),
              ),
            ),
            if (shown < 1) ...[
              Positioned(
                left: CupertinoPadScope.barEdge,
                top: top,
                child: _fade(
                  open,
                  shown,
                  _SidebarToggle(
                    label: context.l10n.showSidebar,
                    glass: true,
                    onPressed: () => show(true),
                  ),
                ),
              ),
              Positioned(
                left: (window.width - tabsWidth) / 2,
                top: top,
                width: tabsWidth,
                child: _fade(
                  open,
                  shown,
                  _PadTabs(
                    selected: switch (entry?.item) {
                      PadItem.library => 0,
                      PadItem.source || PadItem.manage || PadItem.launcher => 1,
                      PadItem.history || PadItem.downloads || PadItem.me => 2,
                      PadItem.search => 3,
                      null => null,
                    },
                    onSelect: (index) => switch (index) {
                      0 => pick('/library'),
                      1 => pick(SourcesRoutes.launcher),
                      2 => pick(MeRoutes.root),
                      _ => search(),
                    },
                  ),
                ),
              ),
            ],
            if (!tiles && open)
              GestureDetector(
                key: const ValueKey('pad-sidebar-barrier'),
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: () => show(false),
              ),
            if (shown > 0)
              Positioned(
                left: -CupertinoPadScope.contentStart * (1 - shown),
                top: 0,
                bottom: 0,
                width: CupertinoPadScope.contentStart,
                child: IgnorePointer(
                  ignoring: !open,
                  child: _PadSidebar(
                    entry: entry,
                    floating: !tiles,
                    onHide: () => show(false),
                    onPick: pick,
                    onSearch: () {
                      if (entry?.item == PadItem.search) {
                        if (!tiles) show(false);
                        SearchFieldFocus.request();
                      } else {
                        pick(SearchRoutes.path);
                      }
                    },
                  ),
                ),
              ),
          ],
        ),
        child: child,
      ),
    );
  }

  static Widget _fade(bool hidden, double shown, Widget child) => IgnorePointer(
    ignoring: hidden,
    child: ExcludeSemantics(
      excluding: hidden,
      child: Opacity(opacity: (1 - shown).clamp(0, 1), child: child),
    ),
  );
}

class _PadSidebar extends ConsumerWidget {
  const _PadSidebar({
    required this.entry,
    required this.floating,
    required this.onHide,
    required this.onPick,
    required this.onSearch,
  });

  /// 侧边栏的底色（ios.md §3.3）。系统的底色随桌面壁纸变化，这里取苹果示例的亮度。
  static const _color = c.CupertinoDynamicColor.withBrightness(
    color: Color(0xFFDCDCDC),
    darkColor: Color(0xFF141517),
  );

  final PadEntry? entry;

  /// 浮在内容上，加阴影与内容分开。
  final bool floating;
  final VoidCallback onHide;
  final ValueChanged<String> onPick;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(exploreSourcesProvider).value ?? const [];
    final sources = fluentSidebarSources(all, all.length);
    final padding = MediaQuery.paddingOf(context);
    final updates = ref
        .watch(sourceRepositoryStatusProvider)
        .values
        .whereType<SourceUpdateAvailable>()
        .length;
    Widget row(PadItem item, IconData icon, String label, VoidCallback onTap) =>
        _PadRow(
          key: ValueKey('sidebar-${item.name}'),
          icon: icon,
          label: label,
          count: item == PadItem.manage ? updates : 0,
          semanticLabel: item == PadItem.manage && updates > 0
              ? context.l10n.manageSourcesUpdates(updates)
              : null,
          selected: entry?.item == item,
          onPressed: onTap,
        );
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 21, 12, 11),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: TextStyle(
            fontSize: 17,
            letterSpacing: appleTracking(context, 17),
            height: 22 / 17,
            color: AppleColors.secondaryLabel.resolveFrom(context),
          ),
        ),
      ),
    );
    return DecoratedBox(
      key: const ValueKey('pad-sidebar'),
      decoration: BoxDecoration(
        color: _color.resolveFrom(context),
        boxShadow: [
          if (floating)
            const BoxShadow(
              color: Color(0x24000000),
              offset: Offset(0, 6),
              blurRadius: 24,
            ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.only(top: padding.top, right: 4),
              child: Align(
                alignment: Alignment.centerRight,
                child: _SidebarToggle(
                  label: context.l10n.hideSidebar,
                  onPressed: onHide,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(10, 10, 10, 12 + padding.bottom),
                children: [
                  row(
                    PadItem.search,
                    Icons.search_rounded,
                    context.l10n.search,
                    onSearch,
                  ),
                  row(
                    PadItem.library,
                    Icons.bookmark_border_rounded,
                    context.l10n.library,
                    () => onPick('/library'),
                  ),
                  heading(context.l10n.sources),
                  for (final source in sources)
                    _PadRow(
                      key: ValueKey('sidebar-source-${source.id}'),
                      initial: source.name,
                      label: source.name,
                      selected: entry?.source == source.id,
                      onPressed: () => onPick(SourceHomeRoutes.path(source.id)),
                    ),
                  row(
                    PadItem.manage,
                    Icons.grid_view_outlined,
                    context.l10n.manageSources,
                    () => onPick(SourcesRoutes.manage),
                  ),
                  heading(context.l10n.me),
                  row(
                    PadItem.history,
                    Icons.history_rounded,
                    context.l10n.history,
                    () => onPick(MeRoutes.history),
                  ),
                  row(
                    PadItem.downloads,
                    Icons.download_rounded,
                    context.l10n.downloads,
                    () => onPick(MeRoutes.downloads),
                  ),
                  row(
                    PadItem.me,
                    Icons.settings_rounded,
                    context.l10n.settings,
                    () => onPick(MeRoutes.root),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PadRow extends StatelessWidget {
  const _PadRow({
    super.key,
    this.icon,
    this.initial,
    required this.label,
    this.semanticLabel,
    this.count = 0,
    required this.selected,
    required this.onPressed,
  });

  /// 右侧的数量，0 时不显示；读屏用 [semanticLabel]。
  final int count;
  final String? semanticLabel;
  final IconData? icon;

  /// 源没有图标，用名称的首字。
  final String? initial;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final blue = AppleColors.blue.resolveFrom(context);
    final name = initial?.trim() ?? '';
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        child: c.CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          minimumSize: const Size(0, 44),
          borderRadius: BorderRadius.circular(22),
          color: selected
              ? c.CupertinoColors.secondarySystemFill.resolveFrom(context)
              : null,
          alignment: AlignmentDirectional.centerStart,
          onPressed: onPressed,
          child: Row(
            spacing: 4,
            children: [
              if (icon != null)
                SizedBox(
                  width: 34,
                  child: Center(child: AppIcon(icon, size: 22, color: blue)),
                )
              else
                Container(
                  width: 28,
                  height: 28,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.CupertinoColors.secondarySystemFill.resolveFrom(
                      context,
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: ExcludeSemantics(
                    child: Text(
                      name.isEmpty ? '?' : name.characters.first,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1,
                        fontWeight: FontWeight.w600,
                        color: blue,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  label,
                  semanticsLabel: semanticLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    letterSpacing: appleTracking(context, 17),
                    height: 22 / 17,
                    color: AppColors.of(context).text,
                  ),
                ),
              ),
              if (count > 0)
                ExcludeSemantics(
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 17,
                      letterSpacing: appleTracking(context, 17),
                      height: 22 / 17,
                      color: AppleColors.secondaryLabel.resolveFrom(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PadTabs extends StatelessWidget {
  const _PadTabs({required this.selected, required this.onSelect});

  /// 3 为搜索；没有对应的标签时为 null。
  final int? selected;
  final ValueChanged<int> onSelect;

  static List<String> _labels(AppLocalizations l10n) => [
    l10n.library,
    l10n.sources,
    l10n.me,
  ];
  static const _maxScale = 1.3;

  static TextStyle _style(BuildContext context, bool selected) => TextStyle(
    fontSize: 15,
    letterSpacing: appleTracking(context, 15),
    height: 20 / 15,
    fontWeight: systemWeight(
      context,
      selected ? FontWeight.w700 : FontWeight.w500,
    ),
  );

  /// 每项按选中时的粗体量宽度，切换时不跳动。
  static double _tabWidth(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: boldAwareStyle(
          context,
          DefaultTextStyle.of(context).style.merge(_style(context, true)),
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context)
          .clamp(maxScaleFactor: _maxScale),
    )..layout();
    final width = painter.width.ceilToDouble() + 36;
    painter.dispose();
    return width;
  }

  static double widthOf(BuildContext context) =>
      _labels(context.l10n)
          .fold(8.0 + 36, (sum, label) => sum + _tabWidth(context, label));

  @override
  Widget build(BuildContext context) {
    final blue = AppleColors.blue.resolveFrom(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget tab(int index, double width, Widget child, String label) {
      final active = index == selected;
      return MergeSemantics(
        child: Semantics(
          selected: active,
          label: context.l10n.sidebarTabLabel(label, index + 1),
          child: c.CupertinoButton(
            key: ValueKey('pad-tab-$index'),
            padding: EdgeInsets.zero,
            minimumSize: Size(width, 44),
            borderRadius: BorderRadius.circular(18),
            onPressed: () => onSelect(index),
            child: Container(
              width: width,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: !active
                    ? null
                    : dark
                    ? const Color(0x1FFFFFFF)
                    : const Color(0x0F000000),
                borderRadius: BorderRadius.circular(18),
              ),
              child: ExcludeSemantics(child: child),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 44,
      child: CupertinoGlassSurface(
        key: const ValueKey('pad-tabs'),
        radius: 22,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: _maxScale,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final (i, label) in _labels(context.l10n).indexed)
                tab(
                  i,
                  _tabWidth(context, label),
                  Text(
                    label,
                    maxLines: 1,
                    style: _style(context, i == selected).copyWith(
                      color: i == selected ? blue : AppColors.of(context).text,
                    ),
                  ),
                  label,
                ),
              tab(
                3,
                36,
                AppIcon(
                  Icons.search_rounded,
                  size: 20,
                  color: selected == 3 ? blue : AppColors.of(context).text,
                ),
                context.l10n.search,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 显示或隐藏侧边栏的按钮；[glass] 为标签栏旁边的圆钮。
class _SidebarToggle extends StatelessWidget {
  const _SidebarToggle({
    required this.label,
    required this.onPressed,
    this.glass = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final button = MergeSemantics(
      child: Semantics(
        label: label,
        child: c.CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size.square(44),
          borderRadius: BorderRadius.circular(22),
          onPressed: onPressed,
          child: CustomPaint(
            size: const Size.square(22),
            painter: _SidebarGlyph(
              glass
                  ? AppColors.of(context).text
                  : AppleColors.blue.resolveFrom(context),
            ),
          ),
        ),
      ),
    );
    return glass
        ? SizedBox.square(
            dimension: 44,
            child: CupertinoGlassSurface(radius: 22, child: button),
          )
        : button;
  }
}

/// 左侧带一栏的方框（SF Symbols 的 sidebar.left）；Material 图标只有靠右的样子。
class _SidebarGlyph extends CustomPainter {
  const _SidebarGlyph(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7;
    canvas
      ..drawRRect(
        RRect.fromLTRBR(2, 4, 20, 18, const Radius.circular(3.5)),
        paint,
      )
      ..drawLine(const Offset(8.5, 4), const Offset(8.5, 18), paint);
  }

  @override
  bool shouldRepaint(_SidebarGlyph oldDelegate) => color != oldDelegate.color;
}
