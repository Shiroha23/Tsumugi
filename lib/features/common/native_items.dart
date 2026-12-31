import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/native/native_source_error.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../../sources/registry/providers.dart';
import '../sources/source_actions.dart';
import 'paged_feed.dart';
import 'search_item_grid.dart';

// 源应用、源主页与源内搜索共用的 SwiftUI 内容（docs/design/ios.md §13）。

/// 导航栏左侧的返回按钮。
BloomNativeNode nativeBackButton(BuildContext context) => BloomNativeButton(
  label: context.l10n.back,
  style: BloomNativeButtonStyle.automatic,
  onPressed: () => context.canPop() ? context.pop() : context.go('/sources'),
  child: BloomNativeSymbol(
    'chevron.backward',
    size: 17,
  ).accessibility(label: context.l10n.back),
);

/// 导航栏右侧的源菜单，条目与 Flutter 的 `SourceMenu` 相同。
BloomNativeNode nativeSourceMenu(
  BuildContext context,
  WidgetRef ref,
  InstalledSource source, {
  VoidCallback? onRefresh,
}) {
  final l10n = context.l10n;
  final actions = SourceActions(context, ref);
  BloomNativeNode item(
    String label,
    String icon,
    VoidCallback onPressed, {
    bool destructive = false,
  }) => BloomNativeButton(
    key: icon,
    label: label,
    icon: icon,
    style: BloomNativeButtonStyle.automatic,
    role: destructive
        ? BloomNativeButtonRole.destructive
        : BloomNativeButtonRole.normal,
    onPressed: onPressed,
  );
  return BloomNativeMenu(
    label: '',
    icon: 'ellipsis',
    children: [
      if (onRefresh != null) item(l10n.refresh, 'arrow.clockwise', onRefresh),
      item(
        l10n.loginOrOpenWeb,
        'safari',
        () => actions.openLogin(source).ignore(),
      ),
      if (SourceActions.hasSettings(source))
        item(
          l10n.sourceSettings,
          'slider.horizontal.3',
          () => actions.openSettings(source).ignore(),
        ),
      item(
        l10n.clearCookiesAndLogin,
        'xmark.circle',
        () => actions.confirmClearSession(source).ignore(),
        destructive: true,
      ),
    ],
  ).accessibility(label: l10n.sourceMenu);
}

/// 横滑的一行选项，选中的为强调色。
BloomNativeNode nativeChips(
  BuildContext context,
  List<({String label, bool selected, VoidCallback? onTap})> chips,
) => nativeShelf(
  spacing: 8,
  children: [
    for (final (i, chip) in chips.indexed)
      BloomNativeButton(
        // 选项可能重名。
        key: '$i/${chip.label}',
        label: chip.label,
        style: BloomNativeButtonStyle.plain,
        onPressed: chip.onTap,
        child: _pill(
          context,
          chip.label,
          height: 34,
          inset: 14,
          style: BloomNativeTextStyle.subheadline,
          selected: chip.selected,
        ),
      ),
  ],
);

/// 不能点的标签（详情的题材）：高 28、字号 13、间距 6，一行放不下时换行（ios.md §4.4）。
/// 包里没有会换行的容器，按文字宽度先分好行。
BloomNativeNode nativeTags(
  BuildContext context,
  List<String> tags, {
  required double width,
}) {
  final rows = <List<BloomNativeNode>>[];
  var used = 0.0;
  for (final (i, tag) in tags.indexed) {
    final size = nativeTextWidth(context, tag, size: 13) + 2 * 12;
    if (rows.isEmpty || used + 6 + size > width) {
      rows.add([]);
      used = size;
    } else {
      used += 6 + size;
    }
    rows.last.add(
      _pill(
        context,
        tag,
        height: 28,
        inset: 12,
        style: BloomNativeTextStyle.footnote,
      ).accessibility(label: tag, identifier: 'tag-$i'),
    );
  }
  return nativeInset(
    width,
    BloomNativeColumn(
      spacing: 6,
      children: [
        for (final (i, row) in rows.indexed)
          BloomNativeRow(key: '$i', spacing: 6, children: row),
      ],
    ),
  );
}

BloomNativeNode _pill(
  BuildContext context,
  String label, {
  required double height,
  required double inset,
  required BloomNativeTextStyle style,
  bool selected = false,
}) {
  final colors = AppColors.of(context);
  final scaled = MediaQuery.textScalerOf(context).scale(height);
  final edge = BloomNativeSpacer(minLength: 0).frame(width: inset, height: 0);
  return BloomNativeRow(
        spacing: 0,
        children: [
          edge,
          BloomNativeText(
            label,
            style: style,
            bold: selected,
            color: selected ? colors.onAccent : null,
            maxLines: 1,
          ),
          edge,
        ],
      )
      .frame(height: scaled)
      .background(selected ? colors.accent : colors.card)
      .clip(cornerRadius: scaled / 2);
}

