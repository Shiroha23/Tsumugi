part of 'downloads_view.dart';

// iOS 的下载页与某部作品的章节页（docs/design/ios.md §5.5、§5.6）。

/// 「我的 › 下载」：存储卡、正在下载、已下载与未完成（已暂停、有失败）。
/// 「编辑」进入多选，标签栏换成工具栏。
class CupertinoDownloadsPage extends ConsumerStatefulWidget {
  const CupertinoDownloadsPage({super.key});

  @override
  ConsumerState<CupertinoDownloadsPage> createState() =>
      _CupertinoDownloadsPageState();
}

class _CupertinoDownloadsPageState
    extends ConsumerState<CupertinoDownloadsPage> {
  /// 正在编辑时选中的作品；不在编辑时为 null。
  Set<(String, String)>? _selected;

  static (String, String) _key(DownloadItem item) =>
      (item.sourceId, item.itemId);

  void _edit(bool value) {
    setState(() => _selected = value ? {} : null);
    CupertinoTabBarVisibility.setHidden(value);
  }

  void _toggle(DownloadItem item) => setState(() {
    final key = _key(item);
    if (!_selected!.remove(key)) _selected!.add(key);
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 用快捷键换到别的标签时结束编辑，否则那边没有标签栏。
    if (!TickerMode.valuesOf(context).enabled && _selected != null) {
      _selected = null;
      _showTabBar();
    }
  }

  @override
  void dispose() {
    if (_selected != null) _showTabBar();
    super.dispose();
  }

  // 正在构建或销毁，等这一帧结束再通知标签栏。
  void _showTabBar() => WidgetsBinding.instance.addPostFrameCallback(
    (_) => CupertinoTabBarVisibility.setHidden(false),
  );

  Future<void> _delete(List<DownloadItem> items) async {
    final l10n = context.l10n;
    final ok = await showAppDialog<bool>(
      context: context,
      title: Text(l10n.deleteDownload),
      content: Text(l10n.deleteSelectedDownloadsConfirm(items.length)),
      actions: [
        AppDialogAction(label: l10n.cancel, onPressed: () => false),
        AppDialogAction(
          label: l10n.delete,
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok != true || !mounted) return;
    final manager = ref.read(downloadManagerProvider);
    _edit(false);
    for (final item in items) {
      await manager.deleteItem(item.sourceId, item.itemId);
    }
  }

  Future<void> _each(
    List<DownloadItem> items,
    Future<void> Function(String sourceId, String itemId) action,
  ) async {
    _edit(false);
    for (final item in items) {
      await action(item.sourceId, item.itemId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final items = ref.watch(downloadItemsProvider);
    final units = ref.watch(allDownloadUnitsProvider).value ?? const [];
    final manager = ref.read(downloadManagerProvider);
    final byItem = <(String, String), List<DownloadUnit>>{};
    for (final unit in units) {
      (byItem[(unit.sourceId, unit.itemId)] ??= []).add(unit);
    }
    final active = <DownloadItem>[];
    final done = <DownloadItem>[];
    final other = <DownloadItem>[];
    for (final item in items.value ?? const <DownloadItem>[]) {
      final mine = byItem[(item.sourceId, item.itemId)] ?? const [];
      (mine.any(_isActive)
              ? active
              : mine.isNotEmpty &&
                    mine.every((u) => u.status == DownloadStatus.done)
              ? done
              : other)
          .add(item);
    }
    final all = [...active, ...done, ...other];
    // 编辑期间全部删完（例如删除了源）就没有可编辑的了。
    final selected = all.isEmpty ? null : _selected;
    final chosen = [
      for (final item in all)
        if (selected?.contains(_key(item)) ?? false) item,
    ];
    bool has(DownloadItem item, bool Function(DownloadUnit) test) =>
        (byItem[_key(item)] ?? const []).any(test);
    final pausable = [
      for (final item in chosen)
        if (has(item, _isActive)) item,
    ];
    final resumable = [
      for (final item in chosen)
        if (has(
          item,
          (u) =>
              u.status == DownloadStatus.paused ||
              u.status == DownloadStatus.failed,
        ))
          item,
    ];
    final page = CupertinoGroupedPage.slivers(
      title: selected == null
          ? l10n.downloads
          : chosen.isEmpty
          ? l10n.selectItems
          : l10n.selectedItems(chosen.length),
      sidebarRoot: true,
      gap: CupertinoGroup.titledGap,
      leadingBar: selected == null
          ? null
          : AppBarItem(
              label: chosen.length == all.length
                  ? l10n.deselectAllItems
                  : l10n.selectAllItems,
              text: chosen.length == all.length
                  ? l10n.deselectAllItems
                  : l10n.selectAllItems,
              onPressed: () => setState(
                () => _selected = chosen.length == all.length
                    ? {}
                    : {for (final item in all) _key(item)},
              ),
            ),
      actions: [
        if (selected != null)
          AppPageAction.bar(
            AppBarItem(
              label: l10n.done,
              icon: Icons.check_rounded,
              prominent: true,
              onPressed: () => _edit(false),
            ),
          )
        else if (all.isNotEmpty)
          AppPageAction.bar(
            AppBarItem(
              label: l10n.edit,
              text: l10n.edit,
              onPressed: () => _edit(true),
            ),
          ),
      ],
      toolbar: selected == null
          ? null
          : CupertinoToolbar(
              leading: [
                AppBarItem(
                  label: l10n.resume,
                  icon: Icons.play_arrow_rounded,
                  onPressed: resumable.isEmpty
                      ? null
                      : () => _each(resumable, manager.resumeItem),
                ),
                AppBarItem(
                  label: l10n.pause,
                  icon: Icons.pause_rounded,
                  onPressed: pausable.isEmpty
                      ? null
                      : () => _each(pausable, manager.pauseItem),
                ),
              ],
              trailing: [
                AppBarItem(
                  label: l10n.delete,
                  icon: Icons.delete_outline_rounded,
                  onPressed: chosen.isEmpty ? null : () => _delete(chosen),
                ),
              ],
            ),
      status: switch (items) {
        AsyncData(:final value) when value.isEmpty => CupertinoStatusView(
          icon: Icons.download_rounded,
          title: context.l10n.noDownloads,
          description: context.l10n.noDownloadsHint,
        ),
        AsyncError(:final error) => CupertinoStatusView(
          icon: Icons.error_outline_rounded,
          title: context.l10n.downloadsLoadFailed,
          description: errorText(error, context.l10n),
        ),
        _ => null,
      },
      slivers: [
        SliverToBoxAdapter(child: _CupertinoStorageCard(byItem)),
        if (!items.hasValue)
          const SliverToBoxAdapter(child: CupertinoSkeletonGroup())
        else
          for (final (title, group) in [
            (context.l10n.downloadingNow, active),
            (context.l10n.downloaded, done),
            (context.l10n.unfinished, other),
          ])
            if (group.isNotEmpty)
              CupertinoSliverGroup(
                title: title,
                // iOS 只允许在后台继续约 30 秒（architecture §4.5.1「后台下载」）。
                footer: group == active && DownloadsList._iosHint
                    ? context.l10n.downloadsBackgroundHint
                    : null,
                itemCount: group.length,
                itemBuilder: (_, i) => _CupertinoDownloadRow(
                  key: ValueKey(
                    'download-${group[i].sourceId}-${group[i].itemId}',
                  ),
                  item: group[i],
                  units:
                      byItem[(group[i].sourceId, group[i].itemId)] ?? const [],
                  selected: selected?.contains(_key(group[i])),
                  onToggle: () => _toggle(group[i]),
                ),
              ),
      ],
    );
    // 返回先结束编辑。
    return PopScope(
      canPop: selected == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _selected != null) _edit(false);
      },
      child: page,
    );
  }
}

/// 编辑时行首的圆圈，从左侧滑入。
class _CupertinoSelectionMark extends StatelessWidget {
  const _CupertinoSelectionMark(this.selected);

  /// 不在编辑时为 null。
  final bool? selected;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : CupertinoMotion.settle,
    curve: CupertinoMotion.curve,
    width: selected == null ? 0 : 36,
    height: 24,
    clipBehavior: Clip.hardEdge,
    decoration: const BoxDecoration(),
    child: OverflowBox(
      alignment: Alignment.centerRight,
      minWidth: 36,
      maxWidth: 36,
      child: Align(
        alignment: Alignment.centerLeft,
        child: AppIcon(
          selected ?? false
              ? Icons.check_circle_rounded
              : Icons.radio_button_unchecked_rounded,
          size: 24,
          color: selected ?? false
              ? AppColors.of(context).accent
              : CupertinoColors.tertiaryLabel.resolveFrom(context),
        ),
      ),
    ),
  );
}

/// 存储卡：总占用、按类型分段的用量条与剩余空间。条的满量程为已占用加剩余。
class _CupertinoStorageCard extends ConsumerWidget {
  const _CupertinoStorageCard(this.units);

  final Map<(String, String), List<DownloadUnit>> units;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    listenDownloadUsage(ref);
    final total = ref.watch(downloadTotalBytesProvider);
    final free = ref.watch(downloadFreeBytesProvider).value;
    final used = total.value;
    final bytes = <MediaType, int>{};
    for (final item in ref.watch(downloadItemsProvider).value ?? const []) {
      final size = (units[(item.sourceId, item.itemId)] ?? const [])
          .where((u) => u.status == DownloadStatus.done)
          .fold(0, (sum, u) => sum + u.bytes);
      if (size > 0) {
        bytes.update(
          item.item.mediaType,
          (v) => v + size,
          ifAbsent: () => size,
        );
      }
    }
    final parts = [
      for (final type in MediaType.values)
        if (bytes[type] case final size?) (type, size),
    ];
    Color color(MediaType type) => switch (type) {
      MediaType.comic => AppleColors.blue,
      MediaType.novel => AppleColors.orange,
      _ => AppleColors.indigo,
    }.resolveFrom(context);
    final type = AppTypography.of(context);
    final body = type.body.copyWith(
      fontSize: 17,
      letterSpacing: appleTracking(context, 17),
      height: 22 / 17,
    );
    final device = MediaQuery.sizeOf(context).shortestSide < 600
        ? 'iPhone'
        : 'iPad';
    final note = [
      for (final (type, size) in parts)
        '${type.label(context.l10n)} ${formatBytes(size)}',
      if (free != null) context.l10n.deviceFree(device, formatBytes(free)),
    ].join(' · ');
    // 按 KB 分配宽度，避免超出 flex 的整数范围。
    int flex(int bytes) => (bytes / 1024).ceil();
    return DecoratedBox(
      key: const ValueKey('download-storage-overview'),
      decoration: ShapeDecoration(
        color: AppColors.of(context).card,
        shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(CupertinoGroup.radius),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: CupertinoGroup.inset,
          vertical: 14,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 16,
              children: [
                Text(context.l10n.usedSpace, style: body),
                Text(
                  switch (total) {
                    AsyncData(:final value) => formatBytes(value),
                    AsyncError() => context.l10n.usageUnavailable,
                    _ => context.l10n.usageCalculating,
                  },
                  style: body.copyWith(
                    color: AppColors.of(context).textSecondary,
                  ),
                ),
              ],
            ),
            if (free != null && used != null)
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: ColoredBox(
                    color: AppColors.of(context).selected,
                    child: SizedBox(
                      height: 6,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (type, size) in parts)
                            Expanded(
                              flex: flex(size),
                              child: ColoredBox(color: color(type)),
                            ),
                          // 半途的下载也占空间，没有归到某个类型的部分不着色。
                          Spacer(
                            flex: math.max(
                              1,
                              flex(
                                used +
                                    free -
                                    parts.fold(0, (sum, p) => sum + p.$2),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (note.isNotEmpty) Text(note, style: type.supporting),
          ],
        ),
      ),
    );
  }
}

/// 行里的状态文字，下载中时下面有进度条；失败为系统红。
class _CupertinoDownloadState extends StatelessWidget {
  const _CupertinoDownloadState({
    required this.text,
    this.error = false,
    this.progress,
  });

  final String text;
  final bool error;
  final double? progress;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: error
            ? TextStyle(color: AppleColors.red.resolveFrom(context))
            : null,
      ),
      if (progress case final progress?)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: AppProgressBar(value: progress),
        ),
    ],
  );
}

