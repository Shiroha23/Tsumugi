part of 'media_detail_page.dart';

// iPhone 的详情页（docs/design/ios.md §13）。

/// 章节每次多描述这么多行：整棵树随每次变化重发，几千章一次发完会卡。
const _nativeUnitBatch = 100;

class _NativeDetail extends ConsumerStatefulWidget {
  const _NativeDetail({
    required this.title,
    required this.coverSize,
    this.error,
    this.onRetry,
    required this.sourceId,
    this.content,
  });

  final String title;
  final Size coverSize;
  final Object? error;
  final VoidCallback? onRetry;
  final String sourceId;

  /// 加载完的内容；为 null 时在加载或出错。
  final _NativeDetailContent? content;

  @override
  ConsumerState<_NativeDetail> createState() => _NativeDetailState();
}

/// 与 [_CupertinoDetail] 相同的数据。
class _NativeDetailContent {
  const _NativeDetailContent({
    required this.actions,
    required this.menu,
    required this.groups,
    required this.group,
    required this.onGroup,
    required this.units,
    required this.descending,
    required this.onToggleOrder,
    required this.progress,
    required this.read,
    required this.downloads,
    required this.onOpen,
  });

  final _Actions actions;
  final List<DetailAction> menu;
  final List<UnitGroup> groups;
  final int group;
  final ValueChanged<int> onGroup;
  final List<Unit> units;
  final bool descending;
  final VoidCallback onToggleOrder;
  final ItemProgress? progress;
  final Set<String> read;
  final Map<String, DownloadStatus> downloads;
  final ValueChanged<Unit> onOpen;
}

class _NativeDetailState extends ConsumerState<_NativeDetail> {
  bool _expanded = false;
  int _shown = _nativeUnitBatch;

