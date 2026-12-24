import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/image/source_image.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/app_structure.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../../sources/registry/providers.dart';
import '../../sources/runtime/source_error_text.dart';
import '../../sources/source.dart';
import '../common/search_item_card.dart';
import '../common/search_item_grid.dart';
import '../common/search_item_tile.dart';
import 'fluent_cover_row.dart';
import 'material_source_app.dart';
import 'source_app_banner.dart';
import 'source_app_controller.dart';
import 'source_app_filters.dart';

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

    final error = _commonVerificationError(page.sections);
    if (error != null) {
      final message = SourceErrorView(
        error: error,
        sourceId: source.id,
        onRetry: () => controller.retryErrors(instance),
      );
      return fluent ? Padding(padding: pageInsets, child: message) : message;
    }

    Widget sectionSliver(int index) {
      final sliver = _sectionSliver(context, index);
      return fluent && !_isCoverRow(context, page.definition.sections[index])
          ? SliverPadding(padding: contentInsets, sliver: sliver)
          : sliver;
    }

    return AppRefreshIndicator(
      onRefresh: () => controller.refresh(instance),
      child: CustomScrollView(
        primary: false,
        physics: const AlwaysScrollableScrollPhysics(),
        scrollCacheExtent: const ScrollCacheExtent.viewport(1),
        slivers: [
          for (var index = 0; index < page.sections.length; index++)
            sectionSliver(index),
          if (AppPlatformStyle.of(context) == AppPlatformStyle.material)
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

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
    const emptyMessage = '暂无内容';
    final waiting =
        page.waitingForOptions ||
        (page.feed.page == 0 && page.feed.error == null);
    final header = SourceAppFilters(
      page: page,
      controller: controller,
      instance: instance,
    );
    final list = switch (page.definition.layout) {
      AppFeedLayout.list => SearchItemList(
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
      ),
      _ => SearchItemGrid(
        shape: page.definition.coverShape ?? _sourceShape,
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
      ),
    };
    return AppRefreshIndicator(
      onRefresh: () => controller.refresh(instance),
      child: list,
    );
  }

  bool _isCoverRow(BuildContext context, AppSection section) {
    switch (AppPlatformStyle.of(context)) {
      case AppPlatformStyle.fluent:
        break;
      case AppPlatformStyle.material:
        // 手机的网格与排行仍为多行（android.md §5.7）。
        if (WindowClass.of(context) == WindowClass.compact) {
          return section.type == AppSectionType.row;
        }
      case AppPlatformStyle.cupertino:
        return false;
    }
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
          itemBuilder: (context, _) =>
              _section(context, section, view, index, empty),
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
  ) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _materialSection(context, section, view, index, empty);
    }
    final theme = Theme.of(context);
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final config = section.switchConfig;
    final result = view.result;
    final coverRow = _isCoverRow(context, section);
    final gutter = coverRow ? fluentPageInsets(context).left : 12.0;
    final loading = result == null || result.isLoading;
    final header = <Widget>[
      if (section.title != null || section.more != null)
        Padding(
          // Fluent 照画板：标题到内容一律 10，不分横排、网格、排行。
          padding: EdgeInsetsDirectional.only(
            start: gutter,
            end: fluent && section.more != null
                ? gutter - f.kDefaultButtonPadding.end
                : gutter,
            bottom: fluent ? 10 : 0,
          ),
          child: Row(
            children: [
              if (section.title case final title?)
                Expanded(
                  child: Text(
                    title,
                    style: fluent
                        ? theme.textTheme.titleLarge
                        : theme.textTheme.titleMedium,
                  ),
                )
              else
                const Spacer(),
              if (section.more case final more?)
                AppButton(
                  variant: AppButtonVariant.text,
                  onPressed: () => onLink(more),
                  child: Text(fluent ? '查看全部' : '更多 ›'),
                ),
            ],
          ),
        ),
      if (config != null)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, fluent ? 10 : 0),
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
      final shape = section.coverShape ?? _sourceShape;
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
            _sectionSkeleton(context, section)
          else if (result.hasError)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: fluent ? gutter - 12 : gutter,
              ),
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
              padding: EdgeInsets.fromLTRB(gutter, fluent ? 0 : 12, gutter, 12),
              child: const Text('暂无内容'),
            )
          else
            _data(context, section, result.requireValue),
        ],
      ),
    );
  }

  /// 安卓的分区（android.md §5.7）。带按钮的标题行高 48，已含画板里标题上下的间距。
  Widget _materialSection(
    BuildContext context,
    AppSection section,
    AppSectionView view,
    int index,
    bool empty,
  ) {
    final compact = WindowClass.of(context) == WindowClass.compact;
    final gutter = materialSourceGutter(context);
    final insets = EdgeInsets.symmetric(horizontal: gutter);
    final config = section.switchConfig;
    final titled = section.title != null || section.more != null;
    final result = view.result;
    final loading = result == null || result.isLoading;
    final data = loading ? null : result.value;

    Widget content() {
      if (!loading && result.hasError) {
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter - 12),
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
      if (empty) return Padding(padding: insets, child: const Text('暂无内容'));
      switch (data) {
        case AppBannersResult(:final items):
          return SourceAppBanner(
            sourceId: source.id,
            items: items,
            aspectRatio: section.aspectRatio ?? 16 / 9,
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
        return SourceAppBannerSkeleton(
          aspectRatio: section.aspectRatio ?? 16 / 9,
        );
      }
      if (section.type == AppSectionType.links) {
        return Padding(
          padding: insets,
          child: const Wrap(
            spacing: 8,
            children: [
              SkeletonBox(width: 64, height: 32, radius: 8),
              SkeletonBox(width: 80, height: 32, radius: 8),
              SkeletonBox(width: 56, height: 32, radius: 8),
            ],
          ),
        );
      }
      final items = (data as AppSearchItemsResult?)?.items
          .take(section.displayLimit)
          .toList();
      final shape = section.coverShape ?? _sourceShape;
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
      if (_isCoverRow(context, section)) {
        return MaterialCoverRow(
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
            final delegate = materialCoverGrid(
              context,
              constraints.maxWidth - 2 * gutter,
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
        top: titled
            ? 0
            : index == 0
            ? (compact ? 4 : 16)
            : (compact ? 12 : 16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titled)
            AppSectionHeader(
              title: section.title ?? '',
              insets: EdgeInsets.symmetric(
                horizontal: compact ? gutter + 4 : gutter,
              ),
              actionLabel: section.more == null ? null : '更多',
              onAction: section.more == null
                  ? null
                  : () => onLink(section.more!),
            ),
          if (config != null)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: insets,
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

  Widget _sectionSkeleton(BuildContext context, AppSection section) {
    return switch (section.type) {
      AppSectionType.banner => SourceAppBannerSkeleton(
        aspectRatio: section.aspectRatio ?? 16 / 9,
      ),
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
      _ => _items(context, section, const []),
    };
  }

  Widget _data(BuildContext context, AppSection section, AppDataResult result) {
    switch (result) {
      case AppBannersResult(:final items):
        return SourceAppBanner(
          sourceId: source.id,
          items: items,
          aspectRatio: section.aspectRatio ?? 16 / 9,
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
        );
      case AppFilterOptionsResult():
        return const SizedBox.shrink();
    }
  }

  Widget _items(
    BuildContext context,
    AppSection section,
    List<SearchItem> items,
  ) {
    final loading = items.isEmpty;
    final count = loading ? section.displayLimit.clamp(1, 4) : items.length;
    final shape = section.coverShape ?? _sourceShape;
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

    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    if (fluent && section.type == AppSectionType.ranking) {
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
                          ),
                        ),
                      ],
                    ),
                    title: Text(
                      items[index].title,
                      style: theme.typography.body?.copyWith(
                        color: theme.resources.textFillColorPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

    switch (section.type) {
      case AppSectionType.row:
        final width = shape == CoverShape.landscape ? 200.0 : 120.0;
        return SizedBox(
          height:
              width / shape.aspectRatio +
              SearchItemCard.titleGap +
              SearchItemCard.titleHeight(context),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: count,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, index) =>
                SizedBox(width: width, child: card(index)),
          ),
        );
      case AppSectionType.grid:
        return LayoutBuilder(
          builder: (context, constraints) => GridView.builder(
            primary: false,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            // 有标题或切换行时由它们留出 10 的间距，网格不再另加顶部内边距。
            padding: searchItemGridInsets(context).copyWith(
              top:
                  fluent &&
                      (section.title != null ||
                          section.more != null ||
                          section.switchConfig != null)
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
      default:
        final theme = Theme.of(context);
        return Column(
          children: [
            for (var index = 0; index < count; index++)
              Row(
                children: [
                  if (section.type == AppSectionType.ranking)
                    SizedBox(
                      width: 48,
                      child: loading
                          ? const Center(
                              child: SkeletonBox(width: 14, height: 14),
                            )
                          : Text(
                              '${index + 1}',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: index < 3
                                    ? theme.colorScheme.primary
                                    : null,
                              ),
                            ),
                    ),
                  Expanded(
                    child: loading
                        ? searchItemTileSkeleton
                        : SearchItemTile(
                            sourceId: source.id,
                            type: source.type,
                            item: items[index],
                            onTap: () => _openItem(context, items[index]),
                          ),
                  ),
                ],
              ),
          ],
        );
    }
  }
}

bool _isEmpty(AppDataResult result) => switch (result) {
  AppSearchItemsResult(:final items) => items.isEmpty,
  AppBannersResult(:final items) => items.isEmpty,
  AppLinksResult(:final items) => items.isEmpty,
  AppFilterOptionsResult(:final options) => options.isEmpty,
};

Object? _commonVerificationError(List<AppSectionView> sections) {
  final error = sections.firstOrNull?.result?.error;
  if (error == null) return null;
  final info = describeSourceError(error);
  if (!info.needsVerification) return null;
  return sections.every((section) {
        final other = section.result?.error;
        if (other == null) return false;
        final details = describeSourceError(other);
        return details.needsVerification && details.code == info.code;
      })
      ? error
      : null;
}
