import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../shared/download/providers.dart';
import '../../shared/history/providers.dart';
import '../../shared/library/providers.dart';
import '../../shared/source_error_text.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/cupertino_layout.dart' show cupertinoLargeText;
import '../../shared/ui/native/native_bar.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../common/cover_action.dart';
import '../common/search_item_grid.dart';
import '../sources/labels.dart';
import '../sources/native_sources.dart' show nativeImportMenu;
import 'history_page.dart'
    show fluentHistoryProgressLabel, nativeHistory, nativeHistoryBar;
import 'library_routes.dart';
import 'open_item.dart';

/// 「收藏」（docs/design/ios.md §13）：继续、类型筛选与封面网格。
class NativeLibraryPage extends NativeStackPage {
  static const _recent = 10;

  MediaType? _type;
  bool _downloaded = false;

  @override
  List<List<NativeBarItem>> bar(BuildContext context, WidgetRef ref) =>
      path.lastOrNull == LibraryRoutes.history
      ? nativeHistoryBar(context, ref)
      : const [];

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    LibraryEntry entry,
  ) async {
    final ok = await showAppDialog<bool>(
      context: context,
      title: Text(context.l10n.removeFromLibrary),
      content: Text(context.l10n.removeFromLibraryQuestion(entry.item.title)),
      actions: [
        AppDialogAction(label: context.l10n.cancel, onPressed: () => false),
        AppDialogAction(
          label: context.l10n.confirmRemoveFromLibrary,
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok != true) return;
    await ref
        .read(libraryRepositoryProvider)
        .remove(entry.sourceId, entry.itemId);
  }

  @override
  BloomNativeNode build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryEntriesProvider());
    final history = ref.watch(recentHistoryProvider(limit: _recent));
    final downloaded = _downloaded
        ? ref.watch(downloadedItemKeysProvider)
        : const AsyncData(<(String, String)>{});
    final all = library.value;
    final width = nativeContentWidth(context);
    final recent = history.value ?? const <ItemProgress>[];

    // 筛选只列收藏中出现的类型；所选类型已不在收藏中时按全部显示。
    final types = {for (final e in all ?? const []) e.item.mediaType};
    final type = types.contains(_type) ? _type : null;
    final keys = downloaded.value;
    final entries = all == null || keys == null
        ? null
        : [
            for (final e in all)
              if (_downloaded
                  ? keys.contains((e.sourceId, e.itemId))
                  : type == null || e.item.mediaType == type)
                e,
          ];
    final error = library.error ?? downloaded.error;

    final Object selected = _downloaded ? true : type ?? false;
    final BloomNativeNode content;
    if (all != null && all.isEmpty) {
      content = BloomNativeContentUnavailable(
        title: context.l10n.libraryEmpty,
        description: context.l10n.libraryEmptyHint,
        systemImage: 'bookmark',
        actions: nativeImportMenu(context),
      );
    } else if (error != null) {
      content = BloomNativeContentUnavailable(
        title: context.l10n.libraryLoadFailed,
        description: errorText(error, context.l10n),
        systemImage: 'exclamationmark.circle',
      );
    } else if (entries == null) {
      content = BloomNativeProgress();
    } else if (entries.isEmpty) {
      content = BloomNativeContentUnavailable(
        title: _downloaded
            ? context.l10n.libraryNoDownloaded
            : context.l10n.libraryEmpty,
        systemImage: 'bookmark',
      );
    } else {
      content = nativeInset(width, _grid(context, ref, entries, width));
    }

    return stack(
      destinations: {
        LibraryRoutes.history: (
          context.l10n.history,
          () => nativeHistory(context, ref),
        ),
      },
      // 只有空状态时不滚动，提示由系统放在页面中间。
      root:
          (all != null && all.isEmpty && recent.isEmpty
                  ? content
                  : nativeScrollPage([
                      if (recent.isNotEmpty) ...[
                        nativeInset(
                          width,
                          nativeSectionHeader(
                            title: context.l10n.resume,
                            actionLabel: context.l10n.allHistory,
                            onAction: () => push(LibraryRoutes.history),
                          ),
                        ),
                        nativeShelf(
                          spacing: 12,
                          children: [
                            for (final p in recent) _continue(context, ref, p),
                          ],
                        ),
                      ],
                      if (all != null && all.isNotEmpty)
                        nativeInset(
                          width,
                          // 类型用枚举本身，「全部」为 false、「已下载」为 true。
                          nativeSegments<Object>(
                            label: context.l10n.library,
                            options: [
                              (false, context.l10n.all),
                              for (final t in MediaType.values.where(
                                types.contains,
                              ))
                                (t, t.label(context.l10n)),
                              (true, context.l10n.downloaded),
                            ],
                            selected: selected,
                            onSelected: (value) => update(() {
                              _type = value is MediaType ? value : null;
                              _downloaded = value == true;
                            }),
                          ),
                        ),
                      content,
                    ]))
              .navigationTitle(context.l10n.library),
    );
  }

  BloomNativeNode _grid(
    BuildContext context,
    WidgetRef ref,
    List<LibraryEntry> entries,
    double width,
  ) {
    final grid = cupertinoCoverGrid(context, width);
    final gap = grid.crossAxisSpacing;
    final cell = gridColumnWidth(width, grid.crossAxisCount, gap);
    return BloomNativeLazyGrid(
      count: grid.crossAxisCount,
      spacing: gap,
      children: [
        for (final entry in entries)
          BloomNativeContextMenu(
            key: '${entry.sourceId}/${entry.itemId}',
            actions: [
              BloomNativeContextAction(
                id: 'open',
                title: context.l10n.open,
                systemImage: 'arrow.up.right',
              ),
              BloomNativeContextAction(
                id: 'remove',
                title: context.l10n.removeFromLibrary,
                systemImage: 'trash',
                destructive: true,
              ),
            ],
            onSelected: (id) => id == 'remove'
                ? _remove(context, ref, entry).ignore()
                : openFromLibrary(context, ref, entry.item),
            child: nativeCoverCell(
              context,
              ref,
              key: 'cell',
              sourceId: entry.sourceId,
              title: entry.item.title,
              cover: entry.item.cover,
              headers: entry.item.coverHeaders,
              width: cell,
              ratio: CoverShape.portrait.aspectRatio,
              onTap: () => openFromLibrary(context, ref, entry.item),
            ),
          ),
      ],
    );
  }

  BloomNativeNode _continue(
    BuildContext context,
    WidgetRef ref,
    ItemProgress p,
  ) {
    final (page, count) = (p.page, p.pageCount);
    final fraction = page != null && count != null && count > 0
        ? ((page + 1) / count).clamp(0.0, 1.0)
        : null;
    final label = fraction == null
        ? fluentHistoryProgressLabel(p, context.l10n)
        : '${p.unitTitle} · ${(fraction * 100).round()}%';
    void resume() => openFromLibrary(context, ref, p.item, progress: p);
    return BloomNativeContextMenu(
      key: '${p.sourceId}/${p.itemId}',
      actions: [
        BloomNativeContextAction(
          id: 'resume',
          title: context.l10n.resume,
          systemImage: 'play.fill',
        ),
        if (p.item.mediaType != MediaType.video)
          BloomNativeContextAction(
            id: 'details',
            title: context.l10n.viewDetails,
            systemImage: 'info.circle',
          ),
      ],
      onSelected: (id) =>
          id == 'resume' ? resume() : openFromLibrary(context, ref, p.item),
      child: BloomNativeButton(
        key: 'card',
        label: context.l10n.continueCardLabel(
          p.item.title,
          watchCoverSourceName(ref, p.sourceId),
          label,
        ),
        style: BloomNativeButtonStyle.plain,
        onPressed: resume,
        child:
            BloomNativeRow(
                  children: [
                    nativeCover(
                      context,
                      ref,
                      sourceId: p.sourceId,
                      url: p.item.cover,
                      headers: p.item.coverHeaders,
                      width: 56,
                      height: 56,
                      radius: 6,
                    ),
                    BloomNativeColumn(
                      spacing: 3,
                      children: [
                        BloomNativeText(
                          p.item.title,
                          style: BloomNativeTextStyle.subheadline,
                          bold: true,
                          maxLines: 1,
                        ),
                        BloomNativeText(
                          label,
                          style: BloomNativeTextStyle.footnote,
                          secondary: true,
                          maxLines: 1,
                        ),
                        if (fraction != null)
                          BloomNativeProgress(value: fraction),
                      ],
                    ).frame(
                      expandWidth: true,
                      alignment: BloomNativeAlignment.leading,
                    ),
                  ],
                )
                .padding(10)
                .frame(width: cupertinoLargeText(context) ? 320 : 190)
                .background(AppColors.of(context).card)
                .clip(cornerRadius: 12),
      ),
    );
  }
}
