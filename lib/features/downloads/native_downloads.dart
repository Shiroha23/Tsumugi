part of 'downloads_view.dart';

// iPhone 的下载页与某部作品的章节页（docs/design/ios.md §13）。

/// 「我的 › 下载」。左滑删除，长按出菜单，「编辑」后可多选。
class NativeDownloads extends NativePage {
  NativeDownloads({required this.onOpen});

  /// 打开某部作品的章节页。
  final void Function(DownloadItem item) onOpen;

  /// 正在编辑时选中的作品；不在编辑时为 null。
  Set<(String, String)>? _selected;

  static (String, String) _key(DownloadItem item) =>
      (item.sourceId, item.itemId);

  void _toggle(DownloadItem item) => update(() {
    final key = _key(item);
    if (!_selected!.remove(key)) _selected!.add(key);
  });

  Future<void> _each(
    List<DownloadItem> items,
    Future<void> Function(String sourceId, String itemId) action,
  ) async {
    update(() => _selected = null);
    for (final item in items) {
      await action(item.sourceId, item.itemId);
    }
  }

  Future<void> _deleteAll(
    BuildContext context,
    WidgetRef ref,
    List<DownloadItem> items,
  ) async {
    final l10n = context.l10n;
    final manager = ref.read(downloadManagerProvider);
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
    if (ok == true) await _each(items, manager.deleteItem);
  }