/// 内容页上的列表：直接铺在页面上，没有底色与圆角，只有行间的分隔线（ios.md §4.3）。
/// 分隔线从文字开始，[inset] 为文字前面的宽度。
///
/// [lazy] 给行数很多的列表：滚到附近才生成。
BloomNativeNode nativePlainList(
  BuildContext context,
  List<BloomNativeNode> rows, {
  double inset = 0,
  bool lazy = false,
}) {
  final children = [
    for (final (i, row) in rows.indexed) ...[
      if (i > 0)
        BloomNativeRow(
          key: 'divider-$i',
          spacing: 0,
          children: [
            if (inset > 0)
              BloomNativeSpacer(minLength: 0).frame(width: inset, height: 0),
            BloomNativeSpacer(minLength: 0)
                .frame(height: 0.5)
                .frame(expandWidth: true)
                .background(AppColors.of(context).divider),
          ],
        ),
      row,
    ],
  ];
  return lazy
      ? BloomNativeLazyVStack(spacing: 0, children: children)
      : BloomNativeColumn(spacing: 0, children: children);
}

/// [nativePlainList] 里可点的一行。行自带底色：系统按钮只有画了东西的地方点得到，
/// 没有底色时文字之间的空白点了没有反应。
BloomNativeNode nativePlainButton(
  BuildContext context, {
  required String key,
  required String label,
  required VoidCallback onTap,
  required BloomNativeNode child,
  double gap = 15,
}) => BloomNativeButton(
  key: key,
  label: label,
  style: BloomNativeButtonStyle.plain,
  onPressed: onTap,
  child: BloomNativeColumn(
    spacing: 0,
    children: [
      BloomNativeSpacer(minLength: 0).frame(height: gap),
      child,
      BloomNativeSpacer(minLength: 0).frame(height: gap),
    ],
  ).background(AppColors.of(context).background),
);

/// 条目的列表行；[rank] 为排名，从 1 开始。
BloomNativeNode nativeItemRow(
  BuildContext context,
  WidgetRef ref, {
  required String key,
  required String sourceId,
  required SearchItem item,
  required VoidCallback onTap,
  int? rank,
}) => nativePlainButton(
  context,
  key: key,
  label: item.title,
  onTap: onTap,
  // 封面 56，行高 72。
  gap: 8,
  child: nativeItemLabel(
    context,
    ref,
    sourceId: sourceId,
    cover: item.cover,
    headers: item.coverHeaders,
    title: item.title,
    subtitle: item.subtitle ?? item.tags.join(' · '),
    subtitleLines: 1,
    rank: rank,
  ),
);

/// 封面网格。
BloomNativeNode nativeItemGrid(
  BuildContext context,
  WidgetRef ref, {
  required String sourceId,
  required List<SearchItem> items,
  required CoverShape shape,
  required double width,
  required ValueChanged<SearchItem> onTap,
}) {
  final grid = cupertinoCoverGrid(context, width, shape: shape);
  final gap = grid.crossAxisSpacing;
  return BloomNativeLazyGrid(
    count: grid.crossAxisCount,
    spacing: gap,
    children: [
      for (final (i, item) in items.indexed)
        nativeCoverCell(
          context,
          ref,
          // 源可能返回重复的条目，标识里带上序号。
          key: '$i/${item.id}',
          sourceId: sourceId,
          title: item.title,
          cover: item.cover,
          headers: item.coverHeaders,
          width: gridColumnWidth(width, grid.crossAxisCount, gap),
          ratio: shape.aspectRatio,
          onTap: () => onTap(item),
        ),
    ],
  );
}

/// 逐页加载的条目。滚到末尾的进度圈时加载下一页；[id] 区分内容，换内容后重新判断。
List<BloomNativeNode> nativeFeed(
  BuildContext context,
  WidgetRef ref, {
  required String id,
  required String sourceId,
  required PagedFeed feed,
  required CoverShape shape,
  required double width,
  required VoidCallback onLoadMore,
  required ValueChanged<SearchItem> onTap,
  required String emptyMessage,
  bool list = false,
}) => [
  if (feed.items.isNotEmpty)
    nativeInset(
      width,
      list
          ? nativePlainList(context, inset: 68, [
              for (final (i, item) in feed.items.indexed)
                nativeItemRow(
                  context,
                  ref,
                  key: '$i/${item.id}',
                  sourceId: sourceId,
                  item: item,
                  onTap: () => onTap(item),
                ),
            ])
          : nativeItemGrid(
              context,
              ref,
              sourceId: sourceId,
              items: feed.items,
              shape: shape,
              width: width,
              onTap: onTap,
            ),
    ),
  if (feed.error case final error?)
    nativeSourceError(
      context,
      ref,
      error: error,
      sourceId: sourceId,
      onRetry: onLoadMore,
    )
  else if (feed.items.isEmpty && feed.page > 0 && !feed.hasMore)
    BloomNativeContentUnavailable(title: emptyMessage, systemImage: 'tray')
  else if (feed.page == 0 || feed.hasMore)
    nativeOnVisible(
      // 每页一个标识：加载完仍看得见时，新的一项会再报告一次。
      id: '$id/more-${feed.page}',
      onVisible: () {
        if (feed.page > 0) onLoadMore();
      },
      child: BloomNativeProgress().padding(12),
    ),
];

