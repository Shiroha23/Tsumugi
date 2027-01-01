import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoSliverRefreshControl;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/cupertino_layout.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/image/source_image.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/ui/cupertino_scroll_edge.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/app_structure.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../../sources/registry/providers.dart';
import '../../shared/source_error_text.dart';
import '../../sources/source.dart';
import '../common/adaptive_cover_shape.dart';
import '../common/search_item_card.dart';
import '../common/search_item_grid.dart';
import '../common/search_item_tile.dart';
import 'fluent_cover_row.dart';
import 'material_source_app.dart';
import 'source_app_banner.dart';
import 'source_app_controller.dart';
import 'source_app_filters.dart';
import 'touch_cover_row.dart';
import '../../l10n/l10n.dart';

class SourceAppContent extends StatelessWidget {
  const SourceAppContent({
    super.key,
    required this.page,
    required this.instance,
    required this.source,
    required this.controller,
    required this.active,
    required this.onLink,
  });

  final AppPageView page;
  final Object instance;
  final InstalledSource source;
  final SourceAppController controller;
  final bool active;
  final ValueChanged<Link> onLink;

  CoverShape get _sourceShape =>
      source.manifest?.coverShape ?? CoverShape.portrait;

  void _openItem(BuildContext context, SearchItem item) {
    if (item.link case final link?) {
      onLink(link);
    } else {
      openSearchItem(
        context,
        sourceId: source.id,
        type: source.type,
        item: item,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final pageInsets = fluent
        ? fluentPageInsets(context).copyWith(top: 0)
        : EdgeInsets.zero;
    // 分区和筛选组件已有 12 的内边距。
    final contentInsets = fluent
        ? EdgeInsets.symmetric(horizontal: pageInsets.left - 12)
        : EdgeInsets.zero;
    if (page.definition.kind == AppPageKind.feed) {
      return _feed(context, contentInsets);
    }

    final error = _commonVerificationError(page.sections, context.l10n);
    if (error != null) {
      final message = SourceErrorView(
        error: error,
        sourceId: source.id,
        onRetry: () => controller.retryErrors(instance),
      );
      return fluent
          ? Padding(padding: pageInsets, child: message)
          : CupertinoBelowBar(child: message);
    }

    Widget sectionSliver(int index) {
      final sliver = _sectionSliver(context, index);
      return fluent && !_isCoverRow(page.definition.sections[index])
          ? SliverPadding(padding: contentInsets, sliver: sliver)
          : sliver;
    }

    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    return _refreshable(
      context,
      CustomScrollView(
        primary: false,
        clipBehavior: cupertinoPadClip(context),
        physics: cupertino
            ? cupertinoRefreshPhysics
            : const AlwaysScrollableScrollPhysics(),
        scrollCacheExtent: const ScrollCacheExtent.viewport(1),
        slivers: [
          const SliverBarInset(),
          if (cupertino)
            CupertinoSliverRefreshControl(
              onRefresh: () => controller.refresh(instance),
            ),
          for (var index = 0; index < page.sections.length; index++)
            sectionSliver(index),
          if (AppPlatformStyle.of(context) == AppPlatformStyle.material)
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          if (cupertino)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 30 + MediaQuery.paddingOf(context).bottom,
              ),
            ),
        ],
      ),
    );
  }

  /// iOS 的下拉刷新是滚动视图里的 sliver，不用外层组件。
  Widget _refreshable(BuildContext context, Widget child) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
      ? child
      : AppRefreshIndicator(
          onRefresh: () => controller.refresh(instance),
          child: child,
        );