  @override
  BloomNativeNode build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final items = ref.watch(downloadItemsProvider);
    final value = items.value;
    if (value == null) {
      return items.hasError
          ? BloomNativeContentUnavailable(
              title: l10n.downloadsLoadFailed,
              description: errorText(items.error!, l10n),
              systemImage: 'exclamationmark.circle',
            )
          : BloomNativeProgress();
    }
    if (value.isEmpty) {
      return BloomNativeContentUnavailable(
        title: l10n.noDownloads,
        description: l10n.noDownloadsHint,
        systemImage: 'arrow.down.circle',
      );
    }
    final byItem = <(String, String), List<DownloadUnit>>{};
    for (final unit
        in ref.watch(allDownloadUnitsProvider).value ??
            const <DownloadUnit>[]) {
      (byItem[(unit.sourceId, unit.itemId)] ??= []).add(unit);
    }
    final (active, done, other) = (
      <DownloadItem>[],
      <DownloadItem>[],
      <DownloadItem>[],
    );
    for (final item in value) {
      final mine = byItem[_key(item)] ?? const [];
      (mine.any(_isActive)
              ? active
              : mine.isNotEmpty &&
                    mine.every((u) => u.status == DownloadStatus.done)
              ? done
              : other)
          .add(item);
    }
    return BloomNativeList(
      children: [
        _storage(context, ref, value, byItem),
        _editing(context, ref, value, byItem),
        for (final (title, group) in [
          (l10n.downloadingNow, active),
          (l10n.downloaded, done),
          (l10n.unfinished, other),
        ])
          if (group.isNotEmpty)
            BloomNativeSection(
              key: title,
              title: title,
              // iOS 只允许在后台继续约 30 秒（architecture §4.5.1「后台下载」）。
              footer: group == active ? l10n.downloadsBackgroundHint : null,
              children: [
                for (final item in group)
                  _row(context, ref, item, byItem[_key(item)] ?? const []),
              ],
            ),
      ],
    );
  }

  BloomNativeNode _storage(
    BuildContext context,
    WidgetRef ref,
    List<DownloadItem> items,
    Map<(String, String), List<DownloadUnit>> units,
  ) {
    final l10n = context.l10n;
    final total = ref.watch(downloadTotalBytesProvider);
    final free = ref.watch(downloadFreeBytesProvider).value;
    final used = total.value;
    final bytes = <MediaType, int>{};
    for (final item in items) {
      final size = (units[_key(item)] ?? const [])
          .where((u) => u.status == DownloadStatus.done)
          .fold(0, (sum, u) => sum + u.bytes);
      if (size > 0) {
        bytes[item.item.mediaType] = (bytes[item.item.mediaType] ?? 0) + size;
      }
    }
    final note = [
      for (final type in MediaType.values)
        if (bytes[type] case final size?)
          '${type.label(l10n)} ${formatBytes(size)}',
      if (free != null) l10n.deviceFree('iPhone', formatBytes(free)),
    ].join(' · ');
    return BloomNativeSection(
      key: 'storage',
      children: [
        BloomNativeColumn(
          spacing: 8,
          children: [
            nativeRowLabel(
              context,
              title: l10n.usedSpace,
              value: switch (total) {
                AsyncData(:final value) => formatBytes(value),
                AsyncError() => l10n.usageUnavailable,
                _ => l10n.usageCalculating,
              },
            ),
            if (free != null && used != null && used + free > 0)
              BloomNativeProgress(value: used / (used + free)),
            if (note.isNotEmpty)
              BloomNativeText(
                note,
                style: BloomNativeTextStyle.footnote,
                secondary: true,
              ),
          ],
        ),
      ],
    );
  }

  /// 「编辑」；编辑中为对所选作品的操作。
  BloomNativeNode _editing(
    BuildContext context,
    WidgetRef ref,
    List<DownloadItem> all,
    Map<(String, String), List<DownloadUnit>> units,
  ) {
    final l10n = context.l10n;
    final manager = ref.read(downloadManagerProvider);
    BloomNativeNode button(
      String label,
      String icon,
      VoidCallback? onPressed, {
      bool destructive = false,
    }) => BloomNativeButton(
      key: icon,
      label: label,
      icon: icon,
      style: BloomNativeButtonStyle.automatic,
      role: destructive
          ? BloomNativeButtonRole.destructive
          : BloomNativeButtonRole.normal,
      onPressed: onPressed,
    );
    final selected = _selected;
    if (selected == null) {
      return BloomNativeSection(
        key: 'edit',
        children: [
          button(l10n.edit, 'checklist', () => update(() => _selected = {})),
        ],
      );
    }
    final chosen = [
      for (final item in all)
        if (selected.contains(_key(item))) item,
    ];
    List<DownloadItem> where(bool Function(DownloadUnit) test) => [
      for (final item in chosen)
        if ((units[_key(item)] ?? const []).any(test)) item,
    ];
    final pausable = where(_isActive);
    final resumable = where(
      (u) =>
          u.status == DownloadStatus.paused ||
          u.status == DownloadStatus.failed,
    );
    final everything = chosen.length == all.length;
    return BloomNativeSection(
      key: 'edit',
      title: chosen.isEmpty
          ? l10n.selectItems
          : l10n.selectedItems(chosen.length),
      children: [
        button(l10n.done, 'checkmark', () => update(() => _selected = null)),
        button(
          everything ? l10n.deselectAllItems : l10n.selectAllItems,
          'checklist',
          () => update(
            () => _selected = everything ? {} : {for (final i in all) _key(i)},
          ),
        ),
        button(
          l10n.resume,
          'play.fill',
          resumable.isEmpty
              ? null
              : () => _each(resumable, manager.resumeItem).ignore(),
        ),
        button(
          l10n.pause,
          'pause.fill',
          pausable.isEmpty
              ? null
              : () => _each(pausable, manager.pauseItem).ignore(),
        ),
        button(
          l10n.delete,
          'trash',
          chosen.isEmpty
              ? null
              : () => _deleteAll(context, ref, chosen).ignore(),
          destructive: true,
        ),
      ],
    );
  }

  BloomNativeNode _row(
    BuildContext context,
    WidgetRef ref,
    DownloadItem item,
    List<DownloadUnit> units,
  ) {
    final l10n = context.l10n;
    final manager = ref.read(downloadManagerProvider);
    final active = units.any(_isActive);
    final running = units.where((u) => u.status == DownloadStatus.running);
    final done = units.where((u) => u.status == DownloadStatus.done);
    final kind = unitKind(item.item.mediaType);
    final partial = running.fold(
      0.0,
      (sum, u) =>
          sum +
          (u.totalFiles > 0
              ? (u.completedFiles / u.totalFiles).clamp(0.0, 1.0)
              : 0.0),
    );
    final state = DownloadsList._summary(units, l10n).replaceFirst(' · ', '');
    final progress = running.isNotEmpty
        ? l10n.unitProgress(kind, done.length + 1, units.length)
        : done.length == units.length
        ? '${l10n.unitCount(kind, done.length)} · '
              '${formatBytes(done.fold(0, (sum, u) => sum + u.bytes))}'
        : '$state · ${l10n.unitsCompleted(kind, done.length, units.length)}';
    final sources = ref.watch(installedSourcesProvider()).value;
    final removed =
        sources != null && sources.every((s) => s.id != item.sourceId);
    final selected = _selected?.contains(_key(item));
    final id = '${item.sourceId}/${item.itemId}';
    final row = nativeActionRow(
      title: item.item.title,
      label: nativeItemLabel(
        context,
        ref,
        sourceId: item.sourceId,
        cover: item.item.cover,
        headers: item.item.coverHeaders,
        title: item.item.title,
        // 删除源时可保留下载（architecture §4.5）。
        subtitle: removed ? l10n.sourceDeletedProgress(progress) : progress,
        progress: active ? (done.length + partial) / units.length : null,
        chevron: selected == null,
        selected: selected,
      ),
      onTap: () => selected == null ? onOpen(item) : _toggle(item),
    );
    Future<void> delete() async {
      if (await DownloadItemPage._askDelete(context, item.item.title)) {
        await manager.deleteItem(item.sourceId, item.itemId);
      }
    }

    return _nativeRowActions(
      key: id,
      // 编辑时不能左滑，也没有长按菜单。
      enabled: selected == null,
      actions: [
        if (active)
          (
            l10n.pause,
            'pause.fill',
            () => manager.pauseItem(item.sourceId, item.itemId),
          )
        else if (done.length < units.length)
          (
            l10n.resume,
            'play.fill',
            () => manager.resumeItem(item.sourceId, item.itemId),
          ),
      ],
      deleteLabel: l10n.delete,
      onDelete: delete,
      child: row,
    );
  }
}

