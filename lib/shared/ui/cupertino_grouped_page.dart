import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoColors, CupertinoSliverRefreshControl;
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'adaptive/adaptive.dart';
import 'app_page.dart';
import 'bold_text.dart';
import 'cupertino_layout.dart';
import 'cupertino_scroll_edge.dart';

/// iOS 以分组列表为主体的页面（docs/design/ios.md §1.1、§5）：grouped 背景，
/// 下面是一列分组。
class CupertinoGroupedPage extends StatelessWidget {
  const CupertinoGroupedPage({
    super.key,
    required this.title,
    this.actions = const [],
    this.root = false,
    this.sidebarRoot = false,
    this.onRefresh,
    this.top = 16,
    this.gap = CupertinoGroup.gap,
    required List<Widget> this.children,
  }) : slivers = null,
       edgeToEdge = false,
       listSearch = null,
       toolbar = null,
       leadingBar = null,
       status = null;

  /// 设置类页面：整页是一个 [CupertinoSettingsList]，边距由列表自己留。
  CupertinoGroupedPage.settings({
    super.key,
    required this.title,
    this.root = false,
    required List<List<CupertinoSettingsItem>> groups,
  }) : children = [CupertinoSettingsList(groups: groups)],
       edgeToEdge = true,
       actions = const [],
       sidebarRoot = false,
       onRefresh = null,
       top = 0,
       gap = CupertinoGroup.gap,
       slivers = null,
       listSearch = null,
       toolbar = null,
       leadingBar = null,
       status = null;

  /// 行数可能很多的页面，每个 sliver 是一组（[CupertinoSliverGroup]）。
  const CupertinoGroupedPage.slivers({
    super.key,
    required this.title,
    this.actions = const [],
    this.root = false,
    this.sidebarRoot = false,
    this.onRefresh,
    this.status,
    this.top = 16,
    this.gap = CupertinoGroup.gap,
    this.listSearch,
    this.toolbar,
    this.leadingBar,
    this.slivers = const [],
  }) : children = null,
       edgeToEdge = false;

  final String title;
  final List<AppPageAction> actions;

  /// 标签的根页（「我的」）：标题样式与其他根页一致，不居中。
  final bool root;
  final RefreshCallback? onRefresh;

  /// 见 [AppPage.sidebarRoot]。
  final bool sidebarRoot;

  /// 第一组上方与各组之间的间距。
  final double top;
  final double gap;

  /// 内容占满页面宽度，不加分组的左右边距。
  final bool edgeToEdge;
  final List<Widget>? children;
  final List<Widget>? slivers;

  /// 见 [AppPage.listSearch]。
  final Widget? listSearch;

  /// 见 [AppPage.toolbar]、[AppPage.leadingBar]。
  final CupertinoToolbar? toolbar;
  final AppBarItem? leadingBar;

  /// 空状态或出错提示，占满标题栏以下的空间并代替 [slivers]。
  final Widget? status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = CupertinoColors.systemGroupedBackground.resolveFrom(
      context,
    );
    final surface = CupertinoColors.secondarySystemGroupedBackground
        .resolveFrom(context);
    final physics = onRefresh == null ? null : cupertinoRefreshPhysics;
    final refresh = onRefresh == null
        ? null
        : CupertinoSliverRefreshControl(onRefresh: onRefresh);
    final slivers =
        this.slivers ??
        [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: gap,
              children: children!,
            ),
          ),
        ];
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: background,
        extensions: [
          for (final extension in theme.extensions.values)
            if (extension is! AppColors) extension,
          // 页面本身是灰的，卡片与骨架用分组行的底色。
          AppColors.of(context).copyWith(card: surface, field: surface),
        ],
        appBarTheme: theme.appBarTheme.copyWith(
          backgroundColor: background,
          centerTitle: root ? null : true,
          titleTextStyle: root
              ? null
              : theme.textTheme.titleLarge?.copyWith(
                  fontSize: 17,
                  height: 22 / 17,
                  letterSpacing: appleTracking(context, 17),
                  fontWeight: systemWeight(context, FontWeight.w600),
                  color: theme.colorScheme.onSurface,
                ),
        ),
      ),
      child: AppPage(
        title: title,
        largeTitle: root,
        grouped: true,
        sidebarRoot: sidebarRoot,
        actions: actions,
        underBar: true,
        listSearch: listSearch,
        toolbar: toolbar,
        leadingBar: leadingBar,
        body: status == null
            ? LayoutBuilder(
                builder: (context, box) {
                  final inset = edgeToEdge
                      ? 0.0
                      : cupertinoGroupInset(box.maxWidth);
                  return CustomScrollView(
                    physics: physics,
                    slivers: [
                      const SliverBarInset(),
                      ?refresh,
                      SliverPadding(
                        padding:
                            MediaQuery.paddingOf(context) +
                            EdgeInsets.fromLTRB(inset, top, inset, 30),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            for (final (i, sliver) in slivers.indexed)
                              i == 0
                                  ? sliver
                                  : SliverPadding(
                                      padding: EdgeInsets.only(top: gap),
                                      sliver: sliver,
                                    ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              )
            : CustomScrollView(
                physics: physics,
                slivers: [
                  const SliverBarInset(),
                  ?refresh,
                  SliverFillRemaining(hasScrollBody: false, child: status),
                ],
              ),
      ),
    );
  }
}
