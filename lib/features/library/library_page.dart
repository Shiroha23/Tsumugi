import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/download/providers.dart';
import '../../shared/history/providers.dart';
import '../../shared/image/source_image.dart';
import '../../shared/library/providers.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/material_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/fluent_selector_transition.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/common.dart';
import '../common/cover_action.dart';
import '../common/search_item_card.dart';
import '../common/search_item_grid.dart';
import '../me/me_routes.dart';
import '../search/search_entry.dart';
import '../sources/labels.dart';
import '../sources/import_source_dialog.dart';
import 'history_page.dart';
import 'open_item.dart';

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

  Future<void> _remove(LibraryEntry entry) async {
    if (AppPlatformStyle.of(context) != AppPlatformStyle.material) {
      return _confirmRemove(entry);
    }
    // 安卓直接移除，由提示条提供撤销（android.md §6）。
    final undo = await ref
        .read(libraryRepositoryProvider)
        .removeWithUndo(entry.sourceId, entry.itemId);
    if (!mounted || undo == null) return;
    showAppMessage(
      context,
      replace: true,
      content: Text('已取消收藏「${entry.item.title}」'),
      action: (label: '撤销', onPressed: undo),
    );
  }

  Future<void> _confirmRemove(LibraryEntry entry) async {
    final ok = await showAppDialog<bool>(
      context: context,
      title: const Text('取消收藏'),
      content: Text('确定对「${entry.item.title}」取消收藏吗？阅读进度会保留。'),
      actions: [
        AppDialogAction(label: '取消', onPressed: () => false),
        AppDialogAction(
          label: '确认取消收藏',
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok != true) return;
    await ref
        .read(libraryRepositoryProvider)
        .remove(entry.sourceId, entry.itemId);
    if (!mounted) return;
    showAppMessage(
      context,
      replace: true,
      content: Text('已取消收藏「${entry.item.title}」'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(libraryEntriesProvider());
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
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    if (fluent) return _fluentPage(context, all, entries, types, type);
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _materialPage(context, all, entries, types, type);
    }
    final searchInPage =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino &&
        WindowClass.of(context) != WindowClass.expanded;
    return AppPage(
      largeTitle: true,
      title: '收藏',
      body: CustomScrollView(
        slivers: [
          if (searchInPage) const SliverToBoxAdapter(child: SearchEntry()),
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
                    AppChoiceChip(
                      label: Text(t?.label ?? '全部'),
                      selected: !_downloaded && type == t,
                      onSelected: (_) => setState(() {
                        _type = t;
                        _downloaded = false;
                      }),
                    ),
                  AppChoiceChip(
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
                icon: Icons.bookmark_border,
                message: _downloaded
                    ? '收藏里还没有已下载的条目'
                    : type == null
                    ? '还没有收藏'
                    : '收藏里还没有${type.label}',
              ),
            ),
            AsyncError(:final error) => SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.error_outline,
                message: '收藏加载失败：$error',
              ),
            ),
            _ => SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 150,
                  childAspectRatio: 0.58,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                ),
                itemCount: entries.value?.length ?? 18,
                itemBuilder: (context, i) {
                  final entry = entries.value?[i];
                  if (entry == null) {
                    return const _ShelfTileLayout(
                      cover: SkeletonCover(aspectRatio: null),
                      title: Align(
                        alignment: AlignmentDirectional.topStart,
                        child: SkeletonBox(width: 84, height: 10),
                      ),
                    );
                  }
                  return _ShelfTile(
                    entry: entry,
                    onTap: () => openFromLibrary(context, ref, entry.item),
                    onRemove: () => _confirmRemove(entry),
                  );
                },
              ),
            ),
          },
        ],
      ),
    );
  }

  Widget _materialPage(
    BuildContext context,
    AsyncValue<List<LibraryEntry>> all,
    AsyncValue<List<LibraryEntry>> entries,
    Set<MediaType> types,
    MediaType? type,
  ) {
    final insets = materialPageInsets(context);
    Widget page(Widget body) =>
        AppPage(search: topLevelSearch(context), title: '收藏', body: body);

    if (all.value?.isEmpty == true) {
      return page(
        MaterialStatusView(
          icon: Icons.bookmark_border,
          title: '还没有收藏',
          description: '先导入一个源，再从源里收藏作品。',
          actions: [
            AppButton(
              variant: AppButtonVariant.primary,
              onPressed: () => showImportSourceDialog(context),
              child: const Text('导入源'),
            ),
          ],
        ),
      );
    }
    final placeholder = switch (entries) {
      AsyncData(:final value) when value.isEmpty => (
        Icons.bookmark_border,
        _downloaded ? '收藏里还没有已下载的条目' : '收藏里还没有${type?.label ?? '条目'}',
        null,
      ),
      AsyncError(:final error) => (Icons.error_outline, '收藏加载失败', '$error'),
      _ => null,
    };
    return page(
      LayoutBuilder(
        builder: (context, constraints) => CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: _ContinueSection()),
            SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: insets,
                child: Row(
                  spacing: 8,
                  children: [
                    for (final t in <MediaType?>[
                      null,
                      ...MediaType.values.where(types.contains),
                    ])
                      AppChoiceChip(
                        label: Text(t?.label ?? '全部'),
                        selected: !_downloaded && type == t,
                        onSelected: (_) => setState(() {
                          _type = t;
                          _downloaded = false;
                        }),
                      ),
                    AppChoiceChip(
                      key: const ValueKey('shelf-filter-downloaded'),
                      label: const Text('已下载'),
                      selected: _downloaded,
                      onSelected: (_) => setState(() => _downloaded = true),
                    ),
                  ],
                ),
              ),
            ),
            if (placeholder case (final icon, final title, final description))
              SliverFillRemaining(
                hasScrollBody: false,
                child: MaterialStatusView(
                  icon: icon,
                  title: title,
                  description: description,
                  top: 48,
                ),
              )
            else
              SliverPadding(
                padding: insets.copyWith(top: 14, bottom: 24),
                sliver: SliverGrid.builder(
                  gridDelegate: materialCoverGrid(
                    context,
                    constraints.maxWidth - insets.horizontal,
                  ),
                  itemCount: entries.value?.length ?? 18,
                  itemBuilder: (context, i) {
                    final entry = entries.value?[i];
                    return entry == null
                        ? const SearchItemCardSkeleton()
                        : _ShelfTile(
                            entry: entry,
                            onTap: () =>
                                openFromLibrary(context, ref, entry.item),
                            onRemove: () => _remove(entry),
                          );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _fluentPage(
    BuildContext context,
    AsyncValue<List<LibraryEntry>> all,
    AsyncValue<List<LibraryEntry>> entries,
    Set<MediaType> types,
    MediaType? type,
  ) {
    final insets = fluentPageInsets(context).copyWith(top: 0);
    final empty = all.value?.isEmpty == true;
    if (empty) {
      final colors = AppColors.of(context);
      return Stack(
        fit: StackFit.expand,
        children: [
          const AppPage(title: '收藏', body: SizedBox.shrink()),
          Padding(
            padding: insets,
            child: FluentEmptyPosition(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  AppIcon(
                    Icons.bookmark_border,
                    size: 48,
                    color: colors.textSecondary,
                  ),
                  Text('还没有收藏', style: AppTypography.of(context).groupTitle),
                  Text(
                    '先导入一个源，或把源清单文件拖进窗口。',
                    textAlign: TextAlign.center,
                    style: AppTypography.of(context).body
                        .copyWith(color: colors.textSecondary),
                  ),
                  AppButton(
                    onPressed: () => showImportSourceDialog(context),
                    child: const Text('导入源'),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final filters = <Object>[
      '全部',
      ...MediaType.values.where(types.contains),
      '已下载',
    ];
    final selected = _downloaded ? '已下载' : type ?? '全部';
    return AppPage(
      title: '收藏',
      body: LayoutBuilder(
        builder: (context, constraints) => CustomScrollView(
          slivers: [
            SliverPadding(
              padding: insets,
              sliver: const SliverToBoxAdapter(child: _ContinueSection()),
            ),
            SliverPadding(
              padding: insets.copyWith(top: 16, bottom: 16),
              sliver: SliverToBoxAdapter(
                child: FluentSelectorBar<Object>(
                  segments: [
                    for (final filter in filters)
                      AppSegment(
                        value: filter,
                        label: Text(
                          filter is MediaType
                              ? filter.label
                              : filter.toString(),
                        ),
                      ),
                  ],
                  selected: selected,
                  onChanged: (value) => setState(() {
                    _type = value is MediaType ? value : null;
                    _downloaded = value == '已下载';
                  }),
                ),
              ),
            ),
            SliverPadding(
              padding: insets,
              sliver: FluentSelectorTransition.sliver(
                index: filters.indexOf(selected),
                selection: selected,
                sliver: entries.hasError || entries.value?.isEmpty == true
                    ? SliverFillRemaining(
                        hasScrollBody: false,
                        child: EmptyState(
                          icon: entries.hasError
                              ? Icons.error_outline
                              : Icons.bookmark_border,
                          message: entries.hasError
                              ? '收藏加载失败：${entries.error}'
                              : _downloaded
                              ? '收藏里还没有已下载的条目'
                              : '收藏里还没有${type?.label ?? '条目'}',
                        ),
                      )
                    : SliverGrid.builder(
                        gridDelegate: fluentCoverGrid(
                          context,
                          constraints.maxWidth - insets.horizontal,
                        ),
                        itemCount: entries.value?.length ?? 18,
                        itemBuilder: (context, i) {
                          final entry = entries.value?[i];
                          return entry == null
                              ? const SearchItemCardSkeleton()
                              : _ShelfTile(
                                  entry: entry,
                                  onTap: () =>
                                      openFromLibrary(context, ref, entry.item),
                                  onRemove: () => _confirmRemove(entry),
                                );
                        },
                      ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }
}

/// 「继续」：最近 10 条历史的横排卡片。点卡片从记录的进度继续。
class _ContinueSection extends ConsumerWidget {
  const _ContinueSection();

  static const limit = 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(recentHistoryProvider(limit: limit));
    final recent = history.value;
    final loading = history.isLoading && recent == null;
    final style = AppPlatformStyle.of(context);
    if (!loading && (recent == null || recent.isEmpty)) {
      return style == AppPlatformStyle.material
          ? materialPageTop(context)
          : const SizedBox.shrink();
    }
    if (style == AppPlatformStyle.material) return _material(context, recent);
    final theme = Theme.of(context);
    final fluent = style == AppPlatformStyle.fluent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: fluent
              ? const EdgeInsets.only(bottom: 8)
              : const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '继续',
                  style: fluent
                      ? AppTypography.of(context).groupTitle
                      : theme.textTheme.titleMedium,
                ),
              ),
              AppButton(
                variant: AppButtonVariant.text,
                onPressed: () => context.go(MeRoutes.history),
                child: const Text('全部历史'),
              ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final count = recent?.length ?? 4;
            final visible = fluent
                ? ((constraints.maxWidth + 12) / 212).floor().clamp(0, count)
                : count;
            if (visible == 0) return const SizedBox.shrink();
            return SizedBox(
              height:
                  (fluent ? 78 : 96) +
                  (fluent ? 2 : 3) *
                      (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(
                        0,
                        double.infinity,
                      ),
              child: ListView.separated(
                clipBehavior: fluent ? Clip.none : Clip.hardEdge,
                scrollDirection: Axis.horizontal,
                padding: fluent
                    ? EdgeInsets.zero
                    : const EdgeInsets.symmetric(horizontal: 16),
                physics: fluent ? const NeverScrollableScrollPhysics() : null,
                itemCount: visible,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) => recent == null
                    ? SkeletonBox(
                        width: fluent ? 200 : _continueCardWidth,
                        radius: fluent ? 8 : 12,
                        card: true,
                      )
                    : _ContinueCard(progress: recent[i]),
              ),
            );
          },
        ),
      ],
    );
  }

  /// 手机为可横滑的定宽卡片；宽屏放得下几张就等分成几张（android.md §5.1）。
  Widget _material(BuildContext context, List<ItemProgress>? recent) {
    final compact = WindowClass.of(context) == WindowClass.compact;
    final insets = materialPageInsets(context);
    final gap = compact ? 10.0 : 12.0;
    final text = MediaQuery.textScalerOf(context);
    // 上下内边距 20 + 封面 64；文字放大后按文字高度撑开。
    final height =
        20 + math.max<double>(64, text.scale(15 * 1.5 + 12 * 1.4) + 12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 标题行高 48，比画板的标题文字上下各多约 9，前后的间距相应减小。
        SizedBox(height: compact ? 0 : 16),
        AppSectionHeader(
          title: '继续',
          style: AppTypography.of(context).sectionTitle,
          insets: insets + EdgeInsets.symmetric(horizontal: compact ? 4 : 0),
          actionLabel: '全部历史',
          onAction: () => context.go(MeRoutes.history),
        ),
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, constraints) {
            final double width = constraints.maxWidth - insets.horizontal;
            // 画板：592 宽放 3 张，968 宽放 4 张。
            final slots = math.max<int>(
              1,
              ((width + gap) / (188 + gap)).floor(),
            );
            final cardWidth = compact
                ? 190.0
                : (width - (slots - 1) * gap) / slots;
            final count = recent?.length ?? 4;
            return SizedBox(
              height: height,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: insets,
                physics: compact ? null : const NeverScrollableScrollPhysics(),
                itemCount: compact ? count : math.min(slots, count),
                separatorBuilder: (_, _) => SizedBox(width: gap),
                itemBuilder: (context, i) => SizedBox(
                  width: cardWidth,
                  child: recent == null
                      ? const SkeletonBox(radius: 16, card: true)
                      : _ContinueCard(progress: recent[i]),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 14),
      ],
    );
  }
}

const _continueCardWidth = 248.0;

class _ContinueCard extends ConsumerWidget {
  const _ContinueCard({required this.progress});

  final ItemProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = progress;
    final theme = Theme.of(context);
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final page = p.page;
    final count = p.pageCount;
    final fraction = page != null && count != null && count > 0
        ? ((page + 1) / count).clamp(0.0, 1.0)
        : null;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _material(context, ref, fraction);
    }
    final action = CoverAction(
      fluentCard: true,
      borderRadius: fluent ? BorderRadius.circular(8) : null,
      label:
          '继续：${p.item.title}，${watchCoverSourceName(ref, p.sourceId)}，${progressLabel(p)}',
      key: ValueKey('continue-${p.sourceId}-${p.itemId}'),
      onTap: () => openFromLibrary(context, ref, p.item, progress: p),
      actions: _actions(context, ref),
      child: Padding(
        padding: EdgeInsets.all(fluent ? 10 : 8),
        child: Row(
          spacing: 10,
          children: [
            SizedBox(
              width: fluent ? 42 : 54,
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
                      style: fluent
                          ? theme.textTheme.titleMedium
                          : theme.textTheme.titleSmall,
                    ),
                    Text(
                      fluent && fraction != null
                          ? '${p.unitTitle} · ${(fraction * 100).round()}%'
                          : fluent
                          ? fluentHistoryProgressLabel(p)
                          : progressLabel(p),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: fluent
                          ? AppTypography.of(context).caption
                          : theme.textTheme.bodySmall,
                    ),
                    if (!fluent)
                      Text(
                        relativeTime(p.updatedAt, DateTime.now()),
                        maxLines: 1,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    if (fraction != null) ...[
                      SizedBox(height: fluent ? 0 : 4),
                      AppProgressBar(
                        value: fraction,
                        minHeight: fluent ? 3 : null,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return SizedBox(
      width: fluent ? 200 : _continueCardWidth,
      child: fluent
          ? FluentContentCard(child: action)
          : AppCard.filled(
              color: AppColors.of(context).card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(
                  AppTokens.cardRadius(context),
                ),
              ),
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: action,
            ),
    );
  }

  List<AppDialogAction<VoidCallback>> _actions(
    BuildContext context,
    WidgetRef ref,
  ) => [
    AppDialogAction(
      label: '继续',
      icon: Icons.play_arrow,
      onPressed: () =>
          () =>
              openFromLibrary(context, ref, progress.item, progress: progress),
    ),
    AppDialogAction(
      label: '查看详情',
      icon: Icons.open_in_new,
      onPressed: () =>
          () => openFromLibrary(context, ref, progress.item),
    ),
  ];

  Widget _material(BuildContext context, WidgetRef ref, double? fraction) {
    final p = progress;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final source = watchCoverSourceName(ref, p.sourceId);
    final label = fraction == null
        ? fluentHistoryProgressLabel(p)
        : '${p.unitTitle} · ${(fraction * 100).round()}%';
    final cover = _SheetCover(item: p.item);
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: CoverAction(
        key: ValueKey('continue-${p.sourceId}-${p.itemId}'),
        borderRadius: BorderRadius.circular(16),
        label: '继续：${p.item.title}，$source，$label',
        sheet: (
          title: p.item.title,
          subtitle: '$source · $label',
          cover: cover,
        ),
        onTap: () => openFromLibrary(context, ref, p.item, progress: p),
        actions: _actions(context, ref),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            spacing: 12,
            children: [
              CoverImage(
                width: 48,
                borderRadius: BorderRadius.circular(10),
                sourceId: p.sourceId,
                url: p.item.cover,
                headers: p.item.coverHeaders,
              ),
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 4,
                    children: [
                      Text(
                        p.item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 15,
                          height: 1.4,
                        ),
                      ),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (fraction != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: AppProgressBar(value: fraction),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 长按面板头部的封面：宽 40、圆角 8。
class _SheetCover extends StatelessWidget {
  const _SheetCover({required this.item});

  final LibraryItem item;

  @override
  Widget build(BuildContext context) => CoverImage(
    width: 40,
    borderRadius: BorderRadius.circular(8),
    sourceId: item.sourceId,
    url: item.cover,
    headers: item.coverHeaders,
  );
}

class _ShelfTile extends ConsumerWidget {
  const _ShelfTile({
    required this.entry,
    required this.onTap,
    required this.onRemove,
  });

  final LibraryEntry entry;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = entry.item;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _material(context, ref);
    }
    return CoverAction(
      label: '${item.title}，${watchCoverSourceName(ref, item.sourceId)}',
      key: ValueKey('shelf-${item.sourceId}-${item.itemId}'),
      borderRadius: BorderRadius.circular(AppTokens.coverRadius(context)),
      onTap: onTap,
      actions: [
        AppDialogAction(
          label: '打开',
          icon: Icons.open_in_new,
          onPressed: () => onTap,
        ),
        AppDialogAction(
          label: '取消收藏',
          icon: Icons.delete_outline,
          isDestructive: true,
          onPressed: () => onRemove,
        ),
      ],
      child: _ShelfTileLayout(
        cover: CoverImage(
          sourceId: item.sourceId,
          url: item.cover,
          headers: item.coverHeaders,
          expand: true,
        ),
        title: Semantics(
          excludeSemantics: true,
          child: Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.of(context).coverTitle,
          ),
        ),
      ),
    );
  }

  Widget _material(BuildContext context, WidgetRef ref) {
    final item = entry.item;
    final source = watchCoverSourceName(ref, item.sourceId);
    final progress = ref
        .watch(itemProgressProvider(item.sourceId, item.itemId))
        .value;
    return CoverAction(
      key: ValueKey('shelf-${item.sourceId}-${item.itemId}'),
      label: [
        item.title,
        source,
        if (progress != null) '读到${progress.unitTitle}',
      ].join('，'),
      sheet: (
        title: item.title,
        subtitle: [
          source,
          if (progress != null) '读到${progress.unitTitle}',
        ].join(' · '),
        cover: _SheetCover(item: item),
      ),
      onTap: onTap,
      actions: [
        if (progress != null)
          AppDialogAction(
            label: '继续',
            icon: Icons.play_arrow,
            onPressed: () =>
                () => openFromLibrary(context, ref, item, progress: progress),
          ),
        AppDialogAction(
          label: '详情',
          icon: Icons.info_outline,
          onPressed: () => onTap,
        ),
        AppDialogAction(
          label: '取消收藏',
          icon: Icons.delete_outline,
          isDestructive: true,
          onPressed: () => onRemove,
        ),
      ],
      child: _ShelfTileLayout(
        cover: CoverImage(
          sourceId: item.sourceId,
          url: item.cover,
          headers: item.coverHeaders,
          expand: true,
        ),
        title: ExcludeSemantics(
          child: Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.of(context).coverTitle,
          ),
        ),
      ),
    );
  }
}

class _ShelfTileLayout extends StatelessWidget {
  const _ShelfTileLayout({required this.cover, required this.title});

  final Widget cover;
  final Widget title;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = SearchItemCard.fluentTitleGap;
      final titleHeight = SearchItemCard.titleHeight(
        context,
      ).clamp(0.0, (constraints.maxHeight - gap).clamp(0.0, double.infinity));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: cover),
          SizedBox(height: gap),
          SizedBox(height: titleHeight, child: title),
        ],
      );
    },
  );
}
