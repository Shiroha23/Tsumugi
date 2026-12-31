import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../shared/history/providers.dart';
import '../../shared/library/providers.dart';
import '../../shared/source_error_text.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/cupertino_layout.dart' show cupertinoLargeText;
import '../../shared/ui/native/native_ui.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../../sources/registry/providers.dart';
import '../common/cover_action.dart';
import '../common/search_item_tile.dart' show openSearchItem;
import '../library/open_item.dart';
import '../source_home/source_home_routes.dart';
import '../sources/labels.dart';
import 'search_controller.dart';
import 'search_page.dart' show libraryMatchSubtitle;

/// 「搜索」（docs/design/ios.md §13）：搜索框、取消与键盘由系统处理。
class NativeSearchPage extends NativePage {
  /// 没有可搜的源时去「源管理」，由外壳设置。
  VoidCallback onManageSources = () {};

  String _text = '';
  bool _presented = false;

  /// 「N 个源没有结果」是否展开。
  bool _expanded = false;

  /// 停在搜索页时再点「搜索」标签：打开搜索框。
  void focus() => update(() => _presented = true);

  @override
  BloomNativeNode build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sourceSearchControllerProvider);
    final search = ref.read(sourceSearchControllerProvider.notifier);
    // 标题放在系统导航栏那一行里，搜索框紧跟在下面；点开搜索框后系统会收起这一行。
    final inPage = nativeTitleInPage(context);
    return BloomNativeNavigation(
      title: inPage ? '' : context.l10n.search,
      largeTitle: !inPage,
      toolbarItems: [
        if (inPage)
          BloomNativeToolbarGroup(
            placement: BloomNativeToolbarPlacement.principal,
            children: [
              nativeInset(
                nativeContentWidth(context),
                BloomNativeText(
                  context.l10n.search,
                  style: BloomNativeTextStyle.largeTitle,
                  bold: true,
                  maxLines: 1,
                ),
              ),
            ],
          ),
      ],
      searchText: _text,
      searchPrompt: context.l10n.searchLibraryAndSources,
      searchPresented: _presented,
      onSearchChanged: (value) {
        update(() => _text = value);
        // 提交过再点「取消」，系统只报告文字被清空。
        if (value.isEmpty && state.started) search.clear();
      },
      onSearchPresentedChanged: (value) => update(() => _presented = value),
      onSearchSubmitted: (value) {
        update(() => _text = value);
        search.search(value).ignore();
      },
      onSearchCancelled: () {
        update(() => _text = '');
        search.clear();
      },
      child: state.started
          ? nativeScrollPage(_results(context, ref, state, search))
          : nativeScrollPage([
              if (!inPage && !_presented) _field(context),
              ?_types(context, ref, state, search),
              BloomNativeSpacer(minLength: 0).frame(height: 40),
              BloomNativeContentUnavailable(
                title: context.l10n.searchLibraryAndSources,
                description: context.l10n.searchHintLong,
                systemImage: 'magnifyingglass',
              ),
            ]),
    );
  }

  /// iPad 上系统把搜索框收成右上角的放大镜；页面里仍放一个，点了打开系统的。
  BloomNativeNode _field(BuildContext context) => BloomNativeButton(
    key: 'field',
    label: context.l10n.searchLibraryAndSources,
    style: BloomNativeButtonStyle.plain,
    onPressed: focus,
    child:
        BloomNativeRow(
              spacing: 8,
              children: [
                BloomNativeSpacer(minLength: 0).frame(width: 4, height: 0),
                BloomNativeSymbol('magnifyingglass', size: 17),
                BloomNativeText(
                  context.l10n.searchLibraryAndSources,
                  secondary: true,
                  maxLines: 1,
                ),
                BloomNativeSpacer(),
              ],
            )
            .frame(width: nativeContentWidth(context), height: 44)
            .background(AppColors.of(context).card)
            .clip(cornerRadius: 22),
  );

  static Set<MediaType> _enabled(WidgetRef ref) => {
    for (final s
        in ref.watch(installedSourcesProvider()).value ??
            const <InstalledSource>[])
      if (s.enabled) s.type,
  };

  /// 按类型筛选；只有一种类型的源时没有。
  BloomNativeNode? _types(
    BuildContext context,
    WidgetRef ref,
    SearchState state,
    SourceSearchController search,
  ) {
    final enabled = _enabled(ref);
    if (enabled.length < 2) return null;
    final hasType = state.type == null || enabled.contains(state.type);
    return nativeInset(
      nativeContentWidth(context),
      nativeSegments<MediaType?>(
        label: context.l10n.search,
        options: [
          (null, context.l10n.all),
          for (final t in MediaType.values.where(enabled.contains))
            (t, t.label(context.l10n)),
        ],
        // 所选类型的源刚被停用时显示「全部」。
        selected: hasType ? state.type : null,
        onSelected: (type) => search.setType(type).ignore(),
      ),
    );
  }

  List<BloomNativeNode> _results(
    BuildContext context,
    WidgetRef ref,
    SearchState state,
    SourceSearchController search,
  ) {
    final width = nativeContentWidth(context);
    final needle = state.keyword.toLowerCase();
    final shelf = [
      for (final e
          in ref.watch(libraryEntriesProvider(type: state.type)).value ??
              const <LibraryEntry>[])
        if (e.item.title.toLowerCase().contains(needle)) e,
    ];
    final empty = [
      for (final g in state.groups)
        if (!g.loading && g.error == null && g.items.isEmpty) g.sourceName,
    ];
    return [
      ?_types(context, ref, state, search),
      if (shelf.isNotEmpty) ...[
        nativeInset(
          width,
          nativeSectionHeader(title: context.l10n.inLibrarySection),
        ),
        nativeInset(
          width,
          BloomNativeColumn(
            spacing: 8,
            children: [for (final entry in shelf) _match(context, ref, entry)],
          ),
        ),
      ],
      if (state.groups.isEmpty)
        BloomNativeContentUnavailable(
          title: switch (state.type) {
            null => context.l10n.noEnabledSourcesAny,
            final type => context.l10n.noEnabledSourcesOfType(
              type.label(context.l10n),
            ),
          },
          description: context.l10n.noEnabledSourcesHint,
          systemImage: 'square.stack.3d.up',
          actions: BloomNativeButton(
            label: context.l10n.openSourceManager,
            style: BloomNativeButtonStyle.glassProminent,
            onPressed: onManageSources,
          ),
        ),
      for (final group in state.groups)
        if (group.loading || group.error != null || group.items.isNotEmpty)
          ..._group(context, ref, group, state.keyword, search, width),
      if (empty.isNotEmpty)
        nativeInset(
          width,
          BloomNativeDisclosureGroup(
            title: context.l10n.sourcesNoResult(empty.length),
            expanded: _expanded,
            onExpandedChanged: (value) => update(() => _expanded = value),
            content: BloomNativeColumn(
              spacing: 8,
              children: [
                for (final (i, name) in empty.indexed)
                  BloomNativeText(name, key: '$i', secondary: true),
              ],
            ).frame(expandWidth: true, alignment: BloomNativeAlignment.leading),
          ),
        ),
    ];
  }

  /// 收藏里的一项：圆角 12 的卡片行，看过的右侧有「继续」（ios.md §4.3）。
  BloomNativeNode _match(
    BuildContext context,
    WidgetRef ref,
    LibraryEntry entry,
  ) {
    final item = entry.item;
    final progress = ref
        .watch(itemProgressProvider(item.sourceId, item.itemId))
        .value;
    return BloomNativeRow(
      key: '${entry.sourceId}/${entry.itemId}',
      children: [
        BloomNativeButton(
          key: 'open',
          label: item.title,
          style: BloomNativeButtonStyle.plain,
          onPressed: () => openFromLibrary(context, ref, item),
          child: nativeItemLabel(
            context,
            ref,
            sourceId: item.sourceId,
            cover: item.cover,
            headers: item.coverHeaders,
            title: item.title,
            subtitle: libraryMatchSubtitle(context, item, progress),
            subtitleLines: 1,
          ).background(AppColors.of(context).card),
        ),
        if (progress != null)
          BloomNativeButton(
            key: 'resume',
            label: context.l10n.resume,
            style: BloomNativeButtonStyle.bordered,
            shape: BloomNativeButtonShape.capsule,
            onPressed: () =>
                openFromLibrary(context, ref, item, progress: progress),
          ),
      ],
    ).padding(10).background(AppColors.of(context).card).clip(cornerRadius: 12);
  }

  List<BloomNativeNode> _group(
    BuildContext context,
    WidgetRef ref,
    SourceSearchGroup group,
    String keyword,
    SourceSearchController search,
    double width,
  ) {
    final shape = watchCoverShape(ref, group.sourceId);
    final cell =
        (shape == CoverShape.landscape ? 200.0 : 104.0) *
        (cupertinoLargeText(context) ? 1.5 : 1);
    void openSource() =>
        context.push(SourceHomeRoutes.path(group.sourceId, search: keyword));
    return [
      nativeInset(
        width,
        nativeSectionHeader(
          title: group.sourceName,
          // 出错时也能进去：登录、验证等处理都在源自己的搜索页里。
          actionLabel: group.items.isEmpty && group.error == null
              ? null
              : context.l10n.all,
          onAction: openSource,
        ),
      ),
      if (group.items.isNotEmpty)
        nativeShelf(
          spacing: 12,
          children: [
            // 源可能返回重复的条目，标识里带上序号。
            for (final (i, item) in group.items.indexed)
              nativeCoverCell(
                context,
                ref,
                key: '$i/${item.id}',
                sourceId: group.sourceId,
                title: item.title,
                titleLines: 1,
                cover: item.cover,
                headers: item.coverHeaders,
                width: cell,
                ratio: shape.aspectRatio,
                onTap: () => openSearchItem(
                  context,
                  sourceId: group.sourceId,
                  type: group.type,
                  item: item,
                ),
              ),
          ],
        ),
      if (group.loading) BloomNativeProgress(),
      if (group.error case final error?)
        nativeInset(
          width,
          BloomNativeRow(
            children: [
              BloomNativeText(
                errorText(error, context.l10n),
                style: BloomNativeTextStyle.footnote,
                secondary: true,
              ),
              BloomNativeSpacer(),
              BloomNativeButton(
                label: context.l10n.retry,
                style: BloomNativeButtonStyle.bordered,
                onPressed: () => search.loadMore(group.sourceId).ignore(),
              ),
            ],
          ),
        ),
    ];
  }
}
