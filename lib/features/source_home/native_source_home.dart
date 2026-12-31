import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_text_l10n.dart';
import '../../l10n/l10n.dart';
import '../../shared/source_error_text.dart';
import '../../shared/ui/native/native_route.dart';
import '../../shared/ui/native/native_source_error.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../common/native_items.dart';
import '../common/search_item_tile.dart' show openSearchItem;
import '../sources/cleared_sessions.dart';
import 'source_home_controller.dart';

/// iPhone 的源主页（docs/design/ios.md §13）：没有源应用结构的源，只有分类与搜索。
class NativeSourceHomePage extends ConsumerStatefulWidget {
  const NativeSourceHomePage({super.key, required this.sourceId});

  final String sourceId;

  @override
  ConsumerState<NativeSourceHomePage> createState() =>
      _NativeSourceHomePageState();
}

class _NativeSourceHomePageState extends ConsumerState<NativeSourceHomePage> {
  final _search = NativeSourceSearch();

  @override
  Widget build(BuildContext context) {
    final provider = sourceHomeControllerProvider(widget.sourceId);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final source = state.source;
    final l10n = context.l10n;
    if (source == null || !source.isUsable) {
      return NativeRouteView(
        child: BloomNativeNavigation(
          title: source?.name ?? l10n.sourceHome,
          largeTitle: false,
          leading: nativeBackButton(context),
          child: switch (state.installed) {
            AsyncError(:final error) => BloomNativeContentUnavailable(
              title: l10n.loadFailed,
              description: errorText(error, l10n),
              systemImage: 'exclamationmark.circle',
            ),
            AsyncData() => BloomNativeContentUnavailable(
              title: switch (source) {
                null => l10n.sourceNotFound,
                InstalledSource(manifest: null, :final loadError) =>
                  loadError == null
                      ? l10n.sourceManifestUnavailable
                      : l10n.text(loadError),
                _ => l10n.sourceDisabled,
              },
              systemImage: 'square.stack.3d.up',
            ),
            _ => BloomNativeProgress(),
          },
        ),
      );
    }
    final width = nativeContentWidth(context);
    void open(SearchItem item) => openSearchItem(
      context,
      sourceId: source.id,
      type: source.type,
      item: item,
    );
    // 没有分类的源只能搜索，一直是搜索页。
    final searching = !state.hasExplore || state.searching;
    final cleared = ref.watch(clearedSessionsProvider).contains(source.id);
    return NativeRouteView(
      child: _search.page(
        context,
        title: source.name,
        subtitle: cleared ? l10n.cookiesCleared : null,
        enabled: true,
        searching: searching,
        persistent: !state.hasExplore,
        keyword: state.keyword,
        onEnter: controller.enterSearch,
        onExit: controller.exitSearch,
        onSubmit: (keyword) => controller.search(keyword).ignore(),
        onChanged: () => setState(() {}),
        trailing: [
          nativeSourceMenu(
            context,
            ref,
            source,
            onRefresh: searching ? null : () => controller.reload().ignore(),
          ),
        ],
        child: nativeScrollPage(
          top: 8,
          searching
              ? nativeSourceSearch(
                  context,
                  ref,
                  source: source,
                  keyword: state.keyword,
                  feed: state.searchFeed,
                  width: width,
                  onLoadMore: () => controller.loadMoreSearch().ignore(),
                  onTap: open,
                )
              : switch (state.categories) {
                  AsyncError(:final error) => [
                    nativeSourceError(
                      context,
                      ref,
                      error: error,
                      sourceId: source.id,
                      onRetry: () => controller.reload().ignore(),
                    ),
                  ],
                  AsyncData(:final value) when value.isEmpty => [
                    BloomNativeContentUnavailable(
                      title: l10n.sourceNoExplore,
                      systemImage: 'square.grid.2x2',
                    ),
                  ],
                  AsyncData(:final value) => [
                    nativeChips(context, [
                      for (final category in value)
                        (
                          label: category.name,
                          selected: category.id == state.categoryId,
                          onTap: () =>
                              controller.selectCategory(category.id).ignore(),
                        ),
                    ]),
                    ...nativeFeed(
                      context,
                      ref,
                      id: 'category/${state.categoryId}',
                      sourceId: source.id,
                      feed: state.categoryFeed,
                      shape: source.manifest!.coverShape,
                      width: width,
                      onLoadMore: () =>
                          controller.loadMoreCategories().ignore(),
                      onTap: open,
                      emptyMessage: l10n.noContent,
                    ),
                  ],
                  _ => [BloomNativeProgress()],
                },
        ),
      ),
    );
  }
}
