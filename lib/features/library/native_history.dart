part of 'history_page.dart';

/// 历史导航栏右侧的「清除」。
List<List<NativeBarItem>> nativeHistoryBar(
  BuildContext context,
  WidgetRef ref,
) => [
  if (ref.watch(recentHistoryProvider()).value?.isNotEmpty ?? false)
    [
      NativeBarItem(
        label: context.l10n.historyClearAllLong,
        text: context.l10n.clear,
        onPressed: () => HistoryPage._confirmClear(context, ref).ignore(),
      ),
    ],
];

/// iPhone 的历史（docs/design/ios.md §13）：按日分组的系统列表，左滑删除，长按出菜单。
BloomNativeNode nativeHistory(BuildContext context, WidgetRef ref) {
  final l10n = context.l10n;
  final history = ref.watch(recentHistoryProvider());
  final items = history.value;
  if (items == null) {
    return history.hasError
        ? BloomNativeContentUnavailable(
            title: l10n.historyLoadFailed,
            description: errorText(history.error!, l10n),
            systemImage: 'exclamationmark.circle',
          )
        : BloomNativeProgress();
  }
  if (items.isEmpty) {
    return BloomNativeContentUnavailable(
      title: l10n.historyEmpty,
      description: l10n.historyEmptyHint,
      systemImage: 'clock',
    );
  }
  final sources = ref.watch(installedSourcesProvider()).value ?? [];
  return BloomNativeList(
    children: [
      for (final (label, group) in _groupByDay(items, l10n, alwaysYear: false))
        BloomNativeSection(
          key: label,
          title: label,
          children: [
            for (final p in group)
              _nativeHistoryRow(
                context,
                ref,
                p,
                findInstalledSource(sources, p.sourceId)?.name,
              ),
          ],
        ),
    ],
  );
}

BloomNativeNode _nativeHistoryRow(
  BuildContext context,
  WidgetRef ref,
  ItemProgress p,
  String? source,
) {
  final l10n = context.l10n;
  void open() => openFromLibrary(context, ref, p.item, progress: p);
  void select(String id) => switch (id) {
    'delete' =>
      ref
          .read(historyRepositoryProvider)
          .removeHistory(p.sourceId, p.itemId)
          .ignore(),
    'details' => openFromLibrary(context, ref, p.item),
    _ => open(),
  };
  final delete = BloomNativeContextAction(
    id: 'delete',
    title: l10n.deleteEntry,
    systemImage: 'trash',
    destructive: true,
  );
  return BloomNativeSwipeActions(
    key: '${p.sourceId}/${p.itemId}',
    actions: [delete],
    onSelected: select,
    child: BloomNativeContextMenu(
      actions: [
        BloomNativeContextAction(
          id: 'resume',
          title: l10n.resume,
          systemImage: 'play.fill',
        ),
        if (p.item.mediaType != MediaType.video)
          BloomNativeContextAction(
            id: 'details',
            title: l10n.viewDetails,
            systemImage: 'info.circle',
          ),
        delete,
      ],
      onSelected: select,
      child: nativeActionRow(
        title: p.item.title,
        label: nativeItemLabel(
          context,
          ref,
          sourceId: p.sourceId,
          cover: p.item.cover,
          headers: p.item.coverHeaders,
          title: p.item.title,
          subtitle: [?source, fluentHistoryProgressLabel(p, l10n)].join(' · '),
          subtitleLines: 1,
          listRow: true,
          value: _clock(p.updatedAt),
        ),
        onTap: open,
      ),
    ),
  );
}
