import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../sources/model/app_structure.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../sources/runtime/source_error_text.dart';
import '../../sources/source.dart';
import '../common/search_item_card.dart';
import '../common/search_item_grid.dart';
import '../common/search_item_tile.dart';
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
    if (page.definition.kind == AppPageKind.feed) return _feed(context);

    final error = _commonVerificationError(page.sections);
    if (error != null) {
      return SourceErrorView(
        error: error,
        sourceId: source.id,
        onRetry: () => controller.retryErrors(instance),
      );
    }

    return RefreshIndicator(
      onRefresh: () => controller.refresh(instance),
      child: CustomScrollView(
        primary: false,
        physics: const AlwaysScrollableScrollPhysics(),
        scrollCacheExtent: const ScrollCacheExtent.viewport(1),
        slivers: [
          for (var index = 0; index < page.sections.length; index++)
            _sectionSliver(context, index),
        ],
      ),
    );
  }

  Widget _feed(BuildContext context) {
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
      ),
      _ => SearchItemGrid(
        sourceId: source.id,
        type: source.type,
        feed: page.feed,
        onLoadMore: loadMore,
        emptyMessage: emptyMessage,
        active: active,
        onItemTap: tap,
        header: header,
      ),
    };
    return RefreshIndicator(
      onRefresh: () => controller.refresh(instance),
      child: list,
    );
  }

  Widget _sectionSliver(BuildContext context, int index) {
    const placeholderHeight = 160.0;
    final section = page.definition.sections[index];
    final view = page.sections[index];
    final route = ModalRoute.of(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        if (view.result == null &&
            active &&
            constraints.remainingCacheExtent > 0 &&
            constraints.scrollOffset + constraints.cacheOrigin <
                placeholderHeight) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted || route?.isCurrent != true) return;
            controller.ensureSection(instance, index, page.contentKey);
          });
        }

        final result = view.result;
        if (result == null ||
            (result.isLoading && section.switchConfig == null)) {
          return SliverToBoxAdapter(
            child: SizedBox(
              height: placeholderHeight,
              child: result == null
                  ? null
                  : const Center(child: CircularProgressIndicator()),
            ),
          );
        }
        final items = result.value;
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
    final theme = Theme.of(context);
    final config = section.switchConfig;
    final result = view.result!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (section.title != null || section.more != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  if (section.title case final title?)
                    Expanded(
                      child: Text(title, style: theme.textTheme.titleMedium),
                    )
                  else
                    const Spacer(),
                  if (section.more case final more?)
                    AppButton(
                      variant: AppButtonVariant.text,
                      onPressed: () => onLink(more),
                      child: const Text('更多 ›'),
                    ),
                ],
              ),
            ),
          if (config != null)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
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
          if (result.isLoading)
            const SizedBox(
              height: 80,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (result.hasError)
            SourceErrorView(
              key: ValueKey(index),
              error: result.error!,
              sourceId: source.id,
              compact: true,
              onRetry: () => controller.retrySection(instance, index),
              onVerified: () => controller.retryErrors(instance),
            )
          else if (empty)
            const Padding(padding: EdgeInsets.all(12), child: Text('暂无内容'))
          else
            _data(context, section, result.requireValue),
        ],
      ),
    );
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
                ActionChip(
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
    Widget card(int index) {
      final item = items[index];
      return SearchItemCard(
        sourceId: source.id,
        type: source.type,
        item: item,
        onTap: () => _openItem(context, item),
      );
    }

    switch (section.type) {
      case AppSectionType.row:
        const width = 120.0;
        return SizedBox(
          height:
              width / SearchItemCard.coverAspectRatio +
              SearchItemCard.titleGap +
              SearchItemCard.titleHeight(context),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: items.length,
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
            padding: const EdgeInsets.all(searchItemGridPadding),
            gridDelegate: searchItemGridDelegate(context, constraints.maxWidth),
            itemCount: items.length,
            itemBuilder: (_, index) => card(index),
          ),
        );
      default:
        final theme = Theme.of(context);
        return Column(
          children: [
            for (final (index, item) in items.indexed)
              Row(
                children: [
                  if (section.type == AppSectionType.ranking)
                    SizedBox(
                      width: 48,
                      child: Text(
                        '${index + 1}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: index < 3 ? theme.colorScheme.primary : null,
                        ),
                      ),
                    ),
                  Expanded(
                    child: SearchItemTile(
                      sourceId: source.id,
                      type: source.type,
                      item: item,
                      onTap: () => _openItem(context, item),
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
