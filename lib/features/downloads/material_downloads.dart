part of 'downloads_view.dart';

// 安卓的下载页与某部作品的章节页（docs/design/android.md §5.8、画板 A1-13、A1-14）。

/// 行尾的删除按钮等在行内靠右，右内边距比左侧小。
const _rowPadding = EdgeInsets.fromLTRB(16, 12, 8, 12);

/// 「我的 › 下载」：存储卡、正在下载、已下载与其他（已暂停、有失败）。
class MaterialDownloadsPage extends ConsumerWidget {
  const MaterialDownloadsPage({super.key, required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(downloadItemsProvider);
    final units = ref.watch(allDownloadUnitsProvider).value ?? const [];
    final manager = ref.read(downloadManagerProvider);
    final active = units.any(_isActive);
    final resumable = units.any((u) => u.status == DownloadStatus.paused);
    return AppPage(
      title: '下载',
      actions: [
        if (active)
          AppPageAction(
            label: '全部暂停',
            icon: Icons.pause,
            onPressed: manager.pauseAll,
          )
        else if (resumable)
          AppPageAction(
            label: '全部继续',
            icon: Icons.play_arrow,
            onPressed: () async {
              for (final item in items.value ?? const <DownloadItem>[]) {
                await manager.resumeItem(item.sourceId, item.itemId);
              }
            },
          ),
        if (units.isNotEmpty)
          AppPageAction(
            label: '清空下载',
            icon: Icons.delete_outline,
            overflow: true,
            onPressed: onClear,
          ),
      ],
      body: switch (items) {
        AsyncData(:final value) when value.isEmpty => const MaterialStatusView(
          icon: Icons.download_outlined,
          title: '还没有下载',
          description: '在详情页点「下载」，选好章节后会显示在这里。',
        ),
        AsyncData(:final value) => _list(context, value, units),
        AsyncError(:final error) => MaterialStatusView(
          icon: Icons.error_outline,
          title: '下载列表加载失败',
          description: '$error',
        ),
        _ => const _MaterialDownloadsSkeleton(),
      },
    );
  }

  Widget _list(
    BuildContext context,
    List<DownloadItem> items,
    List<DownloadUnit> units,
  ) {
    final byItem = <(String, String), List<DownloadUnit>>{};
    for (final unit in units) {
      (byItem[(unit.sourceId, unit.itemId)] ??= []).add(unit);
    }
    final active = <Widget>[];
    final done = <Widget>[];
    final other = <Widget>[];
    for (final item in items) {
      final mine = byItem[(item.sourceId, item.itemId)] ?? const [];
      final row = _MaterialDownloadRow(
        key: ValueKey('download-${item.sourceId}-${item.itemId}'),
        item: item,
        units: mine,
      );
      if (mine.any(_isActive)) {
        active.add(row);
      } else if (mine.isNotEmpty &&
          mine.every((u) => u.status == DownloadStatus.done)) {
        done.add(row);
      } else {
        other.add(row);
      }
    }
    final insets = materialPageInsets(context);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: insets,
          sliver: const SliverToBoxAdapter(child: _MaterialStorageCard()),
        ),
        for (final (title, rows) in [
          ('正在下载', active),
          ('已下载', done),
          ('未完成', other),
        ])
          if (rows.isNotEmpty)
            SliverPadding(
              padding: insets,
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(child: AppGroupTitle(title)),
                  SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (_, i) => AppGroupItem(
                      index: i,
                      count: rows.length,
                      child: rows[i],
                    ),
                  ),
                ],
              ),
            ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

bool _isActive(DownloadUnit u) =>
    u.status == DownloadStatus.queued || u.status == DownloadStatus.running;