  Widget _feed(BuildContext context, EdgeInsets contentInsets) {
    if (active &&
        page.feed.page == 0 &&
        page.feed.error == null &&
        (page.waitingForOptions || !page.feed.loading)) {
      final route = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || route?.isCurrent != true) return;
        unawaited(
          controller.loadFeed(instance, initialContentKey: page.contentKey),
        );
      });
    }

    void loadMore() => unawaited(controller.loadFeed(instance));
    void tap(SearchItem item) => _openItem(context, item);
    final emptyMessage = context.l10n.noContent;
    final waiting =
        page.waitingForOptions ||
        (page.feed.page == 0 && page.feed.error == null);
    final header = SourceAppFilters(
      page: page,
      controller: controller,
      instance: instance,
    );
    final onRefresh = AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
        ? () => controller.refresh(instance)
        : null;
    final list = switch (page.definition.layout) {
      AppFeedLayout.list => SearchItemList(
        sourceId: source.id,
        type: source.type,
        feed: page.feed,
        onLoadMore: loadMore,
        emptyMessage: emptyMessage,
        active: active,
        onItemTap: tap,
        // 列表不像网格那样自带顶部内边距。
        header: onRefresh == null
            ? header
            : Padding(padding: const EdgeInsets.only(bottom: 8), child: header),
        waiting: waiting,
        contentInsets: contentInsets,
        onRefresh: onRefresh,
      ),
      _ => AdaptiveCoverShape(
        sourceId: source.id,
        list: [
          'feed',
          page.definition.id,
          page.params,
          {
            for (final filter in page.filters)
              filter.definition.key: filter.selected.lastOrNull?.value,
          },
        ],
        hint: page.definition.coverShape ?? _sourceShape,
        hasItems: page.feed.items.isNotEmpty,
        builder: (context, shape) => SearchItemGrid(
          shape: shape,
          sourceId: source.id,
          type: source.type,
          feed: page.feed,
          onLoadMore: loadMore,
          emptyMessage: emptyMessage,
          active: active,
          onItemTap: tap,
          header: header,
          waiting: waiting,
          contentInsets: contentInsets,
          onRefresh: onRefresh,
        ),
      ),
    };
    return _refreshable(context, list);
  }

  /// 与其他内容分区同页的网格与排行也用一行封面，所有平台与宽度相同
  /// （windows.md §5.8、android.md §5.7、ios.md §5.17）。
  bool _isCoverRow(AppSection section) {
    final sections = page.definition.sections;
    return switch (section.type) {
      AppSectionType.row => true,
      AppSectionType.grid =>
        sections.where((other) => other.type != AppSectionType.links).length >
            1,
      AppSectionType.ranking => sections.any(
        (other) =>
            other.type != AppSectionType.ranking &&
            other.type != AppSectionType.links,
      ),
      _ => false,
    };
  }

  Widget _sectionSliver(BuildContext context, int index) {
    final section = page.definition.sections[index];
    final view = page.sections[index];
    final route = ModalRoute.of(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        if (view.result == null &&
            active &&
            constraints.remainingCacheExtent > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted || route?.isCurrent != true) return;
            final sliver = context.findRenderObject() as RenderSliver;
            if ((sliver.geometry?.cacheExtent ?? 0) <= 0) return;
            controller.ensureSection(instance, index, page.contentKey);
          });
        }

        final result = view.result;
        final items = result?.value;
        final empty = items != null && _isEmpty(items);
        if (empty && section.switchConfig == null) {
          return const SliverToBoxAdapter(child: SizedBox.shrink());
        }
        return SliverList.builder(
          itemCount: 1,
          itemBuilder: (context, _) {
            final hint = section.coverShape ?? _sourceShape;
            // 其余类型没有封面格子。
            if (section.type != AppSectionType.grid && !_isCoverRow(section)) {
              return _section(context, section, view, index, empty, hint);
            }
            return AdaptiveCoverShape(
              sourceId: source.id,
              list: [
                'section',
                page.definition.id,
                page.params,
                index,
                view.selected,
              ],
              hint: hint,
              hasItems: items != null && !result!.isLoading,
              builder: (context, shape) =>
                  _section(context, section, view, index, empty, shape),
            );
          },
        );
      },
    );
  }

  Widget _section(
    BuildContext context,
    AppSection section,
    AppSectionView view,
    int index,
    bool empty,
    CoverShape shape,
  ) {
    if (AppPlatformStyle.of(context) != AppPlatformStyle.fluent) {
      return _touchSection(context, section, view, index, empty, shape);
    }
    final theme = Theme.of(context);
    final config = section.switchConfig;
    final result = view.result;
    final coverRow = _isCoverRow(section);
    final gutter = coverRow ? fluentPageInsets(context).left : 12.0;
    final loading = result == null || result.isLoading;
    final header = <Widget>[
      if (section.title != null || section.more != null)
        Padding(
          // Fluent 照画板：标题到内容一律 10，不分横排、网格、排行。
          padding: EdgeInsetsDirectional.only(
            start: gutter,
            end: section.more != null
                ? gutter - f.kDefaultButtonPadding.end
                : gutter,
            bottom: 10,
          ),
          child: Row(
            children: [
              if (section.title case final title?)
                Expanded(child: Text(title, style: theme.textTheme.titleLarge))
              else
                const Spacer(),
              if (section.more case final more?)
                AppButton(
                  variant: AppButtonVariant.text,
                  onPressed: () => onLink(more),
                  child: Text(context.l10n.viewAll),
                ),
            ],
          ),
        ),
      if (config != null)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 10),
          child: Row(
            spacing: 8,
            children: [
              for (final option in config.options)
                AppChoiceChip(
                  label: Text(option.name),
                  selected: view.selected == option.value,
                  onSelected: (selected) {
                    if (selected) {
                      unawaited(
                        controller.switchSection(instance, index, option.value),
                      );
                    }
                  },
                ),
            ],
          ),
        ),
    ];
    final data = result?.value;
    if (coverRow && (loading || (data is AppSearchItemsResult && !empty))) {
      final items = loading ? null : (data as AppSearchItemsResult).items;
      final ranking = section.type == AppSectionType.ranking;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: FluentCoverRow(
          header: header,
          gutter: gutter,
          limit: section.displayLimit,
          itemCount: items?.length,
          selection: view.selected,
          shape: shape,
          itemBuilder: (_, index) => items == null
              ? SearchItemCardSkeleton(ranked: ranking, shape: shape)
              : SearchItemCard(
                  sourceId: source.id,
                  type: source.type,
                  item: items[index],
                  rank: ranking ? index + 1 : null,
                  onTap: () => _openItem(context, items[index]),
                  shape: shape,
                ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...header,
          if (loading)
            _sectionSkeleton(context, section, shape)
          else if (result.hasError)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter - 12),
              child: SourceErrorView(
                key: ValueKey(index),
                error: result.error!,
                sourceId: source.id,
                compact: true,
                onRetry: () => controller.retrySection(instance, index),
                onVerified: () => controller.retryErrors(instance),
              ),
            )
          else if (empty)
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12),
              child: Text(context.l10n.noContent),
            )
          else
            _data(context, section, result.requireValue, shape),
        ],
      ),
    );
  }

  /// 安卓与 iOS 的分区（android.md §5.7、ios.md §5.17）。安卓带按钮的标题行高 48，
  /// iOS 高 44，都已含画板里标题上下的大部分间距。
  Widget _touchSection(
    BuildContext context,
    AppSection section,
    AppSectionView view,
    int index,
    bool empty,
    CoverShape shape,
  ) {
    final compact = WindowClass.of(context) == WindowClass.compact;
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    final gutter = searchItemGridInsets(context).left;
    final insets = EdgeInsets.symmetric(horizontal: gutter);
    final config = section.switchConfig;
    final titled = section.title != null || section.more != null;
    final result = view.result;
    final loading = result == null || result.isLoading;
    final data = loading ? null : result.value;

    Widget content() {
      if (!loading && result.hasError) {
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: cupertino ? gutter : gutter - 12,
          ),
          child: SourceErrorView(
            key: ValueKey(index),
            error: result.error!,
            sourceId: source.id,
            compact: true,
            onRetry: () => controller.retrySection(instance, index),
            onVerified: () => controller.retryErrors(instance),
          ),
        );
      }
      if (empty) {
        return Padding(padding: insets, child: Text(context.l10n.noContent));
      }
      switch (data) {
        case AppBannersResult(:final items):
          return SourceAppBanner(
            sourceId: source.id,
            items: items,
            active: active,
            onLink: onLink,
          );
        case AppLinksResult(:final items):
          return Padding(
            padding: insets,
            child: Wrap(
              spacing: 8,
              children: [
                for (final item in items)
                  AppActionChip(
                    label: Text(item.title),
                    onPressed: () => onLink(item.link),
                  ),
              ],
            ),
          );
        case AppFilterOptionsResult():
          return const SizedBox.shrink();
        case AppSearchItemsResult() || null:
      }
      if (section.type == AppSectionType.banner) {
        return const SourceAppBannerSkeleton();
      }
      if (section.type == AppSectionType.links) {
        return Padding(
          padding: insets,
          child: Wrap(
            spacing: 8,
            children: [
              for (final width in const [64.0, 80.0, 56.0])
                cupertino
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: SkeletonBox(
                          width: width,
                          height: 34,
                          radius: 17,
                        ),
                      )
                    : SkeletonBox(width: width, height: 32, radius: 8),
            ],
          ),
        );
      }
      final items = (data as AppSearchItemsResult?)?.items
          .take(section.displayLimit)
          .toList();
      final ranking = section.type == AppSectionType.ranking;
      Widget card(int index, {int titleLines = 2, bool ranked = false}) =>
          items == null
          ? SearchItemCardSkeleton(
              ranked: ranked,
              shape: shape,
              titleLines: titleLines,
            )
          : SearchItemCard(
              sourceId: source.id,
              type: source.type,
              item: items[index],
              rank: ranked ? index + 1 : null,
              onTap: () => _openItem(context, items[index]),
              shape: shape,
              titleLines: titleLines,
            );
      if (_isCoverRow(section)) {
        return TouchCoverRow(
          limit: section.displayLimit,
          itemCount: items?.length,
          selection: view.selected,
          shape: shape,
          itemBuilder: (_, index, lines) =>
              card(index, titleLines: lines, ranked: ranking),
        );
      }
      if (section.type == AppSectionType.grid) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final delegate = searchItemGridDelegate(
              context,
              constraints.maxWidth,
              shape: shape,
            );
            return GridView.builder(
              primary: false,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: insets,
              gridDelegate: delegate,
              itemCount:
                  items?.length ??
                  section.displayLimit.clamp(1, 2 * delegate.crossAxisCount),
              itemBuilder: (_, index) => card(index),
            );
          },
        );
      }
      if (cupertino) {
        return CupertinoPlainList(
          children: [
            if (items == null)
              for (var i = 0; i < section.displayLimit.clamp(1, 3); i++)
                const SearchItemRowSkeleton()
            else
              for (final (index, item) in items.indexed)
                SearchItemTile(
                  sourceId: source.id,
                  type: source.type,
                  item: item,
                  rank: ranking ? index + 1 : null,
                  wideRank: items.length >= 100,
                  onTap: () => _openItem(context, item),
                ),
          ],
        );
      }
      final count = items?.length ?? section.displayLimit.clamp(1, 4);
      return Column(
        children: [
          for (var index = 0; index < count; index++)
            if (ranking)
              MaterialRankTile(
                sourceId: source.id,
                rank: index + 1,
                item: items?[index],
                wideRank: count >= 100,
                onTap: items == null
                    ? null
                    : () => _openItem(context, items[index]),
              )
            else
              Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter - 16),
                child: items == null
                    ? searchItemTileSkeleton
                    : SearchItemTile(
                        sourceId: source.id,
                        type: source.type,
                        item: items[index],
                        onTap: () => _openItem(context, items[index]),
                      ),
              ),
        ],
      );
    }

    return Padding(
      padding: EdgeInsets.only(
        // 标题行里文字上下已各有 10 左右。
        top: cupertino
            ? (titled
                  ? 6
                  : index == 0
                  ? 8
                  : 12)
            : titled
            ? 0
            : index == 0
            ? (compact ? 4 : 16)
            : (compact ? 12 : 16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titled && cupertino)
            Padding(
              padding: insets.copyWith(bottom: 2),
              child: CupertinoSectionHeader(
                title: section.title ?? '',
                actionLabel: section.more == null ? null : context.l10n.more,
                onAction: section.more == null
                    ? null
                    : () => onLink(section.more!),
              ),
            )
          else if (titled)
            AppSectionHeader(
              title: section.title ?? '',
              insets: EdgeInsets.symmetric(
                horizontal: compact ? gutter + 4 : gutter,
              ),
              actionLabel: section.more == null ? null : context.l10n.more,
              onAction: section.more == null
                  ? null
                  : () => onLink(section.more!),
            ),
          if (config != null)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              // iOS 的标签上下自带 5。
              padding: insets.copyWith(bottom: cupertino ? 7 : 0),
              child: Row(
                spacing: 8,
                children: [
                  for (final option in config.options)
                    AppChoiceChip(
                      label: Text(option.name),
                      showCheckmark: false,
                      selected: view.selected == option.value,
                      onSelected: (selected) {
                        if (selected) {
                          unawaited(
                            controller.switchSection(
                              instance,
                              index,
                              option.value,
                            ),
                          );
                        }
                      },
                    ),
                ],
              ),
            ),
          content(),
        ],
      ),
    );
  }

  Widget _sectionSkeleton(
    BuildContext context,
    AppSection section,
    CoverShape shape,
  ) {
    return switch (section.type) {
      AppSectionType.banner => const SourceAppBannerSkeleton(),
      AppSectionType.links => const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12),
        child: Wrap(
          spacing: 8,
          children: [
            SkeletonBox(width: 64, height: 32, radius: 10),
            SkeletonBox(width: 80, height: 32, radius: 10),
            SkeletonBox(width: 56, height: 32, radius: 10),
          ],
        ),
      ),
      _ => _items(context, section, const [], shape),
    };
  }

  Widget _data(
    BuildContext context,
    AppSection section,
    AppDataResult result,
    CoverShape shape,
  ) {
    switch (result) {
      case AppBannersResult(:final items):
        return SourceAppBanner(
          sourceId: source.id,
          items: items,
          active: active,
          onLink: onLink,
        );
      case AppLinksResult(:final items):
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final item in items)
                AppActionChip(
                  label: Text(item.title),
                  onPressed: () => onLink(item.link),
                ),
            ],
          ),
        );
      case AppSearchItemsResult(:final items):
        return _items(
          context,
          section,
          items.take(section.displayLimit).toList(),
          shape,
        );
      case AppFilterOptionsResult():
        return const SizedBox.shrink();
    }
  }

  /// Windows 的多行网格与列表；`row` 总是 [FluentCoverRow]。
  Widget _items(
    BuildContext context,
    AppSection section,
    List<SearchItem> items,
    CoverShape shape,
  ) {
    final loading = items.isEmpty;
    final count = loading ? section.displayLimit.clamp(1, 4) : items.length;
    Widget card(int index) {
      if (loading) return SearchItemCardSkeleton(shape: shape);
      final item = items[index];
      return SearchItemCard(
        sourceId: source.id,
        type: source.type,
        item: item,
        onTap: () => _openItem(context, item),
        shape: shape,
      );
    }

    if (section.type == AppSectionType.ranking) {
      final theme = f.FluentTheme.of(context);
      final secondary = theme.resources.textFillColorSecondary;
      final accent = theme.accentColor.defaultBrushFor(theme.brightness);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: AppCard(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (var index = 0; index < count; index++)
                if (loading)
                  const SizedBox(
                    height: 56,
                    child: SkeletonTile(subtitleLines: 1),
                  )
                else
                  f.ListTile(
                    margin: EdgeInsets.zero,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    leading: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 12,
                      children: [
                        SizedBox(
                          width: count >= 100 ? 30 : 18,
                          child: Text(
                            '${index + 1}',
                            style: theme.typography.body?.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: index < 3 ? accent : secondary,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 33,
                          child: CoverImage(
                            sourceId: source.id,
                            url: items[index].cover,
                            headers: items[index].coverHeaders,
                            blurFill: false,
                          ),
                        ),
                      ],
                    ),
                    title: TruncationTooltip(
                      message: items[index].title,
                      child: Text(
                        items[index].title,
                        style: theme.typography.body?.copyWith(
                          color: theme.resources.textFillColorPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    subtitle: items[index].subtitle == null
                        ? null
                        : Text(
                            items[index].subtitle!,
                            style: theme.typography.caption?.copyWith(
                              color: secondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    onPressed: () => _openItem(context, items[index]),
                  ),
            ],
          ),
        ),
      );
    }

    if (section.type == AppSectionType.grid) {
      return LayoutBuilder(
        builder: (context, constraints) => GridView.builder(
          primary: false,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          // 有标题或切换行时由它们留出 10 的间距，网格不再另加顶部内边距。
          padding: searchItemGridInsets(context).copyWith(
            top:
                section.title != null ||
                    section.more != null ||
                    section.switchConfig != null
                ? 0
                : null,
          ),
          gridDelegate: searchItemGridDelegate(
            context,
            constraints.maxWidth,
            shape: shape,
          ),
          itemCount: count,
          itemBuilder: (_, index) => card(index),
        ),
      );
    }
    return Column(
      children: [
        for (var index = 0; index < count; index++)
          loading
              ? searchItemTileSkeleton
              : SearchItemTile(
                  sourceId: source.id,
                  type: source.type,
                  item: items[index],
                  onTap: () => _openItem(context, items[index]),
                ),
      ],
    );
  }
}

bool _isEmpty(AppDataResult result) => switch (result) {
  AppSearchItemsResult(:final items) => items.isEmpty,
  AppBannersResult(:final items) => items.isEmpty,
  AppLinksResult(:final items) => items.isEmpty,
  AppFilterOptionsResult(:final options) => options.isEmpty,
};

Object? _commonVerificationError(
  List<AppSectionView> sections,
  AppLocalizations l10n,
) {
  final error = sections.firstOrNull?.result?.error;
  if (error == null) return null;
  final info = describeSourceError(error, l10n);
  if (!info.needsVerification) return null;
  return sections.every((section) {
        final other = section.result?.error;
        if (other == null) return false;
        final details = describeSourceError(other, l10n);
        return details.needsVerification && details.code == info.code;
      })
      ? error
      : null;
}