/// 源内搜索的结果。
List<BloomNativeNode> nativeSourceSearch(
  BuildContext context,
  WidgetRef ref, {
  required InstalledSource source,
  required String keyword,
  required PagedFeed feed,
  required double width,
  required VoidCallback onLoadMore,
  required ValueChanged<SearchItem> onTap,
}) {
  final l10n = context.l10n;
  if (keyword.isEmpty) {
    return [
      // 大约在键盘上方那一块的中间；没有键盘时在整页的中间偏上。
      BloomNativeSpacer(minLength: 0).frame(
        height: MediaQuery.viewInsetsOf(context).bottom > 0
            ? 80
            : MediaQuery.sizeOf(context).height * .25,
      ),
      BloomNativeContentUnavailable(
        title: l10n.searchThisSourceHint,
        systemImage: 'magnifyingglass',
      ),
    ];
  }
  final count = feed.items.length;
  return [
    if (count > 0)
      nativeInset(
        width,
        BloomNativeText(
          feed.hasMore
              ? l10n.inSourceResultsLoaded(source.name, count)
              : l10n.inSourceResults(source.name, count),
          style: BloomNativeTextStyle.footnote,
          secondary: true,
        ),
      ),
    ...nativeFeed(
      context,
      ref,
      id: 'search/$keyword',
      sourceId: source.id,
      feed: feed,
      shape: source.manifest!.coverShape,
      width: width,
      onLoadMore: onLoadMore,
      onTap: onTap,
      emptyMessage: l10n.noSearchResults,
      list: true,
    ),
  ];
}

/// 导航栏里的源内搜索框：文字与展开状态。
class NativeSourceSearch {
  String text = '';

  /// [persistent] 的页里搜索框是否点开。
  bool _presented = false;

  /// 带搜索的一页。[searching] 时内容应为结果。平时只在导航栏里有放大镜按钮，点了才出现
  /// 搜索框（ios.md §5.17）；[persistent] 时搜索框一直在，不自动点开。
  BloomNativeNode page(
    BuildContext context, {
    required String title,
    String? subtitle,
    required BloomNativeNode child,
    required bool enabled,
    required bool searching,
    bool persistent = false,
    required String keyword,
    required VoidCallback onEnter,
    required VoidCallback onExit,
    required ValueChanged<String> onSubmit,
    required VoidCallback onChanged,
    List<BloomNativeNode> leadingItems = const [],
    required List<BloomNativeNode> trailing,
  }) => BloomNativeNavigation(
    title: _pad(context) ? '' : title,
    subtitle: subtitle,
    largeTitle: false,
    leading: nativeBackButton(context),
    toolbarItems: [
      if (enabled || trailing.isNotEmpty)
        BloomNativeToolbarGroup(
          placement: BloomNativeToolbarPlacement.trailing,
          children: [
            ...leadingItems,
            if (enabled && !searching)
              BloomNativeButton(
                key: 'search',
                label: '',
                icon: 'magnifyingglass',
                style: BloomNativeButtonStyle.automatic,
                onPressed: onEnter,
              ).accessibility(label: context.l10n.searchThisSource),
            ...trailing,
          ],
        ),
    ],
    searchText: enabled && searching ? text : null,
    searchPrompt: context.l10n.searchThisSource,
    searchPresented: !enabled || !searching
        ? null
        : persistent
        ? _presented
        : true,
    onSearchChanged: (value) {
      text = value;
      // 提交过再点「取消」，系统只报告文字被清空。
      if (value.isEmpty && keyword.isNotEmpty) onExit();
      onChanged();
    },
    onSearchPresentedChanged: (value) {
      if (persistent) {
        if (_presented == value) return;
        _presented = value;
        onChanged();
        return;
      }
      if (value && !searching) onEnter();
      if (!value && searching && keyword.isEmpty) onExit();
    },
    onSearchSubmitted: (value) {
      text = value;
      onSubmit(value);
    },
    onSearchCancelled: () {
      text = '';
      _presented = false;
      onExit();
    },
    // iPad 上是导航栏下方固定的大标题（ios.md §3.3）；系统的大标题在标签页里
    // 刚打开时会贴到窗口左边。
    child: !_pad(context)
        ? child
        : child.safeAreaBarVertical(
            BloomNativeColumn(
              spacing: 0,
              children: [
                nativeInset(
                  nativeContentWidth(context),
                  BloomNativeText(
                    title,
                    style: BloomNativeTextStyle.largeTitle,
                    bold: true,
                    maxLines: 1,
                  ),
                ),
                BloomNativeSpacer(minLength: 0).frame(height: 8),
              ],
            ),
            edge: BloomNativeSafeAreaBarVertical.top,
            spacing: 0,
          ),
  );

  static bool _pad(BuildContext context) =>
      CupertinoPadScope.fits(MediaQuery.sizeOf(context));
}
