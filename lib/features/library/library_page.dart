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
import '../../shared/ui/bold_text.dart';
import '../../shared/ui/cupertino_layout.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/material_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/ui/cupertino_scroll_edge.dart';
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
import '../../l10n/l10n.dart';
import '../../shared/source_error_text.dart';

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
      content: Text(context.l10n.removedFromLibrary(entry.item.title)),
      action: (label: context.l10n.undo, onPressed: undo),
    );
  }

  Future<void> _confirmRemove(LibraryEntry entry) async {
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
    if (!mounted) return;
    showAppSuccess(
      context,
      content: Text(context.l10n.removedFromLibrary(entry.item.title)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryEntriesProvider());
    final history = ref.watch(
      recentHistoryProvider(limit: _ContinueSection.limit),
    );
    final noLibrary = library.value?.isEmpty == true;
    // 没有收藏时要等历史也读完，才知道空状态上面有没有「继续」。
    final all = noLibrary && history.isLoading && !history.hasValue
        ? const AsyncLoading<List<LibraryEntry>>()
        : library;
    final hasHistory = history.value?.isNotEmpty == true;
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
    if (fluent) {
      return _fluentPage(context, all, entries, types, type, hasHistory);
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _materialPage(context, all, entries, types, type, hasHistory);
    }
    return _cupertinoPage(context, all, entries, types, type, hasHistory);
  }

  /// 一部都没收藏但有历史：上面是「继续」，下面是空状态 [status]。
  Widget _belowContinue(Widget status, {EdgeInsets insets = EdgeInsets.zero}) =>
      CustomScrollView(
        slivers: [
          SliverPadding(
            padding: insets,
            sliver: const SliverToBoxAdapter(child: _ContinueSection()),
          ),
          SliverPadding(
            padding: insets.copyWith(bottom: 24),
            sliver: SliverFillRemaining(hasScrollBody: false, child: status),
          ),
        ],
      );

  /// iOS 收藏（ios.md §5.1）。搜索入口在标签栏或侧边栏。
  Widget _cupertinoPage(
    BuildContext context,
    AsyncValue<List<LibraryEntry>> all,
    AsyncValue<List<LibraryEntry>> entries,
    Set<MediaType> types,
    MediaType? type,
    bool hasHistory,
  ) {
    final insets = cupertinoPageInsets(context);
    final empty = all.value?.isEmpty == true;
    final filters = <Object>[
      context.l10n.all,
      ...MediaType.values.where(types.contains),
      context.l10n.downloaded,
    ];
    final status = empty
        ? CupertinoStatusView(
            icon: Icons.bookmark_border_rounded,
            title: context.l10n.libraryEmpty,
            description: context.l10n.libraryEmptyHint,
            top: hasHistory ? 48 : null,
            actions: [const CupertinoImportButton()],
          )
        : switch (entries) {
            AsyncData(:final value) when value.isEmpty => CupertinoStatusView(
              icon: Icons.bookmark_border_rounded,
              title: _downloaded
                  ? context.l10n.libraryNoDownloaded
                  : _libraryEmptyText(context.l10n, type),
              top: 48,
            ),
            AsyncError(:final error) => CupertinoStatusView(
              icon: Icons.error_outline_rounded,
              title: context.l10n.libraryLoadFailed,
              description: errorText(error, context.l10n),
              top: 48,
            ),
            _ => null,
          };
    return AppPage(
      largeTitle: true,
      underBar: true,
      title: context.l10n.library,
      body: LayoutBuilder(
        builder: (context, constraints) => CustomScrollView(
          clipBehavior: cupertinoPadClip(context),
          slivers: [
            const SliverBarInset(),
            if (!empty || hasHistory)
              const SliverToBoxAdapter(child: _ContinueSection()),
            if (!empty)
              SliverPadding(
                padding: insets,
                sliver: SliverToBoxAdapter(
                  child: cupertinoSegmentedWidth(
                    context,
                    AppSegmented<Object>(
                      segments: [
                        for (final filter in filters)
                          AppSegment(
                            value: filter,
                            label: Text(
                              filter is MediaType
                                  ? filter.label(context.l10n)
                                  : filter.toString(),
                              key: filter == context.l10n.downloaded
                                  ? const ValueKey('shelf-filter-downloaded')
                                  : null,
                            ),
                          ),
                      ],
                      selected: _downloaded
                          ? context.l10n.downloaded
                          : type ?? context.l10n.all,
                      onChanged: (value) => setState(() {
                        _type = value is MediaType ? value : null;
                        _downloaded = value == context.l10n.downloaded;
                      }),
                    ),
                  ),
                ),
              ),
            if (status != null)
              SliverPadding(
                // 上面有「继续」时可能要滚动，底部让出浮着的标签栏。
                padding: EdgeInsets.only(
                  bottom: empty && hasHistory
                      ? 30 + MediaQuery.paddingOf(context).bottom
                      : 0,
                ),
                sliver: SliverFillRemaining(
                  hasScrollBody: false,
                  child: status,
                ),
              )
            else
              SliverPadding(
                // 分段控件的触控区已在上下各留 8。
                padding: insets.copyWith(
                  top: 6,
                  bottom: 30 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: SliverGrid.builder(
                  gridDelegate: cupertinoCoverGrid(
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
          ],
        ),
      ),
    );
  }

  Widget _materialPage(
    BuildContext context,
    AsyncValue<List<LibraryEntry>> all,
    AsyncValue<List<LibraryEntry>> entries,
    Set<MediaType> types,
    MediaType? type,
    bool hasHistory,
  ) {
    final insets = materialPageInsets(context);
    Widget page(Widget body) => AppPage(
      search: topLevelSearch(context),
      title: context.l10n.library,
      body: body,
    );

    if (all.value?.isEmpty == true) {
      final status = MaterialStatusView(
        icon: Icons.bookmark_border,
        title: context.l10n.libraryEmpty,
        description: context.l10n.libraryEmptyHint,
        top: hasHistory ? 48 : 160,
        actions: [
          AppButton(
            variant: AppButtonVariant.primary,
            onPressed: () => showImportSourceDialog(context),
            child: Text(context.l10n.importSource),
          ),
        ],
      );
      return page(hasHistory ? _belowContinue(status) : status);
    }
    final placeholder = switch (entries) {
      AsyncData(:final value) when value.isEmpty => (
        Icons.bookmark_border,
        _downloaded
            ? context.l10n.libraryNoDownloaded
            : _libraryEmptyText(context.l10n, type),
        null,
      ),
      AsyncError(:final error) => (
        Icons.error_outline,
        context.l10n.libraryLoadFailed,
        errorText(error, context.l10n),
      ),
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
                        label: Text(t?.label(context.l10n) ?? context.l10n.all),
                        selected: !_downloaded && type == t,
                        onSelected: (_) => setState(() {
                          _type = t;
                          _downloaded = false;
                        }),
                      ),
                    AppChoiceChip(
                      key: const ValueKey('shelf-filter-downloaded'),
                      label: Text(context.l10n.downloaded),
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
    bool hasHistory,
  ) {
    final insets = fluentPageInsets(context).copyWith(top: 0);
    final empty = all.value?.isEmpty == true;
    if (empty) {
      final colors = AppColors.of(context);
      final status = Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          AppIcon(Icons.bookmark_border, size: 48, color: colors.textSecondary),
          Text(
            context.l10n.libraryEmpty,
            style: AppTypography.of(context).groupTitle,
          ),
          Text(
            context.l10n.libraryEmptyHintDrop,
            textAlign: TextAlign.center,
            style: AppTypography.of(context).body
                .copyWith(color: colors.textSecondary),
          ),
          AppButton(
            onPressed: () => showImportSourceDialog(context),
            child: Text(context.l10n.importSource),
          ),
        ],
      );
      if (hasHistory) {
        return AppPage(
          title: context.l10n.library,
          body: _belowContinue(
            FluentEmptyPosition(top: 48, reserveTop: true, child: status),
            insets: insets,
          ),
        );
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          AppPage(title: context.l10n.library, body: SizedBox.shrink()),
          Padding(
            padding: insets,
            child: FluentEmptyPosition(child: status),
          ),
        ],
      );
    }
    final filters = <Object>[
      context.l10n.all,
      ...MediaType.values.where(types.contains),
      context.l10n.downloaded,
    ];
    final selected = _downloaded
        ? context.l10n.downloaded
        : type ?? context.l10n.all;
    return AppPage(
      title: context.l10n.library,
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
                              ? filter.label(context.l10n)
                              : filter.toString(),
                        ),
                      ),
                  ],
                  selected: selected,
                  onChanged: (value) => setState(() {
                    _type = value is MediaType ? value : null;
                    _downloaded = value == context.l10n.downloaded;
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
                              ? context.l10n.libraryLoadFailedReason(
                                  entries.error!,
                                )
                              : _downloaded
                              ? context.l10n.libraryNoDownloaded
                              : _libraryEmptyText(context.l10n, type),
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
    if (style == AppPlatformStyle.cupertino) return _cupertino(context, recent);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.resume,
                  style: AppTypography.of(context).groupTitle,
                ),
              ),
              AppButton(
                variant: AppButtonVariant.text,
                onPressed: () => context.go(MeRoutes.history),
                child: Text(context.l10n.allHistory),
              ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final count = recent?.length ?? 4;
            final visible = ((constraints.maxWidth + 12) / 212).floor().clamp(
              0,
              count,
            );
            if (visible == 0) return const SizedBox.shrink();
            return SizedBox(
              height:
                  78 +
                  2 *
                      (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(
                        0,
                        double.infinity,
                      ),
              child: ListView.separated(
                clipBehavior: Clip.none,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: visible,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) => recent == null
                    ? const SkeletonBox(width: 200, radius: 8, card: true)
                    : _ContinueCard(progress: recent[i]),
              ),
            );
          },
        ),
      ],
    );
  }

  /// 标题 22 号，下面是可横滑的卡片，宽 190（ios.md §4.3）。
  Widget _cupertino(BuildContext context, List<ItemProgress>? recent) {
    final insets = cupertinoPageInsets(context);
    final text = MediaQuery.textScalerOf(context);
    // 上下内边距 20 + 封面 56；文字放大后按文字高度撑开。
    final lines = text.scale(20).ceil() + text.scale(18).ceil();
    final height = 20 + math.max<double>(56, lines + 3 + 8);
    // 辅助功能字号下加宽，否则标题只剩一两个字（§8）。
    final cardWidth = cupertinoLargeText(context)
        ? math.min(
            420.0,
            MediaQuery.sizeOf(context).width - insets.horizontal - 24,
          )
        : 190.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: insets,
          child: CupertinoSectionHeader(
            title: context.l10n.resume,
            large: true,
            actionLabel: context.l10n.allHistory,
            onAction: () => context.go(MeRoutes.history),
          ),
        ),
        // 标题行高 44，比文字上下各多 8。
        const SizedBox(height: 6),
        SizedBox(
          height: height,
          child: CupertinoPadBleed(
            builder: (context, bleed) => ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: insets.copyWith(left: insets.left + bleed),
              itemCount: recent?.length ?? 4,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, i) => SizedBox(
                width: cardWidth,
                child: recent == null
                    ? const SkeletonBox(radius: 12, card: true)
                    : _ContinueCard(progress: recent[i]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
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
          title: context.l10n.resume,
          style: AppTypography.of(context).sectionTitle,
          insets: insets + EdgeInsets.symmetric(horizontal: compact ? 4 : 0),
          actionLabel: context.l10n.allHistory,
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

class _ContinueCard extends ConsumerWidget {
  const _ContinueCard({required this.progress});

  final ItemProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = progress;
    final page = p.page;
    final count = p.pageCount;
    final fraction = page != null && count != null && count > 0
        ? ((page + 1) / count).clamp(0.0, 1.0)
        : null;
    final style = AppPlatformStyle.of(context);
    if (style != AppPlatformStyle.fluent) {
      return _mobile(context, ref, fraction);
    }
    return SizedBox(
      width: 200,
      child: FluentContentCard(
        child: CoverAction(
          fluentCard: true,
          borderRadius: BorderRadius.circular(8),
          label: context.l10n.continueCardLabel(
            p.item.title,
            watchCoverSourceName(ref, p.sourceId),
            progressLabel(p, context.l10n),
          ),
          key: ValueKey('continue-${p.sourceId}-${p.itemId}'),
          onTap: () => openFromLibrary(context, ref, p.item, progress: p),
          actions: _actions(context, ref),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              spacing: 10,
              children: [
                SizedBox(
                  width: 42,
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
                        TruncationTooltip(
                          message: p.item.title,
                          child: Text(
                            p.item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          fraction != null
                              ? '${p.unitTitle} · ${(fraction * 100).round()}%'
                              : fluentHistoryProgressLabel(p, context.l10n),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.of(context).caption,
                        ),
                        if (fraction != null) ...[
                          const SizedBox.shrink(),
                          AppProgressBar(value: fraction),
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

  List<AppDialogAction<VoidCallback>> _actions(
    BuildContext context,
    WidgetRef ref,
  ) => [
    AppDialogAction(
      label: context.l10n.resume,
      icon: Icons.play_arrow,
      onPressed: () =>
          () =>
              openFromLibrary(context, ref, progress.item, progress: progress),
    ),
    if (progress.item.mediaType != MediaType.video)
      AppDialogAction(
        label: context.l10n.viewDetails,
        icon: Icons.open_in_new,
        onPressed: () =>
            () => openFromLibrary(context, ref, progress.item),
      ),
  ];

  /// 安卓与 iOS 结构相同，圆角、底色与字号不同（android.md §5.1、ios.md §5.1）。
  Widget _mobile(BuildContext context, WidgetRef ref, double? fraction) {
    final p = progress;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final type = AppTypography.of(context);
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    final corners = BorderRadius.circular(cupertino ? 12 : 16);
    final source = watchCoverSourceName(ref, p.sourceId);
    final label = fraction == null
        ? fluentHistoryProgressLabel(p, context.l10n)
        : '${p.unitTitle} · ${(fraction * 100).round()}%';
    final cover = _SheetCover(item: p.item);
    return Material(
      color: cupertino ? AppColors.of(context).card : scheme.surfaceContainer,
      borderRadius: corners,
      clipBehavior: Clip.antiAlias,
      child: CoverAction(
        key: ValueKey('continue-${p.sourceId}-${p.itemId}'),
        borderRadius: corners,
        label: context.l10n.continueCardLabel(p.item.title, source, label),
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
                width: cupertino ? 56 : 48,
                aspectRatio: cupertino ? 1 : 3 / 4,
                blurFill: cupertino,
                borderRadius: BorderRadius.circular(cupertino ? 6 : 10),
                sourceId: p.sourceId,
                url: p.item.cover,
                headers: p.item.coverHeaders,
              ),
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: cupertino ? 3 : 4,
                    children: [
                      Text(
                        p.item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: cupertino
                            ? type.body.copyWith(
                                fontWeight: systemWeight(
                                  context,
                                  FontWeight.w600,
                                ),
                              )
                            : theme.textTheme.titleMedium?.copyWith(
                                fontSize: 15,
                                height: 1.4,
                              ),
                      ),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: cupertino
                            ? type.supporting
                            : theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                      ),
                      if (fraction != null)
                        Padding(
                          padding: EdgeInsets.only(top: cupertino ? 1 : 4),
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
    if (AppPlatformStyle.of(context) != AppPlatformStyle.fluent) {
      return _mobile(context, ref);
    }
    return CoverAction(
      label: context.l10n.titleAndSource(
        item.title,
        watchCoverSourceName(ref, item.sourceId),
      ),
      key: ValueKey('shelf-${item.sourceId}-${item.itemId}'),
      borderRadius: BorderRadius.circular(AppTokens.coverRadius(context)),
      onTap: onTap,
      actions: [
        AppDialogAction(
          label: context.l10n.open,
          icon: Icons.open_in_new,
          onPressed: () => onTap,
        ),
        AppDialogAction(
          label: context.l10n.removeFromLibrary,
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
          child: TruncationTooltip(
            message: item.title,
            child: Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.of(context).coverTitle,
            ),
          ),
        ),
      ),
    );
  }

  Widget _mobile(BuildContext context, WidgetRef ref) {
    final item = entry.item;
    final source = watchCoverSourceName(ref, item.sourceId);
    final progress = ref
        .watch(itemProgressProvider(item.sourceId, item.itemId))
        .value;
    final cover = CoverImage(
      sourceId: item.sourceId,
      url: item.cover,
      headers: item.coverHeaders,
      expand: true,
    );
    return CoverAction(
      key: ValueKey('shelf-${item.sourceId}-${item.itemId}'),
      label: [
        item.title,
        source,
        if (progress != null) context.l10n.readToUnit(progress.unitTitle),
      ].join(context.l10n.labelSeparator),
      sheet: (
        title: item.title,
        subtitle: [
          source,
          if (progress != null) context.l10n.readToUnit(progress.unitTitle),
        ].join(' · '),
        cover: _SheetCover(item: item),
      ),
      onTap: onTap,
      actions: [
        if (progress != null)
          AppDialogAction(
            label: context.l10n.resume,
            icon: Icons.play_arrow,
            onPressed: () =>
                () => openFromLibrary(context, ref, item, progress: progress),
          ),
        if (item.mediaType != MediaType.video)
          AppDialogAction(
            label: context.l10n.details,
            icon: Icons.info_outline,
            onPressed: () => onTap,
          ),
        AppDialogAction(
          label: context.l10n.removeFromLibrary,
          icon: Icons.delete_outline,
          isDestructive: true,
          onPressed: () => onRemove,
        ),
      ],
      preview: cover,
      child: _ShelfTileLayout(
        cover: cover,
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
      const gap = SearchItemCard.titleGap;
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

/// 没有收藏时的说明；[type] 为空表示全部类型。
String _libraryEmptyText(AppLocalizations l10n, MediaType? type) => type == null
    ? l10n.libraryNoItems
    : l10n.libraryNoneOfType(type.label(l10n));