/// 一部作品：封面 40、标题、状态；正在下载时有进度条与停止按钮，否则行尾为 ›。
class _CupertinoDownloadRow extends ConsumerWidget {
  const _CupertinoDownloadRow({
    super.key,
    required this.item,
    required this.units,
    required this.selected,
    required this.onToggle,
  });

  final DownloadItem item;
  final List<DownloadUnit> units;

  /// 正在编辑时是否选中，不在编辑时为 null。
  final bool? selected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.read(downloadManagerProvider);
    final active = units.any(_isActive);
    final running = units
        .where((u) => u.status == DownloadStatus.running)
        .toList();
    final done = units.where((u) => u.status == DownloadStatus.done).toList();
    final kind = unitKind(item.item.mediaType);
    final size = formatBytes(done.fold(0, (sum, u) => sum + u.bytes));
    final partial = running.fold(
      0.0,
      (sum, u) =>
          sum +
          (u.totalFiles > 0
              ? (u.completedFiles / u.totalFiles).clamp(0.0, 1.0)
              : 0.0),
    );
    final state = DownloadsList._summary(
      units,
      context.l10n,
    ).replaceFirst(' · ', '');
    final sources = ref.watch(installedSourcesProvider()).value;
    final removed =
        sources != null && sources.every((s) => s.id != item.sourceId);
    final progress = running.isNotEmpty
        ? context.l10n.unitProgress(kind, done.length + 1, units.length)
        : done.length == units.length
        ? '${context.l10n.unitCount(kind, done.length)} · $size'
        : '$state · ${context.l10n.unitsCompleted(kind, done.length, units.length)}';
    void open() =>
        context.push(DownloadRoutes.item(item.sourceId, item.itemId));
    void pause() => manager.pauseItem(item.sourceId, item.itemId);
    Future<bool> confirm() =>
        DownloadItemPage._askDelete(context, item.item.title);
    void delete() => manager.deleteItem(item.sourceId, item.itemId);
    void showActions([Offset? position]) => runAppContextAction(
      context: context,
      title: item.item.title,
      position: position,
      actions: [
        AppDialogAction(
          label: context.l10n.open,
          icon: Icons.open_in_new,
          onPressed: () => open,
        ),
        if (active)
          AppDialogAction(
            label: context.l10n.pause,
            icon: Icons.pause,
            onPressed: () => pause,
          ),
        AppDialogAction(
          label: context.l10n.delete,
          icon: Icons.delete_outline,
          isDestructive: true,
          onPressed: () => () async {
            if (await confirm()) delete();
          },
        ),
      ],
    );
    final editing = selected != null;
    final row = CupertinoGroupRow(
      minHeight: 72,
      trailingInset: !active
          ? null
          : editing
          ? CupertinoGroup.inset - 8
          : CupertinoGroupRow.iconInset,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CupertinoSelectionMark(selected),
          CoverImage(
            width: 56,
            aspectRatio: 1,
            borderRadius: BorderRadius.circular(6),
            sourceId: item.sourceId,
            url: item.item.cover,
            headers: item.item.coverHeaders,
          ),
        ],
      ),
      title: Text(
        item.item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: _CupertinoDownloadState(
        // 删除源时可保留下载（architecture §4.5）。
        text: removed ? context.l10n.sourceDeletedProgress(progress) : progress,
        progress: active ? (done.length + partial) / units.length : null,
      ),
      trailing: !active
          ? null
          // 有没有行尾的控件会改变行的外层结构，圆圈的滑入动画接不上，所以留个空的。
          : editing
          ? const SizedBox.shrink()
          : CupertinoGlyphButton.stop(
              label: context.l10n.pause,
              onPressed: pause,
            ),
      disclosure: !active && !editing,
      onTap: editing ? onToggle : open,
      onLongPress: editing ? null : showActions,
    );
    // 编辑时不能左滑，也没有长按菜单。
    return Semantics(
      selected: selected,
      child: CupertinoSwipeAction(
        key: ValueKey('swipe-${item.sourceId}-${item.itemId}'),
        enabled: !editing,
        confirm: confirm,
        onAction: delete,
        child: AppActionRegion(
          // 传 null 会换掉外层结构，圆圈的滑入动画接不上。
          onContextMenu: ([position]) {
            if (!editing) showActions(position);
          },
          child: row,
        ),
      ),
    );
  }
}

