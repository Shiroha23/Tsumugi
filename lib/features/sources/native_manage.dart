part of 'sources_page.dart';

// iPhone 的源管理与排序（docs/design/ios.md §13）。

/// 「管理源」：规则仓库、导入、各类型的源。左滑删除，长按出菜单。
class NativeManageSources extends NativePage {
  NativeManageSources({required this.onRepositories, required this.onSort});

  final VoidCallback onRepositories;
  final VoidCallback onSort;

  /// 规则仓库、排序、导入。
  @override
  List<List<NativeBarItem>> bar(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final updates = ref
        .watch(sourceRepositoryStatusProvider)
        .values
        .whereType<SourceUpdateAvailable>()
        .length;
    final count = ref.watch(installedSourcesProvider()).value?.length ?? 0;
    return [
      [
        NativeBarItem(
          label: updates > 0
              ? l10n.repositoriesUpdates(updates)
              : l10n.ruleRepositories,
          symbol: sfSymbolName(Icons.inventory_2_outlined) ?? 'shippingbox',
          badge: updates,
          onPressed: onRepositories,
        ),
        if (count > 1)
          NativeBarItem(
            label: l10n.sort,
            symbol: 'arrow.up.arrow.down',
            onPressed: onSort,
          ),
        NativeBarItem(
          label: l10n.importSource,
          symbol: 'plus',
          menu: nativeImportItems(context),
        ),
      ],
    ];
  }

