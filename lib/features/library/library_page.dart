import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../shared/download/providers.dart';
import '../../shared/history/providers.dart';
import '../../shared/image/source_image.dart';
import '../../shared/library/providers.dart';
import '../../shared/share/item_share.dart';
import '../../shared/share/share_service.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../common/source_session.dart';
import '../me/me_routes.dart';
import '../common/cover_action.dart';
import '../search/search_entry.dart';
import '../sources/labels.dart';
import 'history_page.dart';
import 'open_item.dart';

enum _ShelfAction { share, remove }

/// 书架（首页，architecture §4.7）：搜索入口、「继续」、类型筛选与书架网格在同一页。
/// 历史与下载在「我的」里（宽屏在侧栏）。
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  /// 类型筛选；null 为全部类型。
  MediaType? _type;

  /// 「已下载」筛选：只列有已下载章节的条目（与类型筛选互斥）。
  bool _downloaded = false;

  Future<void> _showShelfActions(
    BuildContext anchor,
    LibraryEntry entry,
  ) async {
    final sources = ref.read(installedSourcesProvider()).value;
    final source = sources == null
        ? null
        : findInstalledSource(sources, entry.sourceId);
    final shareText = itemShareText(
      title: entry.item.title,
      itemId: entry.itemId,
      baseUrl: source?.manifest?.baseUrl,
      sourceName: source?.name,
    );
    final action = await showAppDialog<_ShelfAction>(
      context: anchor,
      title: const Text('移出书架'),
      content: Text('确定把「${entry.item.title}」移出书架吗？阅读进度会保留。'),
      actions: [
        AppDialogAction(label: '取消', onPressed: () => null),
        if (shareText != null)
          AppDialogAction(label: '分享', onPressed: () => _ShelfAction.share),
        AppDialogAction(
          label: '移出',
          onPressed: () => _ShelfAction.remove,
          isDestructive: true,
        ),
      ],
    );
    if (!mounted) return;
    if (action == _ShelfAction.share && shareText != null && anchor.mounted) {
      await shareItemFrom(anchor, ref.read(shareServiceProvider), shareText);
      return;
    }
    if (action != _ShelfAction.remove) return;
    await ref
        .read(libraryRepositoryProvider)
        .remove(entry.sourceId, entry.itemId);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('已移出「${entry.item.title}」')));
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(libraryEntriesProvider());
    // 提前加载源清单，长按时可直接使用源名及相对详情地址。
    ref.watch(installedSourcesProvider());
    final downloadedKeys = _downloaded
        ? ref.watch(downloadedItemKeysProvider)
        : const AsyncData(<(String, String)>{});
    // 筛选只列书架中出现的类型；所选类型已不在书架中时按全部显示。
    final types = {
      for (final e in all.value ?? const <LibraryEntry>[]) e.item.mediaType,
    };
    final type = types.contains(_type) ? _type : null;
    final AsyncValue<List<LibraryEntry>> entries = switch ((
      all,
      downloadedKeys,
    )) {
      (AsyncData(value: final list), AsyncData(value: final keys)) => AsyncData(
        [
          for (final e in list)
            if (_downloaded
                ? keys.contains((e.sourceId, e.itemId))
                : type == null || e.item.mediaType == type)
              e,
        ],
      ),
      (AsyncError(:final error, :final stackTrace), _) ||
      (
        _,
        AsyncError(:final error, :final stackTrace),
      ) => AsyncError(error, stackTrace),
      _ => const AsyncLoading(),
    };
    final expanded = WindowClass.of(context) == WindowClass.expanded;
    return Scaffold(
      appBar: AppBar(title: const Text('书架')),
      body: CustomScrollView(
        slivers: [
          if (!expanded) const SliverToBoxAdapter(child: SearchEntry()),
          const SliverToBoxAdapter(child: _ContinueSection()),
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                spacing: 8,
                children: [
                  for (final t in <MediaType?>[
                    null,
                    ...MediaType.values.where(types.contains),
                  ])
                    ChoiceChip(
                      label: Text(t?.label ?? '全部'),
                      selected: !_downloaded && type == t,
                      onSelected: (_) => setState(() {
                        _type = t;
                        _downloaded = false;
                      }),
                    ),
                  ChoiceChip(
                    key: const ValueKey('shelf-filter-downloaded'),
                    avatar: const Icon(Icons.download_done, size: 18),
                    label: const Text('已下载'),
                    selected: _downloaded,
                    onSelected: (_) => setState(() => _downloaded = true),
                  ),
                ],
              ),
            ),
          ),
          switch (entries) {
            AsyncData(:final value) when value.isEmpty => SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.collections_bookmark_outlined,
                message: _downloaded
                    ? '书架里还没有已下载的条目'
                    : type == null
                    ? '书架是空的'
                    : '书架里还没有${type.label}',
              ),
            ),
            AsyncData(:final value) => SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 150,
                  childAspectRatio: 0.58,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                ),
                itemCount: value.length,
                itemBuilder: (context, i) => _ShelfTile(
                  entry: value[i],
                  onTap: () => openFromLibrary(context, ref, value[i].item),
                  onLongPress: (anchor) => _showShelfActions(anchor, value[i]),
                ),
              ),
            ),
            AsyncError(:final error) => SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.error_outline,
                message: '书架加载失败：$error',
              ),
            ),
            _ => const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            ),
          },
        ],
      ),
    );
  }
}

