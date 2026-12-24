import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoColors, CupertinoSliverRefreshControl;
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import 'adaptive/adaptive.dart';
import 'app_page.dart';

/// iOS 以分组列表为主体的页面（docs/design/ios.md §1.1、§5）：grouped 背景，
/// 下面是一列分组，间距 20。
class CupertinoGroupedPage extends StatelessWidget {
  const CupertinoGroupedPage({
    super.key,
    required this.title,
    this.actions = const [],
    this.root = false,
    this.onRefresh,
    this.top = 16,
    this.gap = 20,
    required List<Widget> this.children,
  }) : slivers = null,
       status = null;

  /// 行数可能很多的页面，每个 sliver 是一组（[CupertinoSliverGroup]）。
  const CupertinoGroupedPage.slivers({
    super.key,
    required this.title,
    this.actions = const [],
    this.root = false,
    this.onRefresh,
    this.status,
    this.top = 16,
    this.gap = 20,
    this.slivers = const [],
  }) : children = null;

  final String title;
  final List<AppPageAction> actions;

  /// 标签的根页（「我的」）：标题样式与其他根页一致，不居中。
  final bool root;
  final RefreshCallback? onRefresh;

  /// 第一组上方与各组之间的间距。
  final double top;
  final double gap;
  final List<Widget>? children;
  final List<Widget>? slivers;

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
    final physics = onRefresh == null
        ? null
        : const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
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
                  letterSpacing: 0,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
        ),
      ),
      child: AppPage(
        title: title,
        largeTitle: root,
        actions: actions,
        body: status == null
            ? LayoutBuilder(
                builder: (context, box) {
                  // iPad 上分组最宽 640，含左右各 32 的边距（§5.24）。
                  final inset = box.maxWidth < 600
                      ? 16.0
                      : math.max(32.0, (box.maxWidth - 640) / 2 + 32);
                  return CustomScrollView(
                    physics: physics,
                    slivers: [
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
                  ?refresh,
                  SliverFillRemaining(hasScrollBody: false, child: status),
                ],
              ),
      ),
    );
  }
}