/// 同一组操作既能左滑也能长按。删除要确认，不允许一划到底。
BloomNativeNode _nativeRowActions({
  required String key,
  required bool enabled,
  required List<(String, String, Future<void> Function())> actions,
  required String deleteLabel,
  required Future<void> Function() onDelete,
  required BloomNativeNode child,
}) {
  if (!enabled) return BloomNativeColumn(key: key, children: [child]);
  final delete = BloomNativeContextAction(
    id: 'delete',
    title: deleteLabel,
    systemImage: 'trash',
    destructive: true,
  );
  final others = [
    for (final (i, (title, icon, _)) in actions.indexed)
      BloomNativeContextAction(id: '$i', title: title, systemImage: icon),
  ];
  void select(String id) =>
      (id == 'delete' ? onDelete() : actions[int.parse(id)].$3()).ignore();
  return BloomNativeSwipeActions(
    key: key,
    allowsFullSwipe: false,
    actions: [delete, ...others],
    onSelected: select,
    child: BloomNativeContextMenu(
      actions: [...others, delete],
      onSelected: select,
      child: child,
    ),
  );
}

/// 某部作品的下载：全部操作、「未完成」与「已下载」。
BloomNativeNode nativeDownloadItem(
  BuildContext context,
  WidgetRef ref,
  DownloadItem item, {
  required VoidCallback onDeleted,
}) {
  final l10n = context.l10n;
  final (sourceId, itemId) = (item.sourceId, item.itemId);
  final state = ref.watch(downloadUnitsProvider(sourceId, itemId));
  final units = state.value;
  if (units == null) return BloomNativeProgress();
  final manager = ref.read(downloadManagerProvider);
  // 按源判断：同源其他条目的验证错误同样让本条目停在排队中。
  final pausing = (ref.watch(allDownloadUnitsProvider).value ?? units)
      .where((u) => u.sourceId == sourceId && u.pausesSource)
      .firstOrNull;
  final resumable = units.any(
    (u) =>
        u.status == DownloadStatus.paused || u.status == DownloadStatus.failed,
  );
  final showGroup = {for (final u in units) u.groupName}.length > 1;
  Future<void> deleteAll() async {
    if (!await DownloadItemPage._askDelete(context, item.item.title)) return;
    onDeleted();
    await manager.deleteItem(sourceId, itemId);
  }

  BloomNativeNode button(
    String label,
    String icon,
    VoidCallback onPressed, {
    bool destructive = false,
  }) => BloomNativeButton(
    key: icon,
    label: label,
    icon: icon,
    style: BloomNativeButtonStyle.automatic,
    role: destructive
        ? BloomNativeButtonRole.destructive
        : BloomNativeButtonRole.normal,
    onPressed: onPressed,
  );

  return BloomNativeList(
    children: [
      if (pausing != null)
        BloomNativeSection(
          key: 'paused',
          children: [_nativeSourcePaused(context, ref, pausing)],
        ),
      BloomNativeSection(
        key: 'all',
        children: [
          if (units.any(_isActive))
            button(
              l10n.pauseAll,
              'pause.fill',
              () => manager.pauseItem(sourceId, itemId).ignore(),
            ),
          if (resumable)
            button(
              l10n.resumeAll,
              'play.fill',
              () => manager.resumeItem(sourceId, itemId).ignore(),
            ),
          button(
            l10n.deleteAllDownloads,
            'trash',
            () => deleteAll().ignore(),
            destructive: true,
          ),
        ],
      ),
      for (final (title, done) in [
        (l10n.unfinished, false),
        (l10n.downloaded, true),
      ])
        if (units.any((u) => (u.status == DownloadStatus.done) == done))
          BloomNativeSection(
            key: title,
            title: title,
            children: [
              for (final u in units)
                if ((u.status == DownloadStatus.done) == done)
                  _nativeUnit(context, ref, item, u, showGroup),
            ],
          ),
    ],
  );
}