  /// 确认后删除源；有下载时选择是否一起删除。
  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    InstalledSource source,
  ) async {
    final l10n = context.l10n;
    final downloads = ref.read(downloadManagerProvider);
    final registry = ref.read(sourceRegistryProvider);
    // 先取会话管理器：删除时立即清理该源的 Cookie 文件。
    final sessions = ref.read(sourceSessionsProvider);
    final hasDownloads = await downloads.repository.hasSource(source.id);
    if (!context.mounted) return;
    final deleteDownloads = await showAppDialog<bool>(
      context: context,
      title: Text(l10n.deleteSource),
      content: Text(
        hasDownloads
            ? l10n.deleteSourceConfirmDownloads(source.name)
            : l10n.deleteSourceConfirm(source.name),
      ),
      actions: [
        if (hasDownloads) ...[
          AppDialogAction(
            label: l10n.deleteSourceKeepDownloads,
            onPressed: () => false,
            isDestructive: true,
          ),
          AppDialogAction(
            label: l10n.deleteSourceAndDownloads,
            onPressed: () => true,
            isDestructive: true,
          ),
        ] else
          AppDialogAction(
            label: l10n.delete,
            onPressed: () => false,
            isDestructive: true,
          ),
        AppDialogAction(label: l10n.cancel, onPressed: () => null),
      ],
    );
    if (deleteDownloads == null) return;
    if (deleteDownloads) await downloads.deleteSource(source.id);
    await registry.remove(source.id);
    sessions.remove(source.id);
  }

  @override
  BloomNativeNode build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sources = ref.watch(installedSourcesProvider());
    final all = sources.value;
    if (all == null) {
      return sources.hasError
          ? BloomNativeContentUnavailable(
              title: l10n.sourcesLoadFailed,
              description: errorText(sources.error!, l10n),
              systemImage: 'exclamationmark.circle',
            )
          : BloomNativeProgress();
    }
    if (all.isEmpty) {
      return BloomNativeContentUnavailable(
        title: l10n.noSources,
        description: l10n.noSourcesHint,
        systemImage: 'square.stack.3d.up',
        actions: nativeImportMenu(context),
      );
    }
    return nativeListPage(context, [
      for (final type in MediaType.values)
        if (all.any((s) => s.type == type))
          BloomNativeSection(
            key: type.name,
            title: type.label(l10n),
            children: [
              for (final s in all)
                if (s.type == type) _row(context, ref, s),
            ],
          ),
    ]);
  }

  BloomNativeNode _row(
    BuildContext context,
    WidgetRef ref,
    InstalledSource source,
  ) {
    final l10n = context.l10n;
    final status = ref.watch(sourceRepositoryStatusProvider)[source.id];
    final cleared = ref.watch(clearedSessionsProvider).contains(source.id);
    final usable = source.manifest != null;
    final actions = SourceActions(context, ref);
    final items = <(BloomNativeContextAction, Future<void> Function())>[
      if (usable && source.enabled)
        (
          BloomNativeContextAction(
            id: 'open',
            title: l10n.open,
            systemImage: 'arrow.up.right',
          ),
          () => context.push(SourceHomeRoutes.path(source.id)),
        ),
      if (status is SourceUpdateAvailable)
        (
          BloomNativeContextAction(
            id: 'update',
            title: l10n.update,
            systemImage: 'square.and.arrow.down',
          ),
          () => showRepositoryInstallDialog(
            context,
            repository: status.repository,
            entry: status.entry,
          ),
        ),
      if (SourceActions.hasSettings(source))
        (
          BloomNativeContextAction(
            id: 'settings',
            title: l10n.sourceSettings,
            systemImage: 'slider.horizontal.3',
          ),
          () => actions.openSettings(source),
        ),
      if (usable)
        (
          BloomNativeContextAction(
            id: 'login',
            title: l10n.loginOrOpenWeb,
            systemImage: 'safari',
          ),
          () => actions.openLogin(source),
        ),
      (
        BloomNativeContextAction(
          id: 'clear',
          title: l10n.clearCookiesAndLogin,
          systemImage: 'xmark.circle',
        ),
        () => actions.confirmClearSession(source),
      ),
      (
        BloomNativeContextAction(
          id: 'delete',
          title: l10n.delete,
          systemImage: 'trash',
          destructive: true,
        ),
        () => _remove(context, ref, source),
      ),
    ];
    final subtitle =
        _loadError(source, l10n) ??
        (cleared
            ? l10n.cookiesCleared
            : _sourceSubtitle(source, status, l10n, engine: false));
    void select(String id) =>
        items.firstWhere((item) => item.$1.id == id).$2().ignore();
    return BloomNativeSwipeActions(
      key: source.id,
      allowsFullSwipe: false,
      actions: [items.last.$1],
      onSelected: select,
      child: BloomNativeContextMenu(
        actions: [for (final (action, _) in items) action],
        onSelected: select,
        child: BloomNativeRow(
          children: [
            // 点开关以外的地方弹出菜单，内容与长按相同（ios.md §5.8）。
            nativeMenu(
              label: source.name,
              face:
                  BloomNativeRow(
                    children: [
                      nativeMonogram(context, source.name, 32),
                      BloomNativeColumn(
                        spacing: 2,
                        children: [
                          BloomNativeText(source.name, maxLines: 1),
                          nativeLines(
                            context,
                            subtitle,
                            // 让出内边距、首字块、开关与间距。
                            width: nativeListWidth(context) - 175,
                            size: 15,
                            spacing: 2,
                            style: BloomNativeTextStyle.subheadline,
                            secondary: usable,
                            color: usable
                                ? null
                                : AppleColors.red.resolveFrom(context),
                            maxLines: 2,
                          ),
                        ],
                      ),
                      BloomNativeSpacer(),
                    ],
                  )
                  // 透明的底色让文字之间的空白也点得到。
                  .background(const Color(0x01808080)),
              children: [
                for (final (action, run) in items)
                  BloomNativeButton(
                    key: action.id,
                    label: action.title,
                    icon: action.systemImage,
                    style: BloomNativeButtonStyle.automatic,
                    role: action.destructive
                        ? BloomNativeButtonRole.destructive
                        : BloomNativeButtonRole.normal,
                    onPressed: () => run().ignore(),
                  ),
              ],
            ),
            nativeRowSwitch(
              label: l10n.enableNamed(source.name),
              value: source.enabled,
              onChanged: usable
                  ? (value) => ref
                        .read(sourceRegistryProvider)
                        .setEnabled(source.id, value)
                        .ignore()
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// 排序：系统的编辑列表，点「编辑」后拖动。
class NativeSortSources extends NativePage {
  /// 数据库推来新顺序之前的本地顺序，避免列表闪回。
  List<String>? _pending;

  @override
  BloomNativeNode build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(installedSourcesProvider()).value ?? const [];
    final byId = {for (final s in all) s.id: s};
    final pending = _pending;
    final ids =
        pending != null &&
            pending.length == all.length &&
            pending.every(byId.containsKey)
        ? pending
        : [for (final s in all) s.id];
    return BloomNativeEditableList(
      rows: [
        for (final id in ids)
          BloomNativeCollectionRow(
            id: id,
            content: nativeRowLabel(
              context,
              title: byId[id]!.name,
              value: byId[id]!.type.label(context.l10n),
            ),
          ),
      ],
      onMove: (move) {
        final next = nativeListMove(ids, move.rowIds, move.destination);
        update(() => _pending = next);
        ref.read(sourceRegistryProvider).reorder(next).ignore();
      },
    );
  }
}

/// SwiftUI `onMove` 的结果：[destination] 是移动前的位置。
@visibleForTesting
List<String> nativeListMove(
  List<String> ids,
  List<String> moved,
  int destination,
) {
  final before = ids
      .take(destination)
      .where((id) => !moved.contains(id))
      .length;
  final rest = [
    for (final id in ids)
      if (!moved.contains(id)) id,
  ];
  return [...rest.take(before), ...moved, ...rest.skip(before)];
}