/// 某部作品的下载：分「未完成」「已下载」两组。章节可能很多，只构建可见的行。
class _CupertinoDownloadItemPage extends StatelessWidget {
  const _CupertinoDownloadItemPage({
    required this.title,
    required this.units,
    required this.loading,
    required this.pausing,
    required this.actions,
    required this.row,
  });

  final String title;
  final List<DownloadUnit> units;
  final bool loading;
  final DownloadUnit? pausing;
  final List<AppPageAction> actions;
  final Widget Function(DownloadUnit unit) row;

  @override
  Widget build(BuildContext context) {
    final groups = [
      (
        context.l10n.unfinished,
        [
          for (final u in units)
            if (u.status != DownloadStatus.done) u,
        ],
      ),
      (
        context.l10n.downloaded,
        [
          for (final u in units)
            if (u.status == DownloadStatus.done) u,
        ],
      ),
    ].where((g) => g.$2.isNotEmpty).toList();
    return CupertinoGroupedPage.slivers(
      title: title,
      top: pausing == null ? CupertinoGroup.titledGap : CupertinoGroup.gap,
      gap: CupertinoGroup.titledGap,
      actions: actions,
      slivers: [
        if (pausing case final unit?)
          SliverToBoxAdapter(child: _SourcePausedBanner(unit: unit)),
        if (loading)
          const SliverToBoxAdapter(child: CupertinoSkeletonGroup(leading: null))
        else
          for (final (index, (label, units)) in groups.indexed)
            CupertinoSliverGroup(
              title: label,
              footer: index == groups.length - 1
                  ? context.l10n.downloadsSwipeHint
                  : null,
              itemCount: units.length,
              itemBuilder: (_, i) => KeyedSubtree(
                key: ValueKey(units[i].unitId),
                child: row(units[i]),
              ),
            ),
      ],
    );
  }
}