BloomNativeNode _nativeSourcePaused(
  BuildContext context,
  WidgetRef ref,
  DownloadUnit unit,
) {
  final l10n = context.l10n;
  void resume() =>
      ref.read(downloadManagerProvider).resumeSource(unit.sourceId).ignore();
  final code = SourceErrorCode.fromWire(unit.errorCode ?? '');
  return BloomNativeColumn(
    spacing: 8,
    children: [
      BloomNativeText(
        code == null
            ? l10n.sourceUnavailablePaused
            : l10n.sourceVerificationPaused,
      ),
      if (code == null)
        BloomNativeText(
          l10n.sourceUnavailablePausedHint,
          style: BloomNativeTextStyle.footnote,
          secondary: true,
        ),
      BloomNativeButton(
        label: code == null ? l10n.resume : l10n.goVerify,
        style: BloomNativeButtonStyle.bordered,
        onPressed: code == null
            ? resume
            : () => verifyNativeSource(
                context,
                ref,
                sourceId: unit.sourceId,
                onDone: resume,
              ).ignore(),
      ),
    ],
  );
}

BloomNativeNode _nativeUnit(
  BuildContext context,
  WidgetRef ref,
  DownloadItem item,
  DownloadUnit u,
  bool showGroup,
) {
  final l10n = context.l10n;
  final manager = ref.read(downloadManagerProvider);
  final done = u.status == DownloadStatus.done;
  final failed = u.status == DownloadStatus.failed;
  final status = switch (u.status) {
    DownloadStatus.done => '${l10n.downloaded} · ${formatBytes(u.bytes)}',
    DownloadStatus.running => [
      l10n.downloading,
      if (u.totalFiles > 1) l10n.suffixPages(u.completedFiles, u.totalFiles),
      if (u.bytes > 0) ' · ${formatBytes(u.bytes)}',
    ].join(),
    DownloadStatus.queued => l10n.queued,
    DownloadStatus.paused => u.pausesSource ? l10n.pausedAction : l10n.paused,
    DownloadStatus.failed => l10n.failedReason(
      _UnitTile._errorText(u.errorCode, l10n),
    ),
  };
  final label = BloomNativeRow(
    children: [
      BloomNativeColumn(
        spacing: 3,
        children: [
          BloomNativeText(u.title, maxLines: 1),
          BloomNativeText(
            showGroup ? '${groupText(l10n, u.groupName)} · $status' : status,
            style: BloomNativeTextStyle.footnote,
            secondary: !failed,
            color: failed ? AppleColors.red.resolveFrom(context) : null,
            maxLines: 2,
          ),
          if (u.status == DownloadStatus.running && u.totalFiles > 1)
            BloomNativeProgress(
              value: (u.completedFiles / u.totalFiles).clamp(0.0, 1.0),
            ),
        ],
      ),
      BloomNativeSpacer(),
      if (done)
        BloomNativeSymbol(
          'chevron.forward',
          size: 14,
          color: CupertinoColors.tertiaryLabel.resolveFrom(context),
        ),
    ],
  );
  void open() => context.push(switch (item.item.mediaType) {
    MediaType.novel => NovelRoutes.reader(u.sourceId, u.itemId, u.unitId),
    MediaType.video => VideoRoutes.episode(u.sourceId, u.itemId, u.unitId),
    _ => comicReaderLocation(u.sourceId, u.itemId, u.unitId),
  });
  return _nativeRowActions(
    key: u.unitId,
    enabled: true,
    actions: [
      if (_isActive(u))
        (l10n.pause, 'pause.fill', () => manager.pause(u))
      else if (!done)
        (
          failed ? l10n.retry : l10n.resume,
          failed ? 'arrow.clockwise' : 'play.fill',
          () => manager.resume(u),
        ),
    ],
    deleteLabel: l10n.delete,
    onDelete: () async {
      if (await DownloadItemPage._askDelete(context, u.title, unit: u)) {
        await manager.deleteUnit(u);
      }
    },
    child: done
        ? nativeActionRow(title: u.title, label: label, onTap: open)
        : label,
  );
}