/// 存储卡：已占用、剩余与占比。
class _MaterialStorageCard extends ConsumerWidget {
  const _MaterialStorageCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    listenDownloadUsage(ref);
    final total = ref.watch(downloadTotalBytesProvider);
    final count = ref.watch(downloadItemsProvider).value?.length;
    final free = ref.watch(downloadFreeBytesProvider).value;
    final used = total.value;
    final usage = switch (total) {
      AsyncData(:final value) => '已占用 ${formatBytes(value)}',
      AsyncError() => '无法统计占用',
      _ => '正在统计…',
    };
    final theme = Theme.of(context);
    return DecoratedBox(
      key: const ValueKey('download-storage-overview'),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 文字放大后一行放不下时，剩余空间换到下一行。
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              children: [
                Text(
                  count == null ? usage : '$usage · 共 $count 部',
                  style: theme.textTheme.bodyLarge,
                ),
                if (free != null)
                  Text(
                    '剩余 ${formatBytes(free)}',
                    style: AppTypography.of(context).supporting,
                  ),
              ],
            ),
            if (free != null && used != null) ...[
              const SizedBox(height: 10),
              AppProgressBar(
                value: used + free == 0 ? 0 : used / (used + free),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 一部作品：方形封面 56、标题、状态；正在下载时有进度条与暂停按钮，否则行尾为 ›。
class _MaterialDownloadRow extends ConsumerWidget {
  const _MaterialDownloadRow({
    super.key,
    required this.item,
    required this.units,
  });

  final DownloadItem item;
  final List<DownloadUnit> units;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.read(downloadManagerProvider);
    final active = units.any(_isActive);
    final done = units.where((u) => u.status == DownloadStatus.done).toList();
    final label = item.item.mediaType == MediaType.video
        ? '集'
        : item.item.mediaType == MediaType.novel
        ? '章'
        : '话';
    final size = formatBytes(done.fold(0, (sum, u) => sum + u.bytes));
    final partial = units
        .where((u) => u.status == DownloadStatus.running)
        .fold(
          0.0,
          (sum, u) =>
              sum +
              (u.totalFiles > 0
                  ? (u.completedFiles / u.totalFiles).clamp(0.0, 1.0)
                  : 0.0),
        );
    final state = DownloadsList._summary(units).replaceFirst(' · ', '');
    final sources = ref.watch(installedSourcesProvider()).value;
    final removed =
        sources != null && sources.every((s) => s.id != item.sourceId);
    final progress = active
        ? '$state · 已完成 ${done.length}/${units.length} $label'
        : done.length == units.length
        ? '${done.length} $label · $size'
        : '$state · 已完成 ${done.length}/${units.length} $label · $size';
    // 删除源时可保留下载（architecture §4.5）。
    final subtitle = removed ? '源已删除 · $progress' : progress;
    Widget cover() => CoverImage(
      width: 56,
      aspectRatio: 1,
      blurFill: true,
      borderRadius: BorderRadius.circular(8),
      sourceId: item.sourceId,
      url: item.item.cover,
      headers: item.item.coverHeaders,
    );
    void open() => context.push(
      DownloadRoutes.item(item.sourceId, item.itemId, inShell: true),
    );
    void showActions([Offset? position]) => runAppContextAction(
      context: context,
      title: item.item.title,
      subtitle: subtitle,
      leading: cover(),
      position: position,
      actions: [
        AppDialogAction(
          label: '打开',
          icon: Icons.open_in_new,
          onPressed: () => open,
        ),
        if (active)
          AppDialogAction(
            label: '暂停',
            icon: Icons.pause,
            onPressed: () =>
                () => manager.pauseItem(item.sourceId, item.itemId),
          ),
      ],
    );
    return AppActionRegion(
      onContextMenu: showActions,
      child: AppListTile(
        padding: active
            ? const EdgeInsets.fromLTRB(16, 12, 12, 12)
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        gap: 12,
        leading: cover(),
        title: Text(
          item.item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.of(context).supporting,
            ),
            if (active)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: AppProgressBar(
                  value: (done.length + partial) / units.length,
                ),
              ),
          ],
        ),
        trailing: active
            ? AppIconButton(
                label: '暂停',
                variant: AppIconButtonVariant.tonal,
                icon: const Icon(Icons.pause),
                onPressed: () => manager.pauseItem(item.sourceId, item.itemId),
              )
            : const Icon(Icons.chevron_right),
        onTap: open,
        onLongPress: showActions,
      ),
    );
  }
}

class _MaterialDownloadsSkeleton extends StatelessWidget {
  const _MaterialDownloadsSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    padding: materialPageInsets(context),
    children: const [
      SkeletonBox(height: 70, radius: 20, card: true),
      SizedBox(height: 42),
      SkeletonBox(height: 78, radius: 20, card: true),
      SizedBox(height: 2),
      SkeletonBox(height: 78, radius: 20, card: true),
    ],
  );
}

/// 某部作品的下载：分「未完成」「已下载」两组。章节可能很多，只构建可见的行。
class _MaterialDownloadItemPage extends StatelessWidget {
  const _MaterialDownloadItemPage({
    required this.title,
    required this.unitLabel,
    required this.units,
    required this.loading,
    required this.pausing,
    required this.actions,
    required this.row,
  });

  final String title;
  final String unitLabel;
  final List<DownloadUnit> units;
  final bool loading;
  final DownloadUnit? pausing;
  final List<AppPageAction> actions;
  final Widget Function(DownloadUnit unit) row;

  @override
  Widget build(BuildContext context) {
    final done = <DownloadUnit>[];
    final pending = <DownloadUnit>[];
    for (final unit in units) {
      (unit.status == DownloadStatus.done ? done : pending).add(unit);
    }
    final bytes = done.fold(0, (sum, unit) => sum + unit.bytes);
    final insets = materialPageInsets(context);
    return AppPage(
      title: title,
      subtitle: loading
          ? null
          : '已下载 ${done.length} $unitLabel · ${formatBytes(bytes)}',
      actions: actions,
      body: loading
          ? const SkeletonList(tile: SkeletonTile(subtitleLines: 1))
          : CustomScrollView(
              slivers: [
                if (pausing case final unit?)
                  SliverToBoxAdapter(child: _SourcePausedBanner(unit: unit)),
                for (final (index, (label, group)) in [
                  ('未完成', pending),
                  ('已下载', done),
                ].where((g) => g.$2.isNotEmpty).indexed)
                  SliverPadding(
                    padding: insets,
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: AppGroupTitle(
                            label,
                            padding: EdgeInsets.fromLTRB(
                              4,
                              index == 0 ? 4 : 14,
                              4,
                              8,
                            ),
                          ),
                        ),
                        SliverList.builder(
                          itemCount: group.length,
                          itemBuilder: (_, i) => AppGroupItem(
                            index: i,
                            count: group.length,
                            child: row(group[i]),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
    );
  }
}