/// 「继续」：最近 10 条历史的横排卡片。点卡片从记录的进度继续，长按进入详情；没有历史时不显示。
class _ContinueSection extends ConsumerWidget {
  const _ContinueSection();

  static const limit = 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentHistoryProvider(limit: limit)).value;
    if (recent == null || recent.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(
            children: [
              Expanded(child: Text('继续', style: theme.textTheme.titleMedium)),
              TextButton(
                onPressed: () => context.go(MeRoutes.history),
                child: const Text('全部历史'),
              ),
            ],
          ),
        ),
        SizedBox(
          height:
              96 +
              3 *
                  (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(
                    0,
                    double.infinity,
                  ),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: recent.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) => _ContinueCard(progress: recent[i]),
          ),
        ),
      ],
    );
  }
}

class _ContinueCard extends ConsumerWidget {
  const _ContinueCard({required this.progress});

  final ItemProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = progress;
    final theme = Theme.of(context);
    final page = p.page;
    final count = p.pageCount;
    final fraction = page != null && count != null && count > 0
        ? ((page + 1) / count).clamp(0.0, 1.0)
        : null;
    return SizedBox(
      width: 248,
      child: Card.filled(
        color: AppColors.of(context).card,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: CoverAction(
          label:
              '继续：${p.item.title}，${watchCoverSourceName(ref, p.sourceId)}，${progressLabel(p)}',
          key: ValueKey('continue-${p.sourceId}-${p.itemId}'),
          onTap: () => openFromLibrary(context, ref, p.item, progress: p),
          onLongPress: () => openFromLibrary(context, ref, p.item),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              spacing: 10,
              children: [
                SizedBox(
                  width: 54,
                  child: CoverImage(
                    sourceId: p.item.sourceId,
                    url: p.item.cover,
                    headers: p.item.coverHeaders,
                  ),
                ),
                Expanded(
                  child: Semantics(
                    excludeSemantics: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 2,
                      children: [
                        Text(
                          p.item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        Text(
                          progressLabel(p),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          relativeTime(p.updatedAt, DateTime.now()),
                          maxLines: 1,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (fraction != null) ...[
                          const SizedBox(height: 4),
                          LinearProgressIndicator(value: fraction),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShelfTile extends ConsumerWidget {
  const _ShelfTile({
    required this.entry,
    required this.onTap,
    required this.onLongPress,
  });

  final LibraryEntry entry;
  final VoidCallback onTap;
  final void Function(BuildContext) onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = entry.item;
    return CoverAction(
      label: '${item.title}，${watchCoverSourceName(ref, item.sourceId)}',
      key: ValueKey('shelf-${item.sourceId}-${item.itemId}'),
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      onLongPress: () => onLongPress(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 封面占满标题之外的高度：标题换行或系统字号放大时封面缩小，而不是溢出。
          Expanded(
            child: CoverImage(
              sourceId: item.sourceId,
              url: item.cover,
              headers: item.coverHeaders,
              expand: true,
            ),
          ),
          const SizedBox(height: 6),
          Semantics(
            excludeSemantics: true,
            child: Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.of(context).coverTitle,
            ),
          ),
        ],
      ),
    );
  }
}