  @override
  void didUpdateWidget(_NativeDetail old) {
    super.didUpdateWidget(old);
    final (a, b) = (old.content, widget.content);
    if (a?.group != b?.group || a?.descending != b?.descending) {
      _shown = _nativeUnitBatch;
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = widget.content;
    final width = nativeContentWidth(context);
    return NativeRouteView(
      child: BloomNativeNavigation(
        title: '',
        largeTitle: false,
        leading: nativeBackButton(context),
        toolbarItems: [
          if (content != null && content.menu.isNotEmpty)
            BloomNativeToolbarGroup(
              placement: BloomNativeToolbarPlacement.trailing,
              children: [
                BloomNativeMenu(
                  label: '',
                  icon: 'ellipsis',
                  children: [
                    for (final action in content.menu)
                      BloomNativeButton(
                        key: action.label,
                        label: action.label,
                        icon: sfSymbolName(action.icon),
                        style: BloomNativeButtonStyle.automatic,
                        onPressed: action.onPressed,
                      ),
                  ],
                ).accessibility(label: context.l10n.more),
              ],
            ),
        ],
        child: nativeScrollPage([
          if (widget.error case final error?)
            nativeSourceError(
              context,
              ref,
              error: error,
              sourceId: widget.sourceId,
              onRetry: widget.onRetry!,
            )
          else ...[
            nativeCover(
              context,
              ref,
              sourceId: widget.sourceId,
              url: content?.actions.detail.cover,
              headers: content?.actions.coverHeaders,
              width: widget.coverSize.width,
              height: widget.coverSize.height,
              radius: AppTokens.coverRadius(context),
            ),
            if (content == null) ...[
              if (widget.title.isNotEmpty) _title(widget.title),
              BloomNativeProgress(),
            ] else ...[
              _info(content.actions.detail),
              nativeInset(width, _buttons(content)),
              ..._about(content.actions.detail, width),
              ..._units(content, width),
            ],
          ],
        ]),
      ),
    );
  }

  static BloomNativeNode _title(String title) =>
      BloomNativeText(title, style: BloomNativeTextStyle.title2, bold: true);

  BloomNativeNode _info(Detail detail) {
    final l10n = context.l10n;
    final sourceName = ref.watch(
      installedSourcesProvider().select(
        (sources) => findInstalledSource(
          sources.value ?? const [],
          widget.sourceId,
        )?.name,
      ),
    );
    BloomNativeNode text(String value) => BloomNativeText(
      value,
      style: BloomNativeTextStyle.subheadline,
      secondary: true,
      maxLines: 1,
    );
    // 「作者 · 源名 · 状态」一行，源名可点。
    final facts = [
      if (detail.author case final author?) text(author),
      if (sourceName != null)
        BloomNativeButton(
          key: 'source',
          label: sourceName,
          style: BloomNativeButtonStyle.plain,
          onPressed: () => context.push(SourceHomeRoutes.path(widget.sourceId)),
          child: BloomNativeText(
            sourceName,
            style: BloomNativeTextStyle.subheadline,
            color: AppColors.of(context).accent,
            maxLines: 1,
          ),
        ),
      if (seriesStatusLabel(detail.status, l10n) case final status?)
        text(status),
    ];
    return BloomNativeColumn(
      spacing: 6,
      alignment: BloomNativeAlignment.center,
      children: [
        _title(detail.title),
        if (facts.isNotEmpty)
          BloomNativeRow(
            spacing: 4,
            children: [
              for (final (i, fact) in facts.indexed) ...[
                if (i > 0) text('·'),
                fact,
              ],
            ],
          ),
        if (detail.updatedAt case final updated?)
          BloomNativeText(
            l10n.updatedAt(updated),
            style: BloomNativeTextStyle.footnote,
            secondary: true,
            maxLines: 1,
          ),
      ],
    );
  }

  BloomNativeNode _buttons(_NativeDetailContent content) {
    final l10n = context.l10n;
    final actions = content.actions;
    final entry = actions.entry(context, ref);
    BloomNativeNode round(
      String label,
      String icon,
      VoidCallback? onPressed,
    ) => BloomNativeButton(
      key: icon.split('.').first,
      label: label,
      style: BloomNativeButtonStyle.plain,
      onPressed: onPressed,
      child:
          BloomNativeSymbol(icon, size: 20, color: AppColors.of(context).accent)
              .frame(width: 50, height: 50)
              .background(AppColors.of(context).accent.withValues(alpha: 0.14))
              .clip(cornerRadius: 25),
    );
    return BloomNativeRow(
      spacing: 8,
      children: [
        BloomNativeButton(
          key: 'read',
          label: content.progress == null
              ? actions.mediaType._start(l10n)
              : actions.mediaType._resumeUnit(
                  l10n,
                  content.progress!.unitTitle,
                ),
          style: BloomNativeButtonStyle.borderedProminent,
          shape: BloomNativeButtonShape.capsule,
          size: BloomNativeControlSize.large,
          sizing: BloomNativeButtonSizing.flexible,
          onPressed: entry.read,
        ),
        round(
          entry.inLibrary ? l10n.removeFromLibrary : l10n.addToLibrary,
          entry.inLibrary ? 'bookmark.fill' : 'bookmark',
          entry.toggle,
        ),
        round(l10n.download, 'arrow.down', entry.download),
      ],
    );
  }

  List<BloomNativeNode> _about(Detail detail, double width) {
    final description = detail.description?.trim() ?? '';
    final source = findInstalledSource(
      ref.watch(installedSourcesProvider()).value ?? const [],
      widget.sourceId,
    );
    final links = [
      if (source != null)
        for (final item in detail.links)
          if (canFollowSourceAppLink(source, item.link)) item,
    ];
    return [
      if (description.isNotEmpty)
        nativeInset(
          width,
          BloomNativeButton(
            key: 'description',
            label: description,
            style: BloomNativeButtonStyle.plain,
            onPressed: () => setState(() => _expanded = !_expanded),
            child: BloomNativeText(
              description,
              secondary: true,
              maxLines: _expanded ? null : 3,
            ),
          ),
        ),
      if (detail.tags.isNotEmpty) nativeTags(context, detail.tags),
      if (links.isNotEmpty)
        nativeChips(context, [
          for (final item in links)
            (
              label: item.title,
              selected: false,
              onTap: () => followSourceAppLink(context, source!, item.link),
            ),
        ]),
    ];
  }

  List<BloomNativeNode> _units(_NativeDetailContent content, double width) {
    final l10n = context.l10n;
    final units = content.units;
    final type = content.actions.mediaType;
    return [
      nativeInset(
        width,
        nativeSectionHeader(
          title:
              '${type._video ? l10n.episodes : l10n.chapters}'
              '  ${units.length}',
          actionLabel: content.descending ? l10n.descending : l10n.ascending,
          onAction: content.onToggleOrder,
        ),
      ),
      if (content.groups.length > 1)
        nativeChips(context, [
          for (final (i, group) in content.groups.indexed)
            (
              label: groupText(l10n, group.name),
              selected: i == content.group,
              onTap: () => content.onGroup(i),
            ),
        ]),
      if (units.isEmpty)
        BloomNativeContentUnavailable(
          title: type._empty(l10n),
          systemImage: 'list.bullet',
        )
      else
        nativeInset(
          width,
          nativePlainList(context, lazy: true, [
            for (final unit in units.take(_shown)) _unit(content, unit),
          ]),
        ),
      if (units.length > _shown)
        nativeOnVisible(
          id: 'units-${content.group}-${content.descending}-$_shown',
          onVisible: () => setState(() => _shown += _nativeUnitBatch),
          child: BloomNativeProgress().padding(12),
        ),
    ];
  }

  BloomNativeNode _unit(_NativeDetailContent content, Unit unit) {
    final l10n = context.l10n;
    final type = content.actions.mediaType;
    final progress = content.progress;
    final current = progress?.unitId == unit.id;
    final seen = !current && content.read.contains(unit.id);
    return nativePlainButton(
      context,
      key: unit.id,
      label: seen ? type._doneLabel(l10n, unit.title) : unit.title,
      onTap: () => content.onOpen(unit),
      child: BloomNativeRow(
        children: [
          BloomNativeText(
            unit.title,
            maxLines: 2,
            secondary: seen,
            color: current ? AppColors.of(context).accent : null,
          ),
          BloomNativeSpacer(),
          if (_unitNote(
                l10n,
                unit,
                progress: progress,
                status: content.downloads[unit.id],
                grid: false,
              )
              case final note?)
            BloomNativeText(note, secondary: true, maxLines: 1),
        ],
      ),
    );
  }
}
