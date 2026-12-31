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
          else
            BloomNativeColumn(
              spacing: 0,
              alignment: BloomNativeAlignment.center,
              children: [
                _gap(8),
                ...(_pad ? _beside(content, width) : _stacked(content, width)),
                if (content != null) ..._units(content, width),
              ],
            ),
        ]),
      ),
    );
  }

  /// 够宽的窗口：封面在左，信息在右，章节排成网格（ios.md §5.24）。
  bool get _pad => WindowClass.of(context) != WindowClass.compact;

  static BloomNativeNode _gap(double height) =>
      BloomNativeSpacer(minLength: 0).frame(height: height);

  BloomNativeNode _cover(_NativeDetailContent? content) => nativeCover(
    context,
    ref,
    sourceId: widget.sourceId,
    url: content?.actions.detail.cover,
    headers: content?.actions.coverHeaders,
    width: widget.coverSize.width,
    height: widget.coverSize.height,
    radius: AppTokens.coverRadius(context),
    shadow: true,
  );

  /// 手机：封面、标题居中，按钮一行，下面是简介与标签（ios.md §5.3 的间距）。
  List<BloomNativeNode> _stacked(_NativeDetailContent? content, double width) =>
      [
        _cover(content),
        _gap(14),
        if (content == null) ...[
          if (widget.title.isNotEmpty) _title(widget.title),
          _gap(20),
          BloomNativeProgress(),
        ] else ...[
          _info(content.actions.detail),
          _gap(10),
          nativeInset(width, _buttons(content)),
          for (final part in _about(content.actions.detail, width)) ...[
            _gap(10),
            part,
          ],
        ],
      ];

  List<BloomNativeNode> _beside(_NativeDetailContent? content, double width) {
    final cover = widget.coverSize;
    final side = math.max(0.0, width - cover.width - 24);
    return [
      BloomNativeLazyHStack(
        spacing: 24,
        alignment: BloomNativeVerticalAlignment.top,
        children: [
          _cover(content),
          nativeInset(
            side,
            BloomNativeColumn(
              spacing: 0,
              children: [
                if (content == null) ...[
                  if (widget.title.isNotEmpty) _title(widget.title),
                  _gap(20),
                  BloomNativeProgress(),
                ] else ...[
                  _info(content.actions.detail),
                  for (final part in _about(content.actions.detail, side)) ...[
                    _gap(8),
                    part,
                  ],
                  _gap(12),
                  _buttons(content),
                ],
              ],
            ),
          ),
        ],
      ),
      _gap(10),
    ];
  }

  BloomNativeNode _title(String title) => BloomNativeText(
    title,
    style: _pad ? BloomNativeTextStyle.title : BloomNativeTextStyle.title2,
    bold: true,
  );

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
            secondary: true,
            maxLines: 1,
          ),
        ),
      if (seriesStatusLabel(detail.status, l10n) case final status?)
        text(status),
    ];
    return BloomNativeColumn(
      spacing: 4,
      alignment: _pad
          ? BloomNativeAlignment.leading
          : BloomNativeAlignment.center,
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
        // iPad 上按文字取宽。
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
          sizing: _pad
              ? BloomNativeButtonSizing.fitted
              : BloomNativeButtonSizing.flexible,
          onPressed: entry.read,
        ),
        round(
          entry.inLibrary ? l10n.removeFromLibrary : l10n.addToLibrary,
          entry.inLibrary ? 'bookmark.fill' : 'bookmark',
          entry.toggle,
        ),
        round(l10n.download, 'arrow.down.circle', entry.download),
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
        nativeInset(width, _description(description, width)),
      if (detail.tags.isNotEmpty)
        nativeTags(context, detail.tags, width: width),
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

  /// 收起时三行，末尾是「更多」；整段都能点。放得下时只是文字。
  BloomNativeNode _description(String description, double width) {
    // #3C3C43，即 secondaryLabel 去掉透明度（画板）。
    final color = CupertinoColors.secondaryLabel
        .resolveFrom(context)
        .withValues(alpha: 1);
    final more = context.l10n.more;
    final clipped = nativeClippedText(
      context,
      description,
      more: more,
      width: width,
      size: 15,
      maxLines: 3,
    );
    // 行距 22（15 点字，1.45 倍）。
    BloomNativeNode lines(String text, [BloomNativeTextSpan? tail]) =>
        nativeLines(
          context,
          text,
          width: width,
          size: 15,
          style: BloomNativeTextStyle.subheadline,
          maxLines: tail == null ? null : 3,
          spacing: 2,
          color: color,
          tail: tail,
        );
    if (clipped == null) return lines(description);
    return BloomNativeButton(
      key: 'description',
      label: description,
      style: BloomNativeButtonStyle.plain,
      onPressed: () => setState(() => _expanded = !_expanded),
      child: _expanded
          ? lines(description)
          : lines(
              clipped,
              BloomNativeTextSpan(
                text: '… $more',
                color: AppColors.of(context).accent,
              ),
            ),
    );
  }

  List<BloomNativeNode> _units(_NativeDetailContent content, double width) {
    final l10n = context.l10n;
    final units = content.units;
    final type = content.actions.mediaType;
    return [
      _gap(4),
      nativeInset(
        width,
        nativeSectionHeader(
          title: type._video ? l10n.episodes : l10n.chapters,
          count: units.length,
          actionLabel: content.descending ? l10n.descending : l10n.ascending,
          onAction: content.onToggleOrder,
        ).frame(
          height: math.max(44, MediaQuery.textScalerOf(context).scale(26)),
        ),
      ),
      _gap(2),
      if (content.groups.length > 1) ...[
        nativeChips(context, [
          for (final (i, group) in content.groups.indexed)
            (
              label: groupText(l10n, group.name),
              selected: i == content.group,
              onTap: () => content.onGroup(i),
            ),
        ]),
        _gap(10),
      ],
      if (units.isEmpty)
        BloomNativeContentUnavailable(
          title: type._empty(l10n),
          systemImage: 'list.bullet',
        )
      else if (_pad)
        _unitGrid(content, units, width)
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

  /// iPad 的章节：三列的卡片，放大字号后减少列数（ios.md §5.24、§8）。
  BloomNativeNode _unitGrid(
    _NativeDetailContent content,
    List<Unit> units,
    double width,
  ) {
    final l10n = context.l10n;
    final colors = AppColors.of(context);
    final type = content.actions.mediaType;
    final columns = cupertinoLargeText(context) ? math.max(1, width ~/ 400) : 3;
    final cell = gridColumnWidth(width, columns, 8);
    final height = 26 + MediaQuery.textScalerOf(context).scale(22);
    return nativeInset(
      width,
      BloomNativeLazyGrid(
        count: columns,
        spacing: 8,
        children: [
          for (final unit in units.take(_shown))
            () {
              final current = content.progress?.unitId == unit.id;
              final seen = !current && content.read.contains(unit.id);
              final note = _unitNote(
                l10n,
                unit,
                progress: content.progress,
                status: content.downloads[unit.id],
                grid: true,
              );
              return BloomNativeButton(
                key: unit.id,
                label: seen ? type._doneLabel(l10n, unit.title) : unit.title,
                style: BloomNativeButtonStyle.plain,
                onPressed: () => content.onOpen(unit),
                child:
                    BloomNativeRow(
                          spacing: 8,
                          children: [
                            BloomNativeText(
                              unit.title,
                              maxLines: 1,
                              bold: current,
                              secondary: seen,
                              color: current ? colors.accent : null,
                            ),
                            BloomNativeSpacer(minLength: 0),
                            if (note != null)
                              BloomNativeText(
                                note,
                                style: BloomNativeTextStyle.footnote,
                                secondary: true,
                                maxLines: 1,
                              ),
                          ],
                        )
                        .frame(width: cell - 32, height: height)
                        .frame(width: cell)
                        .background(colors.card)
                        .clip(cornerRadius: 12),
              );
            }(),
        ],
      ),
    );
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
      gap: 15.5,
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
